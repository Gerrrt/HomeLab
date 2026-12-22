#!/usr/bin/env python3
"""Upload every BloodHound collector zip on ragnarok to fimbulwinter (ADR-0213).

`bhce` (dotfiles-Offense) writes its zip into the active box's
`loot/bloodhound/`, under `~/labs/<box>` or `~/engagements/<name>`. This
watches both trees with inotifywait and, when a `.zip` there is closed or moved
in, uploads it through BloodHound CE's file-upload API: start a job, send the
zip, end the job. So the graph is loaded by the time the browser is opened.

ONE BOX AT A TIME. HackTheBox reuses domain names such as `htb.local`, so two
boxes' objects would merge in one graph. When a zip comes from a different box
directory than the last upload, the graph is cleared first and the clear is
waited out; a second zip from the same box is added to what is there.

WHAT IT NEEDS. ~/.config/bh-autoingest/config, mode 0600, KEY=VALUE lines:

    BH_URL=https://10.0.30.31:8443
    BH_USER=autoingest
    BH_PASSWORD=...
    BH_CA=/home/kali/.config/bh-autoingest/ca.pem

The user is an Administrator on fimbulwinter, because clearing the graph needs
that role. It is kept like ragnarok's console password: in this file and in the
password manager, never in this repository or SOPS (ADR-0209, ADR-0213).
`inotifywait` (inotify-tools), which finish-attack-vm.sh installs.

WHAT IT DOES NOT DO. Upload a zip that was already there when it started:
those are marked as seen, so a restart does not reload an old box over the
current one. Retry a failed upload on a timer: the zip stays on disk and the
failure is in the journal, and it is sent again on the next event in the same
loot/bloodhound/ directory, whether that is touching the file, copying it in
again, or another zip landing beside it.

Usage:
  bh_autoingest.py                 watch, as the systemd user service runs it
  bh_autoingest.py --upload ZIP    upload one zip now, clearing on a box change
  bh_autoingest.py --self-test
"""

from __future__ import annotations

import argparse
import json
import ssl
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path

HOME = Path.home()
ROOTS = (HOME / "labs", HOME / "engagements")
CONFIG = HOME / ".config" / "bh-autoingest" / "config"
STATE = HOME / ".local" / "state" / "bh-autoingest" / "state.json"
KEYS = ("BH_URL", "BH_USER", "BH_PASSWORD", "BH_CA")
TIMEOUT = 30 * 60  # how long a clear or an ingest may take before it is reported
QUIET = False  # the self-test runs on ragnarok's desktop: no notifications from it


def log(msg: str) -> None:
    print(msg, flush=True)


def notify(msg: str) -> None:
    """A desktop notification, when a desktop is there to show it."""
    if QUIET:
        return
    try:
        subprocess.run(
            ["notify-send", "-a", "bh-autoingest", "BloodHound", msg], check=False, capture_output=True, timeout=10
        )
    except (OSError, subprocess.SubprocessError):
        pass


def box_of(path: Path, roots: tuple[Path, ...] | None = None) -> Path | None:
    """The box directory a zip belongs to, or None if it is not a collector zip.

    A collector zip is a `.zip` whose parent is `loot/bloodhound` somewhere under
    one of the roots. The box is the directory holding that `loot/`, so a zip in
    ~/labs/sauna/loot/bloodhound/ belongs to ~/labs/sauna.
    """
    roots = ROOTS if roots is None else roots
    if path.suffix.lower() != ".zip":
        return None
    parent = path.parent
    if parent.name != "bloodhound" or parent.parent.name != "loot":
        return None
    box = parent.parent.parent
    if not any(box == r or r in box.parents for r in roots):
        return None
    return None if box in roots else box


def read_config(path: Path) -> dict[str, str]:
    """KEY=VALUE lines. Refuses a file others can read, or one missing a key."""
    if path.stat().st_mode & 0o077:
        raise SystemExit(f"{path} is readable by others: chmod 600 {path}")
    cfg = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        cfg[k.strip()] = v.strip().strip('"').strip("'")
    missing = [k for k in KEYS if not cfg.get(k)]
    if missing:
        raise SystemExit(f"{path} has no {', '.join(missing)}")
    return cfg


def load_state(path: Path) -> dict:
    try:
        state = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        state = {}
    state.setdefault("box", None)
    state.setdefault("seen", {})
    return state


def save_state(path: Path, state: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1) + "\n", encoding="utf-8")
    tmp.replace(path)


def stamp(path: Path) -> str:
    st = path.stat()
    return f"{st.st_size}:{st.st_mtime_ns}"


def complete_zip(path: Path) -> bool:
    """True if the zip's central directory reads: a half-written one does not."""
    try:
        with zipfile.ZipFile(path) as z:
            return bool(z.namelist())
    except (OSError, zipfile.BadZipFile):
        return False


class BloodHound:
    """The four calls the watcher makes, over BloodHound CE's v2 API."""

    def __init__(self, url: str, user: str, password: str, ca: str | None):
        self.url = url.rstrip("/")
        self.user, self.password = user, password
        self.ctx = ssl.create_default_context(cafile=ca) if ca else None
        self.token: str | None = None
        # A clear is queued, not done, when its call returns: the datapipe can
        # still read idle for a moment before it starts purging.
        self.settle = 60.0

    def call(
        self, method: str, path: str, body: bytes | None = None, ctype: str = "application/json", auth: bool = True
    ) -> dict:
        req = urllib.request.Request(self.url + path, data=body, method=method)
        if body is not None:
            req.add_header("Content-Type", ctype)
        if auth:
            req.add_header("Authorization", f"Bearer {self.token}")
        with urllib.request.urlopen(req, timeout=120, context=self.ctx) as r:
            raw = r.read()
        return json.loads(raw) if raw.strip() else {}

    def login(self) -> None:
        body = json.dumps({"login_method": "secret", "username": self.user, "secret": self.password}).encode()
        data = self.call("POST", "/api/v2/login", body, auth=False)["data"]
        if data.get("auth_expired"):
            raise RuntimeError(f"{self.user}'s password has expired: log in once in the browser and set it")
        self.token = data["session_token"]

    def datapipe(self) -> dict:
        return self.call("GET", "/api/v2/datapipe/status").get("data", {})

    def wait_idle(self, since: str | None = None, timeout: float = TIMEOUT, poll: float = 5) -> dict:
        """Wait for the datapipe to be idle, and past `since` if given."""
        end = time.monotonic() + timeout
        while True:
            st = self.datapipe()
            if st.get("status") == "idle" and (since is None or st.get("last_complete_analysis_at", "") > since):
                return st
            if time.monotonic() > end:
                raise RuntimeError(f"the datapipe is still {st.get('status')!r} after {timeout:.0f}s")
            time.sleep(poll)

    def wait_busy(self, poll: float = 1) -> None:
        """Give a queued job up to `settle` seconds to leave idle."""
        end = time.monotonic() + self.settle
        while time.monotonic() < end and self.datapipe().get("status") == "idle":
            time.sleep(poll)

    def clear(self) -> None:
        body = json.dumps(
            {
                "deleteCollectedGraphData": True,
                "deleteFileIngestHistory": False,
                "deleteDataQualityHistory": False,
                "deleteAssetGroupSelectors": [],
                "deleteSourceKinds": [],
                "deleteRelationships": [],
            }
        ).encode()
        self.call("POST", "/api/v2/clear-database", body)

    def upload(self, zip_path: Path) -> None:
        job = self.call("POST", "/api/v2/file-upload/start")["data"]["id"]
        self.call("POST", f"/api/v2/file-upload/{job}", zip_path.read_bytes(), "application/zip")
        self.call("POST", f"/api/v2/file-upload/{job}/end")


def ingest(bh: BloodHound, zip_path: Path, state: dict, state_path: Path, wait: bool = True) -> None:
    """Upload one zip, clearing the graph first if it is from another box."""
    box = box_of(zip_path)
    if box is None:
        raise ValueError(f"{zip_path} is not under a box's loot/bloodhound/")
    bh.login()
    if state["box"] != str(box):
        log(f"new box {box.name}: clearing the graph (last was {state['box'] or 'none'})")
        bh.clear()
        if wait:
            bh.wait_busy()
            bh.wait_idle()
        state["box"] = str(box)
    before = bh.datapipe().get("last_complete_analysis_at", "")
    bh.upload(zip_path)
    state["seen"][str(zip_path)] = stamp(zip_path)
    save_state(state_path, state)
    log(f"uploaded {zip_path}")
    if wait:
        bh.wait_idle(since=before)
        log(f"{box.name}: ingested and analysed")
        notify(f"{box.name}: the graph is ready ({zip_path.name})")


def unseen(directory: Path, state: dict) -> list[Path]:
    """Complete collector zips in a loot/bloodhound/ dir not uploaded as they are now."""
    out = []
    for p in sorted(directory.glob("*.zip")):
        try:
            if state["seen"].get(str(p)) != stamp(p) and complete_zip(p):
                out.append(p)
        except OSError:
            continue
    return out


def mark_existing(state: dict, roots: tuple[Path, ...] | None = None) -> int:
    """Mark every zip already on disk as seen, so a restart reloads nothing."""
    roots = ROOTS if roots is None else roots
    n = 0
    for root in roots:
        for p in root.glob("**/loot/bloodhound/*.zip"):
            if box_of(p, roots) is not None:
                state["seen"][str(p)] = stamp(p)
                n += 1
    return n


def watch(bh: BloodHound) -> int:
    for r in ROOTS:
        r.mkdir(parents=True, exist_ok=True)
    state = load_state(STATE)
    log(f"marked {mark_existing(state)} existing zip(s) as seen")
    save_state(STATE, state)
    cmd = [
        "inotifywait",
        "-m",
        "-r",
        "-q",
        "-e",
        "close_write,moved_to,create",
        "--format",
        "%e %w%f",
        *map(str, ROOTS),
    ]
    with subprocess.Popen(cmd, stdout=subprocess.PIPE, text=True) as proc:
        log(f"watching {', '.join(map(str, ROOTS))}")
        assert proc.stdout is not None
        for line in proc.stdout:
            events, _, name = line.rstrip("\n").partition(" ")
            path = Path(name)
            # A new loot/bloodhound/ dir may get its zip before inotifywait has
            # added a watch on it, so its creation is a reason to look inside.
            directory = path if "ISDIR" in events else path.parent
            if directory.name != "bloodhound" or directory.parent.name != "loot":
                continue
            if "ISDIR" in events:
                time.sleep(2)
            for z in unseen(directory, state):
                try:
                    ingest(bh, z, state, STATE)
                except (OSError, ValueError, RuntimeError, KeyError, urllib.error.URLError) as e:
                    log(f"FAILED {z}: {e}")
                    notify(f"upload of {z.name} failed: see journalctl --user -u bh-autoingest")
    return proc.returncode or 1


def self_test() -> int:
    import http.server
    import tempfile

    global QUIET
    QUIET = True

    failed = 0

    def expect(cond: bool, what: str) -> None:
        nonlocal failed
        print(f"{'PASS' if cond else 'FAIL'} {what}")
        failed += not cond

    roots = (Path("/h/labs"), Path("/h/engagements"))
    expect(
        box_of(Path("/h/labs/sauna/loot/bloodhound/x.zip"), roots) == Path("/h/labs/sauna"),
        "a lab zip belongs to its box",
    )
    expect(
        box_of(Path("/h/engagements/acme/loot/bloodhound/X.ZIP"), roots) == Path("/h/engagements/acme"),
        "an engagement zip, any case",
    )
    expect(
        box_of(Path("/h/labs/a/b/loot/bloodhound/x.zip"), roots) == Path("/h/labs/a/b"),
        "a nested box is the dir above loot/",
    )
    expect(box_of(Path("/h/labs/sauna/loot/bloodhound/x.json"), roots) is None, "not a zip")
    expect(box_of(Path("/h/labs/sauna/loot/x.zip"), roots) is None, "not in loot/bloodhound")
    expect(box_of(Path("/h/labs/sauna/bloodhound/x.zip"), roots) is None, "bloodhound/ not under loot/")
    expect(box_of(Path("/tmp/sauna/loot/bloodhound/x.zip"), roots) is None, "outside the roots")
    expect(box_of(Path("/h/labs/loot/bloodhound/x.zip"), roots) is None, "a root is not a box")

    calls: list[tuple[str, str, str]] = []
    ends: list[int] = []
    pipe = {"status": "idle", "last_complete_analysis_at": "2026-01-01T00:00:00Z"}

    class Fake(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a):  # quiet
            pass

        def do_GET(self):
            calls.append(("GET", self.path, self.headers.get("Authorization", "")))
            self.reply({"data": dict(pipe)})

        def do_POST(self):
            n = int(self.headers.get("Content-Length", 0))
            body = self.rfile.read(n)
            calls.append(("POST", self.path, self.headers.get("Content-Type", "")))
            if self.path == "/api/v2/login":
                creds = json.loads(body)
                ok = creds == {"login_method": "secret", "username": "u", "secret": "p"}
                self.reply({"data": {"session_token": "tok", "auth_expired": not ok}})
            elif self.path == "/api/v2/file-upload/start":
                self.reply({"data": {"id": 7}})
            else:
                if self.path == "/api/v2/clear-database":
                    expect(json.loads(body)["deleteCollectedGraphData"] is True, "the clear deletes the graph")
                    expect(json.loads(body)["deleteFileIngestHistory"] is False, "and keeps the ingest history")
                if self.path.endswith("/end"):
                    ends.append(1)
                    pipe["last_complete_analysis_at"] = f"2026-01-{len(ends) + 1:02d}T00:00:00Z"
                self.send_response(200 if self.path != "/api/v2/file-upload/7" or body[:2] == b"PK" else 400)
                self.end_headers()

        def reply(self, obj):
            raw = json.dumps(obj).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

    srv = http.server.HTTPServer(("127.0.0.1", 0), Fake)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    url = f"http://127.0.0.1:{srv.server_address[1]}"

    with tempfile.TemporaryDirectory() as td:
        global ROOTS
        saved_roots = ROOTS
        ROOTS = (Path(td) / "labs", Path(td) / "engagements")
        try:
            d = ROOTS[0] / "sauna" / "loot" / "bloodhound"
            d.mkdir(parents=True)
            z = d / "20260101_bh.zip"
            with zipfile.ZipFile(z, "w") as zf:
                zf.writestr("users.json", "{}")
            (d / "half.zip").write_bytes(b"PK\x03\x04 not finished")
            state_path = Path(td) / "state.json"
            state = load_state(state_path)
            expect(state == {"box": None, "seen": {}}, "no state file is an empty state")
            expect(unseen(d, state) == [z], "a complete zip is unseen, a half-written one is skipped")

            bh = BloodHound(url, "u", "p", None)
            bh.settle = 0.1
            ingest(bh, z, state, state_path)
            paths = [c[1] for c in calls if c[0] == "POST"]
            expect(
                paths
                == [
                    "/api/v2/login",
                    "/api/v2/clear-database",
                    "/api/v2/file-upload/start",
                    "/api/v2/file-upload/7",
                    "/api/v2/file-upload/7/end",
                ],
                "a new box: login, clear, start, send, end",
            )
            expect(("POST", "/api/v2/file-upload/7", "application/zip") in calls, "the zip is sent as application/zip")
            expect(all(c[2] == "Bearer tok" for c in calls if c[0] == "GET"), "calls after login carry the token")
            expect(load_state(state_path)["box"] == str(d.parent.parent), "the box is remembered")
            expect(unseen(d, load_state(state_path)) == [], "and the zip is seen")

            calls.clear()
            z2 = d / "20260102_bh.zip"
            with zipfile.ZipFile(z2, "w") as zf:
                zf.writestr("computers.json", "{}")
            ingest(bh, z2, state, state_path)
            expect(
                "/api/v2/clear-database" not in [c[1] for c in calls], "a second zip from the same box does not clear"
            )

            calls.clear()
            e = ROOTS[1] / "acme" / "loot" / "bloodhound"
            e.mkdir(parents=True)
            z3 = e / "acme.zip"
            with zipfile.ZipFile(z3, "w") as zf:
                zf.writestr("groups.json", "{}")
            ingest(bh, z3, state, state_path, wait=False)
            expect("/api/v2/clear-database" in [c[1] for c in calls], "a zip from another box clears first")

            fresh = {"box": None, "seen": {}}
            expect(
                mark_existing(fresh, ROOTS) == 4, "every zip already on disk is marked as seen, a half-written one too"
            )
            expect(unseen(d, fresh) == [], "so a restart uploads none of them")

            try:
                ingest(bh, Path(td) / "x.zip", state, state_path)
                expect(False, "a zip outside a box is refused")
            except ValueError:
                expect(True, "a zip outside a box is refused")

            try:
                BloodHound(url, "u", "wrong", None).login()
                expect(False, "an expired password is reported")
            except RuntimeError:
                expect(True, "an expired password is reported")

            pipe["status"] = "ingesting"
            try:
                bh.wait_idle(timeout=0.2, poll=0.05)
                expect(False, "a datapipe that stays busy is reported")
            except RuntimeError:
                expect(True, "a datapipe that stays busy is reported")
            pipe["status"] = "idle"

            cfg = Path(td) / "config"
            cfg.write_text("# c\nBH_URL=https://x:8443\nBH_USER='u'\nBH_PASSWORD=p=q\nBH_CA=/c.pem\n", encoding="utf-8")
            cfg.chmod(0o600)
            expect(read_config(cfg)["BH_PASSWORD"] == "p=q" and read_config(cfg)["BH_USER"] == "u", "the config parses")
            cfg.chmod(0o644)
            try:
                read_config(cfg)
                expect(False, "a config others can read is refused")
            except SystemExit:
                expect(True, "a config others can read is refused")
            cfg.write_text("BH_URL=https://x\n", encoding="utf-8")
            cfg.chmod(0o600)
            try:
                read_config(cfg)
                expect(False, "a config missing keys is refused")
            except SystemExit:
                expect(True, "a config missing keys is refused")
        finally:
            ROOTS = saved_roots
            srv.shutdown()

    print(f"bh_autoingest: {'all passed' if not failed else f'{failed} FAILED'}")
    return 1 if failed else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--upload", type=Path, metavar="ZIP")
    args = ap.parse_args()
    if args.self_test:
        return self_test()
    cfg = read_config(CONFIG)
    if not cfg["BH_URL"].startswith("https://"):
        raise SystemExit("BH_URL must be https://")
    bh = BloodHound(cfg["BH_URL"], cfg["BH_USER"], cfg["BH_PASSWORD"], cfg["BH_CA"])
    if args.upload:
        state = load_state(STATE)
        ingest(bh, args.upload.resolve(), state, STATE)
        return 0
    return watch(bh)


if __name__ == "__main__":
    sys.exit(main())
