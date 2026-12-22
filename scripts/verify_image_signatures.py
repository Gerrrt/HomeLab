#!/usr/bin/env python3
"""Verify the Sigstore signature of every pinned image whose publisher signs (ADR-0161).

Every image here is pinned by digest, which proves the bytes have not changed
since the pin was written. It does not prove who built them. A registry
account taken over, or a tag force-pushed before the pin was bumped, gives a
digest that is perfectly stable and was never built by the project. In March
2026 that is what happened to aquasecurity/trivy-action's tags, and the
attacker then published trivy images to Docker Hub.

Some publishers sign their images keylessly with Sigstore: a short-lived
certificate issued to the GitHub Actions workflow that built the image, and
recorded in Rekor's transparency log. For those, this checks the signature on
the exact digest each compose.yaml pins, and that the certificate names the
workflow stacks/image-signers.yaml expects.

  default   run `cosign verify` for every pinned digest of every listed image;
            exit 1 if any is unsigned or signed by anyone else
  --check   offline: the allowlist parses, every identity is an anchored
            regular expression, and every listed image is pinned somewhere

CI runs it in *Validate configs*, through require-no-skip.sh, with cosign from
sigstore/cosign-installer. A digest is content-addressed, so a signature
verified on the pull request is a signature on what converge later deploys:
converge takes only a main tip that passed CI (ADR-0021, #833).

COSIGN_TRUSTED_ROOT, if set, is passed as --trusted-root, which verifies with
no call to Sigstore's TUF repository or Rekor: the signature carries its own
inclusion proof. That is how it was tried where those hosts are unreachable.

Usage:
  scripts/verify_image_signatures.py [--skips-file PATH]
  scripts/verify_image_signatures.py --check
  scripts/verify_image_signatures.py --self-test
"""

from __future__ import annotations

import os
import pathlib
import re
import shutil
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

REPO = pathlib.Path(__file__).resolve().parent.parent
SIGNERS = REPO / "stacks" / "image-signers.yaml"
DIGEST_RE = re.compile(r"@sha256:[0-9a-f]{64}$")
ISSUER_RE = re.compile(r"^https://[a-z0-9.-]+(/[^\s]*)?$")
REPO_RE = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$")
REF_RE = re.compile(r"^refs/(heads|tags)/\S*\{(tag|major|minor)\}\S*$")
ATTEMPTS = 3
# What cosign says when the signature exists and is someone else's. Only this
# counts as a refusal; a rate limit or an outage is a fault (review of #1936).
MISMATCH_RE = re.compile(
    r"none of the expected identities matched|no matching CertificateIdentity"
    r"|expected GitHub Workflow (Repository|Ref|Trigger|SHA|Name) not found"
    r"|expected .* to match regex|issuer .* did not match",
    re.IGNORECASE,
)
KEYS = {"identity", "issuer", "repository", "ref"}


def repository(ref: str) -> str:
    """ghcr.io/x/y:1.2@sha256:... -> ghcr.io/x/y; example-db:3 -> example-db."""
    name = ref.split("@", 1)[0]
    last = name.rsplit("/", 1)[-1]
    return name[: len(name) - len(last)] + last.split(":", 1)[0]


def tag_of(ref: str) -> str:
    last = ref.split("@", 1)[0].rsplit("/", 1)[-1]
    return last.split(":", 1)[1] if ":" in last else ""


def expected_ref(template: str, ref: str) -> str:
    """refs/tags/v{tag} for step-ca:0.30.2 -> refs/tags/v0.30.2;
    refs/heads/v{major}.{minor} for 1.13.10 -> refs/heads/v1.13."""
    tag = tag_of(ref)
    parts = (tag.split(".") + ["", ""])[:2]
    return template.format(tag=tag, major=parts[0], minor=parts[1])


def pinned(docs: list[dict]) -> dict[str, set[str]]:
    """{repository: {ref@digest, ...}} from each compose file's services[*].image."""
    out: dict[str, set[str]] = {}
    for doc in docs:
        for svc in ((doc or {}).get("services") or {}).values():
            image = (svc or {}).get("image") if isinstance(svc, dict) else None
            if isinstance(image, str) and DIGEST_RE.search(image):
                out.setdefault(repository(image), set()).add(image)
    return out


def problems(signers: dict, images: dict[str, set[str]]) -> list[str]:
    out = []
    if not isinstance(signers, dict) or not signers:
        return ["stacks/image-signers.yaml has no signers"]
    for repo, entry in signers.items():
        if not isinstance(entry, dict) or set(entry) != KEYS:
            out.append(f"{repo}: needs exactly {', '.join(sorted(KEYS))}")
            continue
        ident, issuer = entry["identity"], entry["issuer"]
        if not isinstance(ident, str) or not ident.startswith("^") or not ident.endswith("$"):
            out.append(f"{repo}: identity must be anchored with ^ and $")
        else:
            try:
                re.compile(ident)
            except re.error as e:
                out.append(f"{repo}: identity does not compile: {e}")
            if ".*" in ident:
                out.append(f"{repo}: identity must not contain .*, which would accept a fork or any workflow")
        if not isinstance(issuer, str) or not ISSUER_RE.match(issuer):
            out.append(f"{repo}: issuer must be an https URL")
        if not isinstance(entry["repository"], str) or not REPO_RE.match(entry["repository"]):
            out.append(f"{repo}: repository must be the calling owner/name")
        if not isinstance(entry["ref"], str) or not REF_RE.match(entry["ref"]):
            out.append(
                f"{repo}: ref must be refs/heads/... or refs/tags/... built from {{tag}}, {{major}} or {{minor}}"
            )
        if repo not in images:
            out.append(f"{repo}: no compose.yaml pins it, so the entry is stale")
    return out


def verify(ref: str, entry: dict) -> tuple[bool, bool, str]:
    """(verified, refused as someone else's, cosign's last line)."""
    cmd = [
        "cosign", "verify",
        "--certificate-identity-regexp", entry["identity"],
        "--certificate-oidc-issuer", entry["issuer"],
        "--certificate-github-workflow-repository", entry["repository"],
        "--certificate-github-workflow-ref", expected_ref(entry["ref"], ref),
        "--output", "text",
    ]  # fmt: skip
    if os.environ.get("COSIGN_TRUSTED_ROOT"):
        cmd += ["--trusted-root", os.environ["COSIGN_TRUSTED_ROOT"]]
    last = ""
    for attempt in range(1, ATTEMPTS + 1):
        proc = subprocess.run([*cmd, ref], capture_output=True, text=True, check=False, timeout=300)
        if proc.returncode == 0:
            return True, False, ""
        text = (proc.stderr or proc.stdout).strip()
        last = (text.splitlines() or ["cosign failed"])[-1]
        if MISMATCH_RE.search(text):
            return False, True, last  # an answer, not a fault: no retry
        if attempt < ATTEMPTS:
            time.sleep(20 * attempt)  # registry rate limits (Docker Hub answers 429)
    return False, False, last


def load_signers() -> dict:
    from _deps import require_yaml

    return (require_yaml().safe_load(SIGNERS.read_text()) or {}).get("signers") or {}


def compose_docs() -> list[dict]:
    from _deps import require_yaml

    yaml = require_yaml()
    return [yaml.safe_load(p.read_text()) for p in sorted((REPO / "stacks").glob("*/compose.yaml"))]


def skips_file_of(argv: list[str]) -> str | None:
    """The path after --skips-file, or None without the flag.

    The flag with no path after it is a usage error, exit 2, said before any
    work rather than found as an IndexError when cosign turns out to be absent.
    """
    if "--skips-file" not in argv:
        return None
    i = argv.index("--skips-file")
    if i + 1 == len(argv) or argv[i + 1].startswith("--"):
        print("usage: verify_image_signatures.py [--skips-file PATH]: --skips-file needs a path", file=sys.stderr)
        raise SystemExit(2)
    return argv[i + 1]


def main(argv: list[str]) -> int:
    skips_file = skips_file_of(argv)
    signers = load_signers()
    images = pinned(compose_docs())
    found = problems(signers, images)
    if found:
        for p in found:
            print(f"  FAIL {p}")
        return 1
    if "--check" in argv:
        n = sum(len(images[r]) for r in signers)
        print(f"image signers OK: {len(signers)} publishers, {n} pinned digests to verify")
        return 0
    if not shutil.which("cosign"):
        reason = "verify_image_signatures.py: no cosign on PATH, so no signature was verified"
        print(f"SKIP {reason}")
        if skips_file:
            with open(skips_file, "a") as f:
                f.write(reason + "\n")
        return 0
    failed = 0
    for repo in sorted(signers):
        for ref in sorted(images[repo]):
            ok, _, why = verify(ref, signers[repo])
            name = ref.split("@", 1)[0]
            if ok:
                print(
                    f"  PASS {name}: signed by {signers[repo]['repository']} at {expected_ref(signers[repo]['ref'], ref)}"
                )
            else:
                failed += 1
                print(f"  FAIL {name}: {why}")
    if failed:
        return 1
    # The check must be able to fail, and fail for the right reason: the first
    # image again, as if a foreign repository had called the same workflow.
    # Only cosign's identity refusal counts. A rate limit or an outage proves
    # nothing and fails the run.
    repo = min(signers)
    ref = min(images[repo])
    ok, refused, why = verify(ref, {**signers[repo], "repository": "nobody/foreign-caller"})
    if ok:
        print(f"  FAIL {ref.split('@', 1)[0]} verified as built by a repository that did not build it")
        return 1
    if not refused:
        print(f"  FAIL the foreign-caller check did not get an identity refusal: {why}")
        return 1
    print("  PASS a foreign caller of the same workflow is refused, as it must be")
    return 0


def self_test() -> int:
    import contextlib
    import io

    from _deps import require_yaml

    a, b, c, d, e = ("@sha256:" + ch * 64 for ch in "abcde")
    # Every way compose lets an image be written: plain, quoted, a flow
    # mapping, a quoted key, a folded scalar; and a service that builds.
    compose = f"""
services:
  a:
    image: ghcr.io/example/tool:1.0{a}
  b:
    image: "example/ca:2{b}"
  c: {{image: "example-db:3{c}"}}
  "d":
    image: localhost:5000/x/y:1{d}
  e:
    image: >-
      example/folded:4{e}
  f:
    build: .
  g:
    image: example/unpinned:5
"""
    images = pinned([require_yaml().safe_load(compose)])
    ok_entry = {
        "identity": "^https://github\\.com/o/o/\\.github/workflows/r\\.yml@refs/tags/v[0-9.]+$",
        "issuer": "https://token.actions.githubusercontent.com",
        "repository": "o/o",
        "ref": "refs/tags/v{tag}",
    }
    good = {"ghcr.io/example/tool": ok_entry}

    def bad(entry: dict, fragment: str, repo: str = "ghcr.io/example/tool") -> bool:
        return any(fragment in p for p in problems({repo: entry}, images))

    refusal = (
        "error during command execution: no matching signatures: "
        "expected GitHub Workflow Repository not found in certificate"
    )
    cases = [
        ("repository strips tag and digest", repository("ghcr.io/x/y:1.2" + a), "ghcr.io/x/y"),
        ("repository keeps a registry port", repository("localhost:5000/x/y:1" + d), "localhost:5000/x/y"),
        (
            "compose: every pinned image found, in every style, and no unpinned one",
            sorted(images),
            ["example-db", "example/ca", "example/folded", "ghcr.io/example/tool", "localhost:5000/x/y"],
        ),
        ("ref: a tag", expected_ref("refs/tags/v{tag}", "ca:0.30.2" + b), "refs/tags/v0.30.2"),
        (
            "ref: a release branch",
            expected_ref("refs/heads/v{major}.{minor}", "t:1.13.10" + a),
            "refs/heads/v1.13",
        ),
        ("a good allowlist passes", problems(good, images), []),
        ("an unanchored identity fails", bad({**ok_entry, "identity": "https://github\\.com/o/"}, "anchored"), True),
        ("an identity with .* fails", bad({**ok_entry, "identity": "^https://github\\.com/.*$"}, ".*"), True),
        ("an identity that does not compile fails", bad({**ok_entry, "identity": "^(unclosed$"}, "compile"), True),
        ("a non-https issuer fails", bad({**ok_entry, "issuer": "token.actions"}, "https"), True),
        ("no calling repository fails", bad({k: v for k, v in ok_entry.items() if k != "repository"}, "exactly"), True),
        ("a calling repository that is not owner/name fails", bad({**ok_entry, "repository": "o"}, "owner/name"), True),
        ("a ref with no placeholder fails", bad({**ok_entry, "ref": "refs/heads/main"}, "ref must"), True),
        ("an image no compose pins is stale", bad(ok_entry, "stale", "ghcr.io/nobody/nothing"), True),
        ("an empty allowlist fails", problems({}, images), ["stacks/image-signers.yaml has no signers"]),
        ("cosign's foreign-caller error is a refusal", bool(MISMATCH_RE.search(refusal)), True),
        (
            "an identity mismatch is a refusal",
            bool(MISMATCH_RE.search("none of the expected identities matched")),
            True,
        ),
        (
            "a rate limit is not a refusal",
            bool(MISMATCH_RE.search("GET https://index.docker.io/v2/: 429 TOOMANYREQUESTS")),
            False,
        ),
        (
            "an outage is not a refusal",
            bool(MISMATCH_RE.search("Get https://rekor.sigstore.dev: connection refused")),
            False,
        ),
    ]

    def usage_exit(argv: list[str]) -> int | None:
        try:
            with contextlib.redirect_stderr(io.StringIO()):
                skips_file_of(argv)
        except SystemExit as e:
            return e.code
        return None

    cases += [
        ("--skips-file PATH is read", skips_file_of(["--skips-file", "/tmp/s"]), "/tmp/s"),
        ("no --skips-file is None", skips_file_of([]), None),
        ("--skips-file last is a usage error", usage_exit(["--skips-file"]), 2),
        ("--skips-file before another flag is too", usage_exit(["--skips-file", "--check"]), 2),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, want {want!r})")
    return 1 if failed else 0


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main(sys.argv[1:]))
