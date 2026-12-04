#!/usr/bin/env python3
"""Date every SOPS key's last change, and hold each to its credential's limit (ADR-0173).

SOPS leaves a value's ciphertext alone when an edit does not touch it, and
writes a new one when it does. So the last commit that changed a key's line
in secrets/<stack>.sops.yaml is when that key last changed, and `git blame`
reads it without decrypting anything. The file's own `lastmodified` is per
file and says nothing about which key moved.

controls/credentials.yaml (ADR-0172) may give a row `max_age_days`: how long
its SOPS keys may go unchanged. This script:

  - fails when `max_age_days` is not a whole number of days, sits on a row
    with no SOPS key, or sits on a `never` or `bootstrap-only` row, whose
    values are not meant to change on a clock;
  - reports, with --report, every committed key's last change, age and
    limit, for the quarterly review (docs/runbooks/review-the-credentials.md);
  - writes, with --write-prom on `make up` of the observability stack,
    homelab_secret_last_changed_timestamp_seconds and, where a limit is set,
    homelab_secret_max_age_seconds, per (stack, key, credential).
    SecretPastMaxAge in backup.rules.yaml compares the two.

The default run checks the inventory's limits and, when the checkout has full
history, warns about each key already past its limit. CI never fails on age:
a date passing is the owner's job, and the alert says so.

WHAT IT CANNOT SEE

A value changed on a host, or edited here and not yet committed. Keys are
blamed at HEAD, so the date is when the change reached git, which is the copy
a rebuild would use. In a shallow clone, blame dates every line to the
boundary commit, so ages read too young; --report and --write-prom refuse one.

Usage:
  scripts/check_secret_age.py               check the limits, warn on keys past them
  scripts/check_secret_age.py --report      the age of every key
  scripts/check_secret_age.py --print-prom  print the textfile
  scripts/check_secret_age.py --write-prom  write homelab-secret-age.prom into
                                            $TEXTFILE_DIR (default
                                            /var/lib/node_exporter/textfile_collector),
                                            or nothing, silently, when that
                                            directory is absent or not writable
  scripts/check_secret_age.py --self-test   run the fixtures below
"""

from __future__ import annotations

import datetime
import os
import pathlib
import re
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

REPO = pathlib.Path(__file__).resolve().parent.parent
INVENTORY = REPO / "controls" / "credentials.yaml"
PROM_NAME = "homelab-secret-age.prom"
NO_CLOCK = ("never", "bootstrap-only")
# Any shell identifier, as scripts/secrets-env.sh accepts; `sops:` is the
# metadata block and has nothing after its colon on the same line.
BLAME_KEY = re.compile(r"^\t([A-Za-z_][A-Za-z0-9_]*): ")
DAY = 86400


def limits(doc: object) -> tuple[dict[tuple[str, str], tuple[str, int | None]], list[str]]:
    """Map (stack, key) to (credential id, max age in days or None); and problems."""
    problems: list[str] = []
    out: dict[tuple[str, str], tuple[str, int | None]] = {}
    rows = doc.get("credentials") if isinstance(doc, dict) else None
    if not isinstance(rows, list):
        return out, ["controls/credentials.yaml has no `credentials` list"]
    for row in rows:
        if not isinstance(row, dict):
            continue
        rid = str(row.get("id", "?"))
        # A key present with no value (`max_age_days:`) is a mistake, not "no
        # limit": it would silently drop the alert for the row.
        has_limit = "max_age_days" in row
        limit = row.get("max_age_days")
        places = [p for p in row.get("in") or [] if isinstance(p, dict) and "sops" in p]
        if has_limit:
            if not isinstance(limit, int) or isinstance(limit, bool) or limit < 1:
                problems.append(f"credential {rid}: `max_age_days` must be a whole number of days")
                limit = None
            elif not places:
                problems.append(f"credential {rid}: `max_age_days` needs a SOPS key to date, and it has none")
            elif row.get("policy") in NO_CLOCK:
                problems.append(f"credential {rid}: a {row.get('policy')} credential cannot have `max_age_days`")
        for place in places:
            for key in place.get("keys") or []:
                out[(str(place["sops"]), str(key))] = (rid, limit)
    return out, problems


def blame_times(porcelain: str) -> dict[str, int]:
    """Key name -> author time of the commit that last changed its line."""
    times: dict[str, int] = {}
    current = 0
    for line in porcelain.splitlines():
        if line.startswith("author-time "):
            current = int(line.split()[1])
        elif m := BLAME_KEY.match(line):
            times[m.group(1)] = current
    return times


def ages(
    times: dict[str, dict[str, int]], known: dict[tuple[str, str], tuple[str, int | None]]
) -> list[tuple[str, str, str, int, int | None]]:
    """Rows of (stack, key, credential, last change, limit days), sorted."""
    rows = []
    for stack, keys in sorted(times.items()):
        for key, when in sorted(keys.items()):
            rid, limit = known.get((stack, key), ("-", None))
            rows.append((stack, key, rid, when, limit))
    return rows


def overdue(rows, now: int) -> list[str]:
    return [
        f"{stack}/{key} ({rid}) last changed {datetime.date.fromtimestamp(when)}, "
        f"{(now - when) // DAY} days ago, over its {limit}"
        for stack, key, rid, when, limit in rows
        if limit is not None and now - when > limit * DAY
    ]


def render_prom(rows) -> str:
    lines = [
        (
            "# HELP homelab_secret_last_changed_timestamp_seconds When a SOPS key's ciphertext last"
            " changed in git (scripts/check_secret_age.py)."
        ),
        "# TYPE homelab_secret_last_changed_timestamp_seconds gauge",
    ]
    for stack, key, rid, when, _ in rows:
        lines.append(
            f'homelab_secret_last_changed_timestamp_seconds{{stack="{stack}",key="{key}",credential="{rid}"}} {when}'
        )
    lines += [
        "# HELP homelab_secret_max_age_seconds How long the key may go unchanged (controls/credentials.yaml).",
        "# TYPE homelab_secret_max_age_seconds gauge",
    ]
    for stack, key, rid, _, limit in rows:
        if limit is not None:
            lines.append(
                f'homelab_secret_max_age_seconds{{stack="{stack}",key="{key}",credential="{rid}"}} {limit * DAY}'
            )
    return "\n".join(lines) + "\n"


def render_report(rows, now: int) -> str:
    out = [f"{'stack/key':<48} {'credential':<24} {'changed':<10} {'days':>5}  limit"]
    for stack, key, rid, when, limit in sorted(rows, key=lambda r: r[3]):
        flag = "  OVER" if limit is not None and now - when > limit * DAY else ""
        out.append(
            f"{stack + '/' + key:<48} {rid:<24} {datetime.date.fromtimestamp(when)!s:<10} "
            f"{(now - when) // DAY:>5}  {limit if limit is not None else '-'}{flag}"
        )
    return "\n".join(out)


def write_prom(text: str) -> None:
    directory = pathlib.Path(os.environ.get("TEXTFILE_DIR", "/var/lib/node_exporter/textfile_collector"))
    if not (directory.is_dir() and os.access(directory, os.W_OK)):
        return
    tmp = directory / f"{PROM_NAME}.{os.getpid()}"
    tmp.write_text(text)
    tmp.chmod(0o644)
    tmp.replace(directory / PROM_NAME)


def _git(*args: str) -> str:
    return subprocess.run(["git", "-C", str(REPO), *args], check=True, capture_output=True, text=True).stdout


def collect() -> dict[str, dict[str, int]]:
    """Blame each SOPS file as committed at HEAD.

    Not the working tree: an uncommitted `make secrets-edit` would blame as
    "Not Committed Yet", dated now, and read as a rotation that a rebuild
    would not bring back. Untracked files, like scratch.sops.yaml, are not
    in HEAD and have nothing to date.
    """
    out: dict[str, dict[str, int]] = {}
    for rel in sorted(_git("ls-tree", "--name-only", "HEAD", "secrets/").split()):
        if not rel.endswith(".sops.yaml"):
            continue
        name = pathlib.PurePosixPath(rel).name.removesuffix(".sops.yaml")
        out[name] = blame_times(_git("blame", "--line-porcelain", "HEAD", "--", rel))
    return out


# --- self-test -----------------------------------------------------------------

PORCELAIN = """\
aaaa 1 1 1
author-time 1000
filename secrets/x.sops.yaml
\tTOKEN: ENC[AES256_GCM,data:x]
bbbb 2 2 1
author-time 2000
filename secrets/x.sops.yaml
\tUSER: ENC[AES256_GCM,data:y]
bbbb 3 3 1
filename secrets/x.sops.yaml
\tsops:
cccc 4 4 1
author-time 3000
filename secrets/x.sops.yaml
\t    lastmodified: "2026-12-04T00:00:00Z"
"""


def _inv(**row) -> dict:
    base = {"id": "tok", "in": [{"sops": "x", "keys": ["TOKEN"]}], "policy": "rotate-on-exposure"}
    return {"credentials": [{**base, **row}]}


def self_test() -> int:
    times = blame_times(PORCELAIN)
    known, _ = limits(_inv(max_age_days=1))
    rows = ages({"x": times}, known)

    def problems(doc) -> int:
        return len(limits(doc)[1])

    cases = [
        ("blame dates each key by its own line", times, {"TOKEN": 1000, "USER": 2000}),
        ("a metadata line is not a key", "sops" in times or "lastmodified" in times, False),
        ("a limit on a SOPS row passes", problems(_inv(max_age_days=365)), 0),
        ("a row with no limit passes", problems(_inv()), 0),
        ("a key inside its limit is not overdue", overdue(rows, 1000 + DAY), []),
        ("a key past its limit is overdue", len(overdue(rows, 1000 + DAY + 1)), 1),
        ("a key with no limit is never overdue", len(overdue(rows, 10**10)), 1),
        (
            "the textfile carries a limit only where one is set",
            render_prom(rows).count("homelab_secret_max_age_seconds{"),
            1,
        ),
        # Negative fixtures: each must fail.
        ("a limit of zero fails", problems(_inv(max_age_days=0)), 1),
        ("a limit that is not a number fails", problems(_inv(max_age_days="a year")), 1),
        ("a blank limit fails", problems(_inv(max_age_days=None)), 1),
        ("a limit on a never row fails", problems(_inv(max_age_days=30, policy="never")), 1),
        ("a limit on a bootstrap-only row fails", problems(_inv(max_age_days=30, policy="bootstrap-only")), 1),
        ("a limit on a row with no SOPS key fails", problems(_inv(max_age_days=30, **{"in": [{"held": "x"}]})), 1),
        ("an inventory with no list fails", problems({}), 1),
    ]
    failed = 0
    for name, got, want in cases:
        if got == want:
            print(f"  PASS {name}")
        else:
            failed += 1
            print(f"  FAIL {name} (got {got!r}, expected {want!r})")
    print(f"{len(cases) - failed}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    from _deps import require_yaml

    yaml = require_yaml()
    known, problems = limits(yaml.safe_load(INVENTORY.read_text(encoding="utf-8")))
    for p in problems:
        print(f"check_secret_age: {p}", file=sys.stderr)
    if problems:
        return 1
    shallow = _git("rev-parse", "--is-shallow-repository").strip() == "true"
    wants_dates = any(a in argv for a in ("--report", "--print-prom", "--write-prom"))
    if shallow:
        if wants_dates:
            print(
                "check_secret_age: a shallow clone dates every key to its boundary; fetch with --unshallow",
                file=sys.stderr,
            )
            return 1
        limited = sum(1 for _, limit in known.values() if limit is not None)
        print(f"secret age OK — {limited} keys with a limit (shallow clone: ages not read)")
        return 0
    now = int(datetime.datetime.now(datetime.UTC).timestamp())
    rows = ages(collect(), known)
    if "--report" in argv:
        print(render_report(rows, now))
        return 0
    if "--print-prom" in argv:
        sys.stdout.write(render_prom(rows))
        return 0
    if "--write-prom" in argv:
        write_prom(render_prom(rows))
        return 0
    late = overdue(rows, now)
    for line in late:
        print(f"warning: {line}: rotate it (docs/runbooks/review-the-credentials.md)", file=sys.stderr)
    limited = sum(1 for r in rows if r[4] is not None)
    print(f"secret age OK — {len(rows)} SOPS keys dated, {limited} with a limit, {len(late)} past it")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
