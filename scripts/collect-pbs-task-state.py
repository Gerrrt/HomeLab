#!/usr/bin/env python3
"""What golem's Proxmox Backup Server last did, as metrics the lab can see (#485, ADR-0053).

THE GAP. ADR-0053 and ADR-0027 both say a verify job's outcome has to reach
where the lab already looks, because a verify nobody watches is a green check
with nothing behind it. PBS keeps that outcome to itself: its task log and its
web UI on golem, which nobody opens unless something is already wrong. golem's
Alloy agent ships host metrics and logs, and neither says whether last
Sunday's verify passed. This is where it is answered.

WHAT IT READS. PBS's own job-state API, through `proxmox-backup-debug api get`
as root on golem, so no token or password is involved:

    /admin/verify, /admin/prune, /admin/gc   each job's last run: its state
                                             (`OK`, `WARNINGS: n`, or the
                                             error) and when it ended
    /admin/datastore                         the datastores
    /admin/datastore/<store>/snapshots       every snapshot: its verify state
                                             and each file's crypt mode
    /nodes/localhost/tasks (reader)          restores: each reader session,
                                             and the first lines of its log

WHAT IT WRITES, to pbs-task-state.prom in the textfile directory:

    homelab_pbs_job_last_run_ok{store, kind, pbs_job}                1 when the last
        run ended `OK`, 0 otherwise. `WARNINGS: n` is 0 on purpose: a verify
        or prune that warned is one to read. Absent for a job that has never
        run, because never having run is not having failed.
    homelab_pbs_job_last_run_end_timestamp_seconds{store, kind, pbs_job}
        When the last run ended; 0 when it never has, so a verify job that
        has never run reads as overdue rather than as absent.
    homelab_pbs_snapshots{store, verify}                         snapshots by
        verify state: `ok`, `failed`, or `none` for never verified. All
        three always, at 0 when empty, so a failure appearing is a value
        changing and not a series being born.
    homelab_pbs_snapshots_unencrypted{store}                     snapshots with
        any data archive whose crypt mode is not `encrypt`. ADR-0053
        encrypts every backup on Saruman before it leaves, so this is 0 or
        the job was set up wrong. Not "has a key fingerprint": PBS writes
        one for a `sign-only` backup too, whose data is in the clear. The
        manifest, `index.json.blob`, is `sign-only` in every backup, and
        `client.log.blob` carries no mode; neither is data, so neither
        counts. A snapshot with no data archive at all cannot be shown to
        be encrypted, and counts.
    homelab_pbs_jobs{store, kind}                                how many jobs
        of each kind each datastore has, 0 included. A verify job deleted
        or never made leaves no last-run series to be overdue; this is
        what PbsNoVerifyJob reads instead.
    homelab_pbs_snapshot_newest_timestamp_seconds{store}         the newest
        backup's time; 0 for an empty store, which is not one being
        backed up.
    homelab_pbs_restore_last_timestamp_seconds{store}            when the
        newest restore of a disk image from the store ended. A restore is a
        reader task that ended `OK` and whose log registers a `drive-*` or
        `*.didx` archive as downloadable. A nightly backup opens no reader.
        PVE's *Show Configuration* opens one that fetches only the `.blob`
        files, so it does not count. 0 when the task log holds no restore, so
        a store never restored from reads as overdue, not as absent. A read
        is not a boot: the boot check is still the operator's (runbook §9).

`kind` is verify, prune or gc, and `pbs_job` is the job's ID; a garbage
collection's is its store. Not `job`, which Prometheus already uses for the
scrape job and would rename this one away from.

A READING THAT FAILS WRITES NOTHING. Any API call that errors, or answers with
something this cannot parse, leaves the last file in place and exits non-zero,
so the journal says why and PbsTaskStateStale says that the answer stopped.
Writing zeros instead would make "PBS is down" read as "PBS has nothing to
verify".

NO BACKUP CONTENT. Job states, snapshot times, verify states and crypt
modes. Nothing reads what is inside a backup.

Usage: scripts/collect-pbs-task-state.py [--print]
       scripts/collect-pbs-task-state.py --self-test
"""

import json
import os
import socket
import subprocess
import sys

TEXTFILE_DIR = os.environ.get("TEXTFILE_DIR", "/var/lib/node_exporter/textfile_collector")
PROM = os.path.join(TEXTFILE_DIR, "pbs-task-state.prom")
DEBUG = os.environ.get("PBS_DEBUG", "/usr/sbin/proxmox-backup-debug")

KINDS = (("verify", "/admin/verify"), ("prune", "/admin/prune"), ("gc", "/admin/gc"))
VERIFY_STATES = ("ok", "failed", "none")
# In every snapshot and not data: the manifest is signed, never encrypted, and
# the client log is uploaded without a crypt mode.
NOT_DATA = ("index.json.blob", "client.log.blob")


class ReadError(Exception):
    pass


def api_get(path, *args):
    try:
        out = subprocess.run(
            [DEBUG, "api", "get", path, *args, "--output-format", "json"],
            capture_output=True,
            text=True,
            timeout=300,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as e:
        raise ReadError(f"{path}: {e}") from e
    if out.returncode != 0:
        raise ReadError(f"{path}: {(out.stderr or out.stdout).strip() or f'exit {out.returncode}'}")
    try:
        return json.loads(out.stdout)
    except json.JSONDecodeError as e:
        raise ReadError(f"{path}: not JSON ({e})") from e


def esc(v):
    return str(v).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def labels(**kv):
    return "{" + ",".join(f'{k}="{esc(v)}"' for k, v in kv.items()) + "}"


def job_rows(kind, entries):
    """One row per job: (store, kind, job, ok-or-None, end).

    A GC's status has no `id`; its job is its store. `ok` is None for a job
    that has never run, which has no `last-run-state` at all.
    """
    if not isinstance(entries, list):
        raise ReadError(f"/admin/{kind}: expected a list")
    rows = []
    for e in entries:
        store = e.get("store")
        if not store:
            raise ReadError(f"/admin/{kind}: an entry with no store")
        job = e.get("id") or store
        state = e.get("last-run-state")
        ok = None if state is None else int(state == "OK")
        end = int(e.get("last-run-endtime") or 0)
        rows.append((store, kind, job, ok, end))
    return rows


def snapshot_summary(snapshots):
    """(counts by verify state, unencrypted count, newest backup time)."""
    if not isinstance(snapshots, list):
        raise ReadError("snapshots: expected a list")
    counts = dict.fromkeys(VERIFY_STATES, 0)
    unencrypted = 0
    newest = 0
    for s in snapshots:
        state = (s.get("verification") or {}).get("state") or "none"
        # Anything PBS adds later counts as not verified OK, which is what it is.
        counts[state if state in counts else "failed"] += 1
        data = [f for f in (s.get("files") or []) if f.get("filename") not in NOT_DATA]
        if not data or any(f.get("crypt-mode") != "encrypt" for f in data):
            unencrypted += 1
        newest = max(newest, int(s.get("backup-time") or 0))
    return counts, unencrypted, newest


def is_image_restore(log_lines):
    """Whether a reader task's log shows a disk image being read.

    A restore registers each image's index before fetching chunks:
    `register chunks in 'drive-scsi0.img.fidx' as downloadable.` A container's
    archive is a `.didx`. *Show Configuration* fetches only blobs.
    """
    for line in log_lines:
        if "register chunks in '" in line and "as downloadable" in line:
            name = line.split("register chunks in '", 1)[1].split("'", 1)[0]
            if name.startswith("drive-") or name.endswith(".didx"):
                return True
    return False


def restore_times(tasks, read_log, stores):
    """{store: end of the newest image restore}, 0 for a store with none.

    tasks: /nodes/localhost/tasks entries. read_log(upid) returns the first
    lines of that task's log, and is called newest first, only until each
    store has its answer.
    """
    if not isinstance(tasks, list):
        raise ReadError("/nodes/localhost/tasks: expected a list")
    newest = dict.fromkeys(stores, 0)
    readers = [
        t
        for t in tasks
        if t.get("worker_type") == "reader" and t.get("status") == "OK" and t.get("endtime") and t.get("upid")
    ]
    for t in sorted(readers, key=lambda t: int(t["endtime"]), reverse=True):
        store = str(t.get("worker_id") or "").split(":", 1)[0]
        if store not in newest or newest[store]:
            continue
        if is_image_restore(read_log(t["upid"])):
            newest[store] = int(t["endtime"])
        if all(newest.values()):
            break
    return newest


def job_counts(jobs, stores):
    """{(store, kind): n} for every datastore and kind, 0 included."""
    counts = {(st, k): 0 for st in stores for k, _ in KINDS}
    for st, k, *_ in jobs:
        counts[(st, k)] = counts.get((st, k), 0) + 1
    return counts


def render(host, jobs, stores, restores=None):
    """jobs: job_rows output. stores: {store: snapshot_summary output}.
    restores: restore_times output; a store missing from it reads 0."""
    restores = restores or {}
    out = []

    def metric(name, help_, type_, samples):
        out.append(f"# HELP {name} {help_}")
        out.append(f"# TYPE {name} {type_}")
        out.extend(f"{name}{labels(host=host, **lab)} {val}" for lab, val in samples)

    metric(
        "homelab_pbs_job_last_run_ok",
        "1 when the job's last run ended OK; absent if it has never run.",
        "gauge",
        [({"store": s, "kind": k, "pbs_job": j}, ok) for s, k, j, ok, _ in jobs if ok is not None],
    )
    metric(
        "homelab_pbs_job_last_run_end_timestamp_seconds",
        "When the job's last run ended; 0 if it never has.",
        "gauge",
        [({"store": s, "kind": k, "pbs_job": j}, end) for s, k, j, _, end in jobs],
    )
    metric(
        "homelab_pbs_snapshots",
        "Snapshots in the datastore, by verify state (none is never verified).",
        "gauge",
        [({"store": st, "verify": v}, c[v]) for st, (c, _, _) in sorted(stores.items()) for v in VERIFY_STATES],
    )
    metric(
        "homelab_pbs_snapshots_unencrypted",
        "Snapshots with a data archive whose crypt mode is not encrypt.",
        "gauge",
        [({"store": st}, u) for st, (_, u, _) in sorted(stores.items())],
    )
    metric(
        "homelab_pbs_jobs",
        "Jobs of each kind configured for the datastore.",
        "gauge",
        [({"store": st, "kind": k}, n) for (st, k), n in sorted(job_counts(jobs, stores).items())],
    )
    metric(
        "homelab_pbs_snapshot_newest_timestamp_seconds",
        "The newest snapshot's backup time; 0 for an empty datastore.",
        "gauge",
        [({"store": st}, n) for st, (_, _, n) in sorted(stores.items())],
    )
    metric(
        "homelab_pbs_restore_last_timestamp_seconds",
        "When the newest restore of a disk image from the datastore ended; 0 if none is in the task log.",
        "gauge",
        [({"store": st}, restores.get(st, 0)) for st in sorted(stores)],
    )
    return "\n".join(out) + "\n"


def collect():
    jobs = []
    for kind, path in KINDS:
        jobs.extend(job_rows(kind, api_get(path)))
    datastores = api_get("/admin/datastore")
    if not isinstance(datastores, list):
        raise ReadError("/admin/datastore: expected a list")
    stores = {}
    for d in datastores:
        store = d.get("store")
        if not store:
            raise ReadError("/admin/datastore: an entry with no store")
        stores[store] = snapshot_summary(api_get(f"/admin/datastore/{store}/snapshots"))
    tasks = api_get("/nodes/localhost/tasks", "--typefilter", "reader", "--limit", "10000")

    def read_log(upid):
        lines = api_get(f"/nodes/localhost/tasks/{upid}/log", "--limit", "50")
        if not isinstance(lines, list):
            raise ReadError(f"{upid}: log is not a list")
        return [str(entry.get("t", "")) for entry in lines if isinstance(entry, dict)]

    return jobs, stores, restore_times(tasks, read_log, stores)


def self_test():
    failed = 0

    def check(name, expect, got):
        nonlocal failed
        if got == expect:
            print(f"\033[0;32m  PASS\033[0m {name}")
        else:
            print(f"\033[0;31m  FAIL\033[0m {name}\n       got      {got!r}\n       expected {expect!r}")
            failed = 1

    # golem's own answers on 2026-10-04, the morning after its first nightly
    # run: the weekly verify had passed all seven snapshots.
    verify = json.loads(
        '[{"id":"weekly","ignore-verified":true,"last-run-endtime":1791110495,"last-run-state":"OK",'
        '"last-run-upid":"UPID:golem:000030B1:000082AF:0000000F:6AC223A0:verificationjob:erebor\\\\x3aweekly:root@pam:",'
        '"next-run":1791712800,"outdated-after":30,"schedule":"sun 03:00","store":"erebor"}]'
    )
    prune = json.loads(
        '[{"id":"daily","keep-daily":7,"keep-monthly":3,"keep-weekly":4,"last-run-endtime":1791097200,'
        '"last-run-state":"OK","last-run-upid":"UPID:golem:000030B1:000082AF:0000000D:6AC1F970:prunejob:erebor:root@pam:",'
        '"next-run":1791183600,"schedule":"daily","store":"erebor"}]'
    )
    # A garbage collection that has never run: no last-run fields, upid null.
    gc_never = json.loads(
        '[{"disk-bytes":0,"disk-chunks":0,"index-data-bytes":0,"index-file-count":0,"next-run":1791626400,'
        '"pending-bytes":0,"pending-chunks":0,"removed-bad":0,"removed-bytes":0,"removed-chunks":0,'
        '"schedule":"sat 03:00","still-bad":0,"store":"erebor","upid":null}]'
    )
    # golem's first garbage collection, run by hand that morning so this
    # fixture is a real answer: it removed nothing, as a first run must not.
    gc_ran = json.loads(
        '[{"cache-stats":{"hits":84482,"misses":52746},"disk-bytes":115363386675,"disk-chunks":52747,'
        '"duration":684,"index-data-bytes":575554027520,"index-file-count":20,"last-run-endtime":1791118715,'
        '"last-run-state":"OK","next-run":1791626400,"pending-bytes":4732488637,"pending-chunks":3180,'
        '"removed-bad":0,"removed-bytes":0,"removed-chunks":0,"schedule":"sat 03:00","still-bad":0,'
        '"store":"erebor","upid":"UPID:golem:000030B1:000082AF:00000010:6AC24ACF:garbage_collection:erebor:root@pam:"}]'
    )
    snap_ok = json.loads(
        '{"backup-id":"152","backup-time":1791087763,"backup-type":"vm","comment":"titan",'
        '"fingerprint":"8d:80:00:ab:90:fc:ea:9a:d6:1a:52:5b:eb:71:d0:e9:d5:dd:d1:85:0e:41:85:51:27:a7:3f:a0:61:b1:a9:50",'
        '"files":[{"crypt-mode":"encrypt","filename":"qemu-server.conf.blob","size":606},'
        '{"crypt-mode":"encrypt","filename":"drive-scsi0.img.fidx","size":85899345920},'
        '{"crypt-mode":"sign-only","filename":"index.json.blob","size":662},'
        '{"filename":"client.log.blob","size":3216}],'
        '"owner":"pve@pbs!saruman","protected":false,"size":85904082241,'
        '"verification":{"state":"ok","upid":"UPID:golem:000030B1:000082AF:0000000F:6AC223A0:verificationjob:erebor\\\\x3aweekly:root@pam:"}}'
    )
    # The same snapshot before Sunday's verify: PBS omits the key entirely.
    snap_new = {k: v for k, v in snap_ok.items() if k != "verification"} | {"backup-time": 1791093000}
    snap_bad = snap_ok | {"verification": {"state": "failed", "upid": "UPID:x"}}

    def with_modes(mode):
        return snap_ok | {
            "files": [
                f | ({"crypt-mode": mode} if "crypt-mode" in f and f["filename"] != "index.json.blob" else {})
                for f in snap_ok["files"]
            ]
        }

    snap_plain = {k: v for k, v in with_modes("none").items() if k != "fingerprint"}
    # Signed with the key, so it HAS a fingerprint, and its data is in the clear.
    snap_signed = with_modes("sign-only")

    check("verify job that ran OK", [("erebor", "verify", "weekly", 1, 1791110495)], job_rows("verify", verify))
    check("prune job that ran OK", [("erebor", "prune", "daily", 1, 1791097200)], job_rows("prune", prune))
    check(
        "gc never run: no verdict, end 0, job is the store",
        [("erebor", "gc", "erebor", None, 0)],
        job_rows("gc", gc_never),
    )
    check("gc that ran OK", [("erebor", "gc", "erebor", 1, 1791118715)], job_rows("gc", gc_ran))
    failed_verify = [verify[0] | {"last-run-state": "verification failed - please check the log for details"}]
    check("verify job that failed", 0, job_rows("verify", failed_verify)[0][3])
    check("a job that warned is not OK", 0, job_rows("prune", [prune[0] | {"last-run-state": "WARNINGS: 1"}])[0][3])
    check("no jobs configured is no rows", [], job_rows("verify", []))
    try:
        job_rows("verify", {"data": []})
        check("an answer that is not a list is refused", "ReadError", "accepted")
    except ReadError:
        check("an answer that is not a list is refused", "ReadError", "ReadError")

    check("verified, encrypted", ({"ok": 1, "failed": 0, "none": 0}, 0, 1791087763), snapshot_summary([snap_ok]))
    check(
        "one of each verify state, newest wins",
        ({"ok": 1, "failed": 1, "none": 1}, 0, 1791093000),
        snapshot_summary([snap_ok, snap_bad, snap_new]),
    )
    check(
        "a snapshot with no fingerprint is unencrypted",
        ({"ok": 1, "failed": 0, "none": 0}, 1, 1791087763),
        snapshot_summary([snap_plain]),
    )
    check(
        "sign-only has a fingerprint and is still unencrypted",
        ({"ok": 1, "failed": 0, "none": 0}, 1, 1791087763),
        snapshot_summary([snap_signed]),
    )
    check(
        "the sign-only manifest and mode-less log do not make a backup unencrypted", 0, snapshot_summary([snap_ok])[1]
    )
    check(
        "a snapshot with no data archive counts as unencrypted",
        1,
        snapshot_summary([snap_ok | {"files": [{"crypt-mode": "sign-only", "filename": "index.json.blob"}]}])[1],
    )
    check(
        "an unknown verify state counts as not ok",
        ({"ok": 0, "failed": 1, "none": 0}, 0, 1791087763),
        snapshot_summary([snap_ok | {"verification": {"state": "something-new"}}]),
    )
    check("an empty datastore", ({"ok": 0, "failed": 0, "none": 0}, 0, 0), snapshot_summary([]))

    text = render(
        "golem",
        job_rows("verify", verify) + job_rows("gc", gc_never),
        {"erebor": snapshot_summary([snap_ok, snap_new])},
    )
    check(
        "a never-run gc has an end time and no ok series",
        (True, False),
        (
            'homelab_pbs_job_last_run_end_timestamp_seconds{host="golem",store="erebor",kind="gc",pbs_job="erebor"} 0'
            in text,
            'kind="gc"'
            in "".join(line for line in text.splitlines() if line.startswith("homelab_pbs_job_last_run_ok")),
        ),
    )
    check(
        "all three verify states are written",
        [
            'homelab_pbs_snapshots{host="golem",store="erebor",verify="ok"} 1',
            'homelab_pbs_snapshots{host="golem",store="erebor",verify="failed"} 0',
            'homelab_pbs_snapshots{host="golem",store="erebor",verify="none"} 1',
        ],
        [line for line in text.splitlines() if line.startswith("homelab_pbs_snapshots{")],
    )
    check(
        "a datastore with no verify job reads 0, not absent",
        {("erebor", "verify"): 0, ("erebor", "prune"): 1, ("erebor", "gc"): 1},
        job_counts(job_rows("prune", prune) + job_rows("gc", gc_never), {"erebor": None}),
    )
    check("a label value is escaped", '{host="a\\"b"}', labels(host='a"b'))

    # golem's reader tasks for 2026-11-26's restore of 150: one session per
    # image, and their logs' first lines as PBS wrote them.
    def reader(n, end, status="OK", store="erebor"):
        return {
            "upid": f"UPID:{n}",
            "worker_type": "reader",
            "worker_id": f"{store}:vm/150/6B07BCD7",
            "status": status,
            "starttime": end - 10,
            "endtime": end,
            "user": "pve@pbs!saruman",
        }

    head = [
        "2026-11-26T21:37:28-08:00: starting new backup reader datastore 'erebor': \"/mnt/datastore/erebor\"",
        "2026-11-26T21:37:28-08:00: protocol upgrade done",
        "2026-11-26T21:37:28-08:00: GET /download",
        '2026-11-26T21:37:28-08:00: download "/mnt/datastore/erebor/vm/150/2026-11-26T05:00:07Z/index.json.blob"',
    ]
    disk = head + [
        '2026-11-26T21:37:28-08:00: download "/mnt/datastore/erebor/vm/150/2026-11-26T05:00:07Z/drive-scsi0.img.fidx"',
        "2026-11-26T21:37:28-08:00: register chunks in 'drive-scsi0.img.fidx' as downloadable.",
    ]
    conf = head + [
        '2026-11-26T21:37:28-08:00: download "/mnt/datastore/erebor/vm/150/2026-11-26T05:00:07Z/qemu-server.conf.blob"',
        "2026-11-26T21:37:28-08:00: reader finished successfully",
    ]
    ct = head + ["2026-11-26T21:37:28-08:00: register chunks in 'root.pxar.didx' as downloadable."]
    check("a disk image registered is a restore", True, is_image_restore(disk))
    check("a container archive registered is a restore", True, is_image_restore(ct))
    check("Show Configuration is not a restore", False, is_image_restore(conf))
    logs = {"UPID:1": disk, "UPID:2": conf, "UPID:3": disk, "UPID:4": disk}
    asked = []

    def read(upid):
        asked.append(upid)
        return logs[upid]

    check(
        "the newest image restore wins, and a newer config read does not",
        {"erebor": 1795758066},
        restore_times(
            [reader(1, 1795758066), reader(2, 1795760000), reader(3, 1791000000), reader(4, 1795770000, "error")],
            read,
            ["erebor"],
        ),
    )
    check("logs are read newest first and stop at the answer", ["UPID:2", "UPID:1"], asked)
    check("no restore in the task log reads 0", {"erebor": 0}, restore_times([reader(2, 1795760000)], read, ["erebor"]))
    check(
        "a reader on another store does not count",
        {"erebor": 0},
        restore_times([reader(1, 1795758066, store="other")], read, ["erebor"]),
    )
    empty = snapshot_summary([])
    text = render("golem", [], {"erebor": empty, "a": empty}, {"erebor": 1795758066})
    check(
        "the restore time is written, and 0 for a store with none",
        [
            'homelab_pbs_restore_last_timestamp_seconds{host="golem",store="a"} 0',
            'homelab_pbs_restore_last_timestamp_seconds{host="golem",store="erebor"} 1795758066',
        ],
        [line for line in text.splitlines() if line.startswith("homelab_pbs_restore_last")],
    )
    return failed


def main():
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    print_only = "--print" in sys.argv[1:]
    if [a for a in sys.argv[1:] if a != "--print"]:
        sys.exit(__doc__.split("Usage:")[1].strip())

    host = socket.gethostname().split(".")[0]
    try:
        jobs, stores, restores = collect()
    except ReadError as e:
        sys.exit(f"pbs-task-state: nothing written: {e}")
    text = render(host, jobs, stores, restores)
    if print_only:
        sys.stdout.write(text)
        return

    if not os.path.isdir(TEXTFILE_DIR):
        sys.exit(f"pbs-task-state: no {TEXTFILE_DIR}")
    tmp = f"{PROM}.{os.getpid()}"
    with open(tmp, "w") as f:
        f.write(text)
    os.chmod(tmp, 0o644)
    os.replace(tmp, PROM)

    summary = " ".join(f"{k}:{j}={'never' if ok is None else ('ok' if ok else 'FAILED')}" for _, k, j, ok, _ in jobs)
    snaps = " ".join(
        f"{st}=ok:{c['ok']}/failed:{c['failed']}/none:{c['none']}/unencrypted:{u}"
        for st, (c, u, _) in sorted(stores.items())
    )
    restored = " ".join(f"{st}=restored:{t}" for st, t in sorted(restores.items()))
    print(f"pbs-task-state host={host} {summary} {snaps} {restored}")


if __name__ == "__main__":
    main()
