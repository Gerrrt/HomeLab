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
IMAGE_RE = re.compile(r"^\s*image:\s*['\"]?([^\s'\"]+@sha256:[0-9a-f]{64})", re.MULTILINE)
ISSUER_RE = re.compile(r"^https://[a-z0-9.-]+(/[^\s]*)?$")
ATTEMPTS = 3


def repository(ref: str) -> str:
    """ghcr.io/x/y:1.2@sha256:... -> ghcr.io/x/y; postgres:18 -> postgres."""
    name = ref.split("@", 1)[0]
    last = name.rsplit("/", 1)[-1]
    return name[: len(name) - len(last)] + last.split(":", 1)[0]


def pinned(texts: list[str]) -> dict[str, set[str]]:
    """{repository: {ref@digest, ...}} from compose files' image: lines."""
    out: dict[str, set[str]] = {}
    for text in texts:
        for ref in IMAGE_RE.findall(text):
            out.setdefault(repository(ref), set()).add(ref)
    return out


def problems(signers: dict, images: dict[str, set[str]]) -> list[str]:
    out = []
    if not isinstance(signers, dict) or not signers:
        return ["stacks/image-signers.yaml has no signers"]
    for repo, entry in signers.items():
        if not isinstance(entry, dict) or set(entry) != {"identity", "issuer"}:
            out.append(f"{repo}: needs exactly identity and issuer")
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
        if repo not in images:
            out.append(f"{repo}: no compose.yaml pins it, so the entry is stale")
    return out


def verify(ref: str, entry: dict) -> tuple[bool, str]:
    cmd = [
        "cosign", "verify",
        "--certificate-identity-regexp", entry["identity"],
        "--certificate-oidc-issuer", entry["issuer"],
        "--output", "text",
    ]  # fmt: skip
    if os.environ.get("COSIGN_TRUSTED_ROOT"):
        cmd += ["--trusted-root", os.environ["COSIGN_TRUSTED_ROOT"]]
    last = ""
    for attempt in range(1, ATTEMPTS + 1):
        proc = subprocess.run([*cmd, ref], capture_output=True, text=True, check=False, timeout=300)
        if proc.returncode == 0:
            return True, ""
        last = (proc.stderr or proc.stdout).strip().splitlines()[-1:] or ["cosign failed"]
        last = last[0]
        # A wrong signer is an answer, not a fault: do not retry it.
        if "identit" in last.lower() or "no signatures found" in last.lower() or "no matching" in last.lower():
            break
        if attempt < ATTEMPTS:
            time.sleep(20 * attempt)  # registry rate limits (Docker Hub answers 429)
    return False, last


def load_signers() -> dict:
    from _deps import require_yaml

    return (require_yaml().safe_load(SIGNERS.read_text()) or {}).get("signers") or {}


def compose_texts() -> list[str]:
    return [p.read_text() for p in sorted((REPO / "stacks").glob("*/compose.yaml"))]


def main(argv: list[str]) -> int:
    signers = load_signers()
    images = pinned(compose_texts())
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
        if "--skips-file" in argv:
            with open(argv[argv.index("--skips-file") + 1], "a") as f:
                f.write(reason + "\n")
        return 0
    failed = 0
    for repo in sorted(signers):
        for ref in sorted(images[repo]):
            ok, why = verify(ref, signers[repo])
            name = ref.split("@", 1)[0]
            if ok:
                print(f"  PASS {name}: signed by the expected workflow")
            else:
                failed += 1
                print(f"  FAIL {name}: {why}")
    if failed:
        return 1
    # The check must be able to fail: the first image again, against an
    # identity nobody has. If cosign accepts it, the identity is not being
    # checked and every PASS above means nothing.
    repo = min(signers)
    ref = min(images[repo])
    ok, _ = verify(ref, {**signers[repo], "identity": "^https://github\\.com/nobody/nothing/x\\.yml@refs/heads/main$"})
    if ok:
        print(f"  FAIL {ref.split('@', 1)[0]} verified against an identity that did not sign it")
        return 1
    print("  PASS a signer that did not sign the image is refused, as it must be")
    return 0


def self_test() -> int:
    compose = (
        """
services:
  a:
    image: ghcr.io/opentofu/opentofu:1.13.10@sha256:"""
        + "a" * 64
        + """
  b:
    image: "smallstep/step-ca:0.30.2@sha256:"""
        + "b" * 64
        + """"
  c:
    image: postgres:18.7@sha256:"""
        + "c" * 64
        + """
  d:
    image: localhost:5000/x/y:1@sha256:"""
        + "d" * 64
        + """
  e:
    build: .
"""
    )
    images = pinned([compose])
    ok_entry = {
        "identity": "^https://github\\.com/o/o/\\.github/workflows/r\\.yml@refs/tags/v[0-9.]+$",
        "issuer": "https://token.actions.githubusercontent.com",
    }
    good = {"ghcr.io/opentofu/opentofu": ok_entry}

    def bad(entry: dict, fragment: str, repo: str = "ghcr.io/opentofu/opentofu") -> bool:
        return any(fragment in p for p in problems({repo: entry}, images))

    cases = [
        ("repository strips tag and digest", repository("ghcr.io/x/y:1.2@sha256:" + "a" * 64), "ghcr.io/x/y"),
        (
            "repository keeps a registry port",
            repository("localhost:5000/x/y:1@sha256:" + "d" * 64),
            "localhost:5000/x/y",
        ),
        (
            "compose: pinned images found, quoted or not",
            sorted(images),
            ["ghcr.io/opentofu/opentofu", "localhost:5000/x/y", "postgres", "smallstep/step-ca"],
        ),
        ("a good allowlist passes", problems(good, images), []),
        ("an unanchored identity fails", bad({**ok_entry, "identity": "https://github\\.com/o/"}, "anchored"), True),
        ("an identity with .* fails", bad({**ok_entry, "identity": "^https://github\\.com/.*$"}, ".*"), True),
        ("an identity that does not compile fails", bad({**ok_entry, "identity": "^(unclosed$"}, "compile"), True),
        ("a non-https issuer fails", bad({**ok_entry, "issuer": "token.actions"}, "https"), True),
        ("a missing key fails", bad({"identity": ok_entry["identity"]}, "exactly"), True),
        ("an image no compose pins is stale", bad(ok_entry, "stale", "ghcr.io/nobody/nothing"), True),
        ("an empty allowlist fails", problems({}, images), ["stacks/image-signers.yaml has no signers"]),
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
