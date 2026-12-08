#!/usr/bin/env python3
"""Hold the sensitive tier's readiness ledger to the stack it describes.

Usage:
  scripts/check_services.py              check stacks/sensitive/services.yaml
  scripts/check_services.py --self-test  run the fixtures below

WHY THIS EXISTS

stacks/sensitive/services.yaml says, for each service the family depends on,
what it holds, where that lives, what proves it is backed up, where to go when
it breaks, and whether anyone has checked its readiness by hand. A ledger like
that rots the day a service is added and nobody writes its row, or a volume
moves and the row still says "backed up". So this fails CI on the facts the
repository can check, and leaves to people only what it cannot:

  - every service in compose.yaml has a row, and every row is a service;
  - `data` and `state` are values the ledger's header defines;
  - `state` agrees with compose.yaml and scripts/backup-volumes.sh:
      volumes     at least one named volume that the nightly backup archives
      disposable  named volumes, every one in backup-volumes.sh's DISPOSABLE
      library     no named volume (its data is a host path with its own job)
      none        no named volume
  - a service with archived volumes names the backup controls, and every
    control id exists in controls/controls.yaml;
  - `part_of` names a service in the ledger;
  - a service with no healthcheck in compose.yaml says why
    (`healthcheck_exempt`), and one with a healthcheck does not;
  - `runbook` exists;
  - `restore_proven` and `review` are dates or null, and never in the future.
    A restore proven more than 180 days ago is a warning, not a failure: it is
    a reminder to rehearse, not a broken repository;
  - `holds` says what the data is and `egress` what leaves the house, on every
    row, and a service that declares egress has a route off the host: a
    network compose does not mark `internal: true` (ADR-0199). A route with
    nothing declared is not a failure: docs/privacy.md, written from this
    ledger by `make docs`, lists it as a route nothing needs.

WHAT IT DOES NOT CHECK

Whether MFA is on, sign-up is closed or a default password is gone. Those
live in each app's database and are the `review` field's job: a person looks,
and writes the date.
"""

from __future__ import annotations

import datetime
import pathlib
import re
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
LEDGER = "stacks/sensitive/services.yaml"
COMPOSE = "stacks/sensitive/compose.yaml"
BACKUP = "scripts/backup-volumes.sh"
LIBRARY_BACKUP = "scripts/backup-library.sh"
CONTROLS = "controls/controls.yaml"

DATA = {"secret", "personal", "household", "operator", "none"}
STATES = {"volumes", "library", "disposable", "none"}
KEYS = {
    "role",
    "part_of",
    "data",
    "state",
    "controls",
    "runbook",
    "healthcheck_exempt",
    "restore_proven",
    "review",
    "open",
    "holds",
    "egress",
}
REQUIRED = {"role", "data", "state", "controls", "runbook", "restore_proven", "review", "open", "holds", "egress"}
STALE_RESTORE_DAYS = 180


def yaml_load(path: pathlib.Path) -> dict:
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    from _deps import require_yaml

    return require_yaml().safe_load(path.read_text()) or {}


def table_keys(backup_text: str, table: str) -> set[str]:
    """The keys of backup-volumes.sh's `declare -A <table>=( ... )`."""
    m = re.search(rf"declare -A {table}=\((.*?)\n\)", backup_text, re.DOTALL)
    if not m:
        raise ValueError(f"{BACKUP}: no {table} table found")
    return set(re.findall(r"^\s*\[([\w.-]+)\]=", m.group(1), re.MULTILINE))


def disposable_volumes(backup_text: str) -> set[str]:
    return table_keys(backup_text, "DISPOSABLE")


def library_variable(library_text: str) -> str:
    """The .env variable backup-library.sh reads the library's path from."""
    m = re.search(r"s/\^([A-Z][A-Z0-9_]*)=//p", library_text)
    if not m:
        raise ValueError(f"{LIBRARY_BACKUP}: cannot find the variable it reads the library path from")
    return m.group(1)


def mount_sources(service: dict) -> list[str]:
    out = []
    for v in service.get("volumes") or []:
        out.append(v.split(":", 1)[0] if isinstance(v, str) else str((v or {}).get("source", "")))
    return out


def healthcheck_enabled(service: dict) -> bool:
    """A healthcheck compose will run: present, not disabled, not test NONE."""
    hc = service.get("healthcheck")
    if not isinstance(hc, dict):
        return False
    if hc.get("disable") is True:
        return False
    test = hc.get("test")
    return test not in ("NONE", ["NONE"])


def named_volumes(service: dict, declared: set[str]) -> set[str]:
    found = set()
    for v in service.get("volumes") or []:
        source = v.split(":", 1)[0] if isinstance(v, str) else (v or {}).get("source", "")
        if source in declared:
            found.add(source)
    return found


def service_networks(service: dict) -> list[str]:
    """The networks compose attaches a service to: its own list or map, else `default`."""
    nets = service.get("networks")
    if nets is None:
        return ["default"]
    return list(nets)


def routes_off_host(service: dict, networks: dict) -> bool:
    """Whether a service can reach past its host: a network compose does not make internal.

    `network_mode: none` reaches nothing and `host` reaches everything the host
    does. Compose's implicit `default` network is an ordinary bridge.
    """
    mode = service.get("network_mode")
    if mode == "none":
        return False
    if mode is not None:
        return True
    return any(not ((networks.get(n) or {}).get("internal") is True) for n in service_networks(service))


def privacy_rows(root: pathlib.Path) -> list[dict]:
    """One row per ledger service for docs/privacy.md: what it holds, and what can leave.

    `unneeded` is a route off the host with no declared egress: nothing the
    service does needs it, so it is reach an attacker inside it would have and
    the household would not miss.
    """
    ledger = (yaml_load(root / LEDGER).get("services")) or {}
    compose = yaml_load(root / COMPOSE)
    services = compose.get("services") or {}
    networks = compose.get("networks") or {}
    rows = []
    for name in sorted(set(ledger) & set(services)):
        row = ledger[name] or {}
        route = routes_off_host(services[name], networks)
        egress = row.get("egress") or []
        rows.append(
            {
                "name": name,
                "holds": row.get("holds") or "",
                "data": row.get("data"),
                "state": row.get("state"),
                "route": route,
                "egress": list(egress),
                "unneeded": route and not egress,
            }
        )
    return rows


def as_date(value: object) -> datetime.date | None | str:
    """A date, None, or the string 'bad'."""
    if value is None:
        return None
    if isinstance(value, datetime.datetime):
        return value.date()
    if isinstance(value, datetime.date):
        return value
    if isinstance(value, str):
        try:
            return datetime.date.fromisoformat(value)
        except ValueError:
            return "bad"
    return "bad"


def check(root: pathlib.Path, today: datetime.date) -> tuple[list[str], list[str]]:
    """(problems, warnings) for the ledger under root."""
    ledger = (yaml_load(root / LEDGER).get("services")) or {}
    compose = yaml_load(root / COMPOSE)
    services = compose.get("services") or {}
    networks = compose.get("networks") or {}
    declared = set((compose.get("volumes") or {}).keys())
    backup_text = (root / BACKUP).read_text()
    disposable = disposable_volumes(backup_text)
    sentinels = table_keys(backup_text, "SENTINEL")
    library_var = library_variable((root / LIBRARY_BACKUP).read_text())
    control_ids = {c.get("id") for c in (yaml_load(root / CONTROLS).get("controls") or [])}

    problems: list[str] = []
    warnings: list[str] = []
    for name in sorted(set(services) - set(ledger)):
        problems.append(f"{name} is in {COMPOSE} and has no row in {LEDGER}")
    for name in sorted(set(ledger) - set(services)):
        problems.append(f"{LEDGER} has a row for {name}, which {COMPOSE} does not run")

    for name in sorted(set(ledger) & set(services)):
        row = ledger[name] or {}
        where = f"{LEDGER}: {name}"
        for key in sorted(set(row) - KEYS):
            problems.append(f"{where}: unknown key {key!r}")
        for key in sorted(REQUIRED - set(row)):
            problems.append(f"{where}: missing {key!r}")
        if row.get("data") not in DATA:
            problems.append(f"{where}: data {row.get('data')!r} is not one of {sorted(DATA)}")
        state = row.get("state")
        if state not in STATES:
            problems.append(f"{where}: state {state!r} is not one of {sorted(STATES)}")

        vols = named_volumes(services[name], declared)
        archived = vols - disposable
        if state == "volumes" and not archived:
            problems.append(
                f"{where}: state is volumes, but none of its named volumes is archived "
                f"({sorted(vols) or 'it has none'})"
            )
        if state == "disposable" and (not vols or archived):
            problems.append(
                f"{where}: state is disposable, but {sorted(archived) or 'it has no named volume'} "
                f"{'is' if len(archived) == 1 else 'are'} not in {BACKUP}'s DISPOSABLE"
                if archived
                else f"{where}: state is disposable, but it has no named volume"
            )
        if state in {"library", "none"} and vols:
            problems.append(f"{where}: state is {state}, but it mounts named volumes {sorted(vols)}")
        # backup-volumes.sh refuses to run when an archived volume has no
        # sentinel, so "archived every night" holds only with one.
        if state == "volumes":
            for v in sorted(archived - sentinels):
                problems.append(
                    f"{where}: {v} is archived, but {BACKUP} has no SENTINEL for it, so the backup would stop"
                )
        # The library is the host path backup-library.sh reads from .env.
        # Whoever mounts it owns it and says so, and nobody else claims it.
        mounts_library = any("${" + library_var in s for s in mount_sources(services[name]))
        if mounts_library and state != "library":
            problems.append(
                f"{where}: mounts ${{{library_var}}}, which {LIBRARY_BACKUP} archives, so its state is library"
            )
        if state == "library" and not mounts_library:
            problems.append(
                f"{where}: state is library, but it does not mount ${{{library_var}}}, the path {LIBRARY_BACKUP} archives"
            )

        controls = row.get("controls") or []
        for cid in controls:
            if cid not in control_ids:
                problems.append(f"{where}: control {cid} is not in {CONTROLS}")
        if state in {"volumes", "library"} and not controls:
            problems.append(f"{where}: its data is backed up, so it names the controls that prove it")

        parent = row.get("part_of")
        if parent is not None and parent not in ledger:
            problems.append(f"{where}: part_of {parent!r} has no row")

        has_hc = healthcheck_enabled(services[name])
        exempt = row.get("healthcheck_exempt")
        if not has_hc and not exempt:
            problems.append(f"{where}: {COMPOSE} gives it no healthcheck, and healthcheck_exempt says nothing")
        if has_hc and exempt:
            problems.append(f"{where}: has a healthcheck, so healthcheck_exempt should go")

        runbook = row.get("runbook")
        if not runbook or not (root / str(runbook)).is_file():
            problems.append(f"{where}: runbook {runbook!r} does not exist")

        for key in ("restore_proven", "review"):
            d = as_date(row.get(key))
            if d == "bad":
                problems.append(f"{where}: {key} {row.get(key)!r} is not a date or null")
            elif d is not None and d > today:
                problems.append(f"{where}: {key} {d} is in the future")
            elif key == "restore_proven" and d is not None and (today - d).days > STALE_RESTORE_DAYS:
                warnings.append(f"{where}: restore last proven {d}, over {STALE_RESTORE_DAYS} days ago")

        if not isinstance(row.get("open", []), list):
            problems.append(f"{where}: open must be a list")

        if "holds" in row and not (isinstance(row["holds"], str) and row["holds"].strip()):
            problems.append(f"{where}: holds must say what the data is")
        egress = row.get("egress")
        if "egress" in row and not (isinstance(egress, list) and all(isinstance(e, str) and e.strip() for e in egress)):
            problems.append(f"{where}: egress must be a list of destinations, [] for none")
        elif egress and not routes_off_host(services[name], networks):
            problems.append(
                f"{where}: declares egress, but every network it is on is internal, so nothing it sends can leave"
            )
    return problems, warnings


def self_test() -> int:
    import shutil

    cases: list[tuple[str, bool]] = []
    today = datetime.date(2026, 12, 1)
    compose = """services:
  app:
    healthcheck: {test: ["CMD", "true"]}
    volumes: [app-data:/data]
  cache:
    healthcheck: {test: ["CMD", "true"]}
    volumes: [cache-data:/cache]
  bridge:
    volumes: []
    networks: [backend]
  photos:
    healthcheck: {test: ["CMD", "true"]}
    volumes:
      - {type: bind, source: "${LIB_DIR:-/srv/lib}", target: /data}
volumes:
  app-data:
  cache-data:
networks:
  backend: {internal: true}
"""
    backup = (
        'declare -A SENTINEL=(\n  [app-data]="./db"\n)\ndeclare -A DISPOSABLE=(\n  [cache-data]="rebuilt on start"\n)\n'
    )
    library = "SRC=\"$(sed -n 's/^LIB_DIR=//p' .env)\"\n"
    controls = "controls:\n  - id: BKP-05\n"
    good = """services:
  app: {role: r, data: personal, state: volumes, controls: [BKP-05], runbook: rb.md,
        restore_proven: 2026-09-28, review: null, open: [], holds: notes, egress: [a feed]}
  cache: {role: r, part_of: app, data: none, state: disposable, controls: [], runbook: rb.md,
          restore_proven: null, review: null, open: [], holds: a queue, egress: []}
  bridge: {role: r, data: none, state: none, controls: [], runbook: rb.md,
           healthcheck_exempt: because, restore_proven: null, review: null, open: [], holds: nothing,
           egress: []}
  photos: {role: r, data: personal, state: library, controls: [BKP-05], runbook: rb.md,
           restore_proven: null, review: null, open: [], holds: photos, egress: []}
"""

    def run(ledger: str = good, comp: str = compose, bk: str = backup) -> tuple[list[str], list[str]]:
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            for rel, text in (
                (LEDGER, ledger),
                (COMPOSE, comp),
                (BACKUP, bk),
                (LIBRARY_BACKUP, library),
                (CONTROLS, controls),
                ("rb.md", "# rb\n"),
            ):
                (root / rel).parent.mkdir(parents=True, exist_ok=True)
                (root / rel).write_text(text)
            shutil.copy(pathlib.Path(__file__).resolve().parent / "_deps.py", root / "scripts" / "_deps.py")
            return check(root, today)

    def fails(ledger: str, needle: str, comp: str = compose, bk: str = backup) -> bool:
        return any(needle in p for p in run(ledger, comp, bk)[0])

    probs, warns = run()
    cases.append(("the good ledger passes", probs == []))
    cases.append(("a restore under 180 days old warns of nothing", warns == []))
    cases += [
        ("a service with no row fails", fails(good.replace("  bridge:", "  gone:"), "bridge is in")),
        ("a row for no service fails", fails(good.replace("  bridge:", "  gone:"), "row for gone")),
        ("a false `volumes` fails", fails(good.replace("state: disposable", "state: volumes"), "none of its")),
        ("a false `disposable` fails", fails(good.replace("state: volumes", "state: disposable"), "not in")),
        ("a false `none` fails", fails(good.replace("state: volumes", "state: none"), "mounts named volumes")),
        ("an unknown control fails", fails(good.replace("[BKP-05]", "[BKP-99]"), "BKP-99 is not")),
        ("backed-up data with no control fails", fails(good.replace("[BKP-05]", "[]"), "names the controls")),
        (
            "no healthcheck and no reason fails",
            fails(good.replace("healthcheck_exempt: because, ", ""), "no healthcheck"),
        ),
        (
            "a reason beside a healthcheck fails",
            fails(
                good.replace(
                    "controls: [], runbook: rb.md,\n          ",
                    "controls: [], runbook: rb.md, healthcheck_exempt: x,\n          ",
                ),
                "should go",
            ),
        ),
        (
            "a missing runbook fails",
            fails(good.replace("runbook: rb.md,\n        restore", "runbook: nope.md,\n        restore"), "nope.md"),
        ),
        ("an unknown data class fails", fails(good.replace("data: personal", "data: private"), "data 'private'")),
        ("a part_of with no row fails", fails(good.replace("part_of: app", "part_of: ghost"), "part_of 'ghost'")),
        ("a date in the future fails", fails(good.replace("2026-09-28", "2027-01-01"), "in the future")),
        (
            "a date that is not one fails",
            fails(
                good.replace("review: null, open: [], holds: notes", "review: soon, open: [], holds: notes"),
                "not a date",
            ),
        ),
        (
            "an unknown key fails",
            fails(good.replace("role: r, data: personal", "role: r, mfa: on, data: personal"), "unknown key 'mfa'"),
        ),
    ]
    cases += [
        (
            "an archived volume with no sentinel fails",
            fails(good, "no SENTINEL for it", bk=backup.replace('[app-data]="./db"', '[other]="./x"')),
        ),
        (
            "the library's owner calling itself none fails",
            fails(
                good.replace("state: library", "state: none").replace(
                    "controls: [BKP-05], runbook: rb.md,\n           restore_proven: null",
                    "controls: [], runbook: rb.md,\n           restore_proven: null",
                ),
                "so its state is library",
            ),
        ),
        (
            "library without the library mount fails",
            fails(good, "does not mount", comp=compose.replace("${LIB_DIR:-/srv/lib}", "/srv/elsewhere")),
        ),
        (
            "a disabled healthcheck needs a reason",
            fails(
                good,
                "no healthcheck",
                comp=compose.replace(
                    'app:\n    healthcheck: {test: ["CMD", "true"]}', "app:\n    healthcheck: {disable: true}"
                ),
            ),
        ),
        (
            "a NONE healthcheck needs a reason",
            fails(
                good,
                "no healthcheck",
                comp=compose.replace(
                    'app:\n    healthcheck: {test: ["CMD", "true"]}', 'app:\n    healthcheck: {test: ["NONE"]}'
                ),
            ),
        ),
        (
            "a disabled healthcheck with a reason passes",
            run(
                good.replace(
                    "state: volumes, controls: [BKP-05], runbook: rb.md,",
                    "state: volumes, controls: [BKP-05], runbook: rb.md, healthcheck_exempt: why,",
                ),
                compose.replace(
                    'app:\n    healthcheck: {test: ["CMD", "true"]}', "app:\n    healthcheck: {disable: true}"
                ),
            )[0]
            == [],
        ),
    ]
    cases += [
        (
            "a row with no egress fails",
            fails(good.replace(", holds: photos, egress: []", ", holds: photos"), "missing 'egress'"),
        ),
        ("a row with no holds fails", fails(good.replace("holds: photos, ", ""), "missing 'holds'")),
        ("an empty holds fails", fails(good.replace("holds: photos,", "holds: '',"), "holds must say")),
        (
            "an egress that is not a list fails",
            fails(good.replace("egress: [a feed]", "egress: a feed"), "must be a list"),
        ),
        (
            "egress declared from an internal network fails",
            fails(
                good.replace("egress: []}\n  photos", "egress: [the web]}\n  photos"),
                "every network it is on is internal",
            ),
        ),
        ("network_mode none reaches nothing", not routes_off_host({"network_mode": "none"}, {})),
        ("network_mode host reaches out", routes_off_host({"network_mode": "host"}, {})),
        ("no networks means compose's default bridge", routes_off_host({}, {})),
        (
            "one ordinary network among internal ones is a route",
            routes_off_host({"networks": ["a", "b"]}, {"a": {"internal": True}}),
        ),
        ("a networks map is read by its keys", not routes_off_host({"networks": {"a": {}}}, {"a": {"internal": True}})),
    ]
    with tempfile.TemporaryDirectory() as d:
        root = pathlib.Path(d)
        for rel, text in ((LEDGER, good), (COMPOSE, compose)):
            (root / rel).parent.mkdir(parents=True, exist_ok=True)
            (root / rel).write_text(text)
        unneeded = [r["name"] for r in privacy_rows(root) if r["unneeded"]]
    cases.append(("a route with nothing declared is reported, an internal one is not", unneeded == ["cache", "photos"]))
    _, warns = run(good.replace("2026-09-28", "2026-01-01"))
    cases.append(("a restore older than 180 days warns", any("over 180 days" in w for w in warns)))
    try:
        disposable_volumes("nothing here")
        cases.append(("a backup script with no DISPOSABLE table fails", False))
    except ValueError:
        cases.append(("a backup script with no DISPOSABLE table fails", True))

    failed = [label for label, ok in cases if not ok]
    for label, ok in cases:
        print(f"  {'PASS' if ok else 'FAIL'} {label}")
    print(f"{len(cases) - len(failed)}/{len(cases)} fixtures passed")
    return 1 if failed else 0


def main() -> int:
    if "--self-test" in sys.argv[1:]:
        return self_test()
    problems, warnings = check(REPO, datetime.datetime.now(tz=datetime.UTC).date())
    for w in warnings:
        print(f"warning: {w}", file=sys.stderr)
    for p in problems:
        print(f"check_services: {p}", file=sys.stderr)
    if problems:
        return 1
    print(f"services OK — {LEDGER} agrees with {COMPOSE}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
