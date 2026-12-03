#!/usr/bin/env python3
"""The estate's energy, cost and capacity, read from Prometheus as one report.

Every number here is already collected. Nothing put them together, so the
questions a person actually asks went unanswered without an evening in
Grafana:

  - how much electricity the rack used in the last four weeks, and what that
    cost;
  - how much of it is Saruman, the one box that can say;
  - how warm the air going into the rack is;
  - which filesystem fills first, and on what date.

So this asks Prometheus and prints a markdown report. It changes nothing.

THE NUMBERS AND WHERE THEY COME FROM
  rack       upsOutputPercentLoad on `mjolnir`, averaged over WINDOW, times
             capacity/energy.yaml's ups_rated_watts. Everything in the rack
             is behind the UPS. An estimate: the card's load is a share of
             its rating, not a meter.
  Saruman    cpqHePowerMeterCurrReading on `shiva`, its iLO's own power meter,
             averaged over WINDOW.
  inlet      cpqHeTemperatureCelsius at the iLO's sensor whose locale is
             ambient (11): the air the DL360 draws in, which is the room's.
  disks      every real filesystem node_exporter reports. The growth rate is
             the change in free space over the last 7 days, and the "full on"
             date is today plus free space over that rate. A filesystem that
             is not filling shows no date.

WINDOW is 28 days: Prometheus keeps 30, and a window at the edge of retention
reads data it may no longer hold.

Usage:
  scripts/capacity_report.py [--prometheus URL] [--rate USD_PER_KWH]
  scripts/capacity_report.py --self-test
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import pathlib
import sys
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

REPO = pathlib.Path(__file__).resolve().parent.parent
INPUTS = REPO / "capacity" / "energy.yaml"
WINDOW_DAYS = 28
REAL_FS = 'fstype!~"tmpfs|overlay|squashfs|nsfs|ramfs|devtmpfs|fuse.*"'

QUERIES = {
    "rack_load_pct": f'avg(avg_over_time(upsOutputPercentLoad{{device="mjolnir"}}[{WINDOW_DAYS}d]))',
    "rack_load_now": 'avg(upsOutputPercentLoad{device="mjolnir"})',
    "saruman_watts": f'avg(avg_over_time(cpqHePowerMeterCurrReading{{device="shiva"}}[{WINDOW_DAYS}d]))',
    "saruman_now": 'avg(cpqHePowerMeterCurrReading{device="shiva"})',
    # Hours of the window that have a sample, so a total from a partial
    # window says how much of it was observed.
    "rack_hours": f'count_over_time(avg(upsOutputPercentLoad{{device="mjolnir"}})[{WINDOW_DAYS}d:1h])',
    "saruman_hours": f'count_over_time(avg(cpqHePowerMeterCurrReading{{device="shiva"}})[{WINDOW_DAYS}d:1h])',
    "inlet_now": (
        'max(cpqHeTemperatureCelsius{device="shiva"}'
        ' and on(cpqHeTemperatureChassis, cpqHeTemperatureIndex) cpqHeTemperatureLocale{device="shiva"} == 11)'
    ),
    "inlet_max": (
        f'max(max_over_time(cpqHeTemperatureCelsius{{device="shiva"}}[{WINDOW_DAYS}d])'
        ' and on(cpqHeTemperatureChassis, cpqHeTemperatureIndex) cpqHeTemperatureLocale{device="shiva"} == 11)'
    ),
    "fs_avail": f"node_filesystem_avail_bytes{{{REAL_FS}}}",
    "fs_size": f"node_filesystem_size_bytes{{{REAL_FS}}}",
    "fs_shrink_per_day": f"-deriv(node_filesystem_avail_bytes{{{REAL_FS}}}[7d]) * 86400",
}


def query(prom: str, expr: str) -> list[dict]:
    url = f"{prom.rstrip('/')}/api/v1/query?" + urllib.parse.urlencode({"query": expr})
    try:
        with urllib.request.urlopen(url, timeout=30) as response:
            payload = json.load(response)
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        raise SystemExit(f"error: cannot reach Prometheus at {prom}: {exc}\nThis reads the running system.") from exc
    if payload.get("status") != "success":
        raise SystemExit(f"error: query failed: {expr}")
    return payload["data"]["result"]


def scalar(result: list[dict]) -> float | None:
    return float(result[0]["value"][1]) if result else None


def disks(r: dict[str, list[dict]]) -> list[tuple[str, str, float, float, float | None]]:
    """One (host, label, size, free, filling per day) per disk, not per mountpoint.

    node_exporter reports a mountpoint, and on this estate most mountpoints are
    not a disk of their own. Read raw, the first run on 2026-12-03 listed 60
    rows for about 15 disks:

      - a container's bind mounts (/etc/hosts, /etc/hostname, /var/log under
        Alloy) are the host's own disk again. Rows that share a device are
        one disk, shown once at its shortest mountpoint;
      - every ZFS dataset reports its pool's free space, so TrueNAS's thirty
        datasets were one number thirty times. Datasets that share the pool's
        free space are one row, named for the pool: size is their used plus
        that free. The used is what all its mounted datasets hold, quota-
        limited ones included, so it leaves
        out space only snapshots keep, and the row says "live data";
      - a dataset with a quota (`erebor/pbs`, 4 TiB, build-the-backup-guest.md)
        reports its own, smaller free space and can fill while the pool does
        not. A dataset whose free space is not the pool's keeps its own row,
        with its own trend and date;
      - a mounted snapshot (/.zfs/snapshot/) is read-only and never fills,
        but its free space moves with the pool, so its trend read as a fill
        date. It is dropped.
    """

    def labelled(result: list[dict]) -> dict[tuple[str, str], tuple[float, dict]]:
        out = {}
        for item in result:
            m = item["metric"]
            out[(m.get("instance", "?"), m.get("mountpoint", "?"))] = (float(item["value"][1]), m)
        return out

    avail, size = labelled(r["fs_avail"]), labelled(r["fs_size"])
    shrink = {k: v for k, (v, _) in labelled(r["fs_shrink_per_day"]).items()}
    groups: dict[tuple[str, str], list[tuple[str, float, float, float | None]]] = {}
    for (inst, mount), (free, m) in avail.items():
        total = size.get((inst, mount), (0.0, {}))[0]
        if total <= 0 or "/.zfs/snapshot/" in mount:
            continue
        device = m.get("device") or f"mount:{mount}"
        key = (inst, "zfs:" + device.split("/")[0]) if m.get("fstype") == "zfs" else (inst, device)
        groups.setdefault(key, []).append((mount, total, free, shrink.get((inst, mount))))
    out = []
    for (inst, key), members in groups.items():
        host = inst.split(":")[0]
        if key.startswith("zfs:"):
            # The pool's free space is the largest any dataset reports. A
            # dataset reporting less (within 1%, for reads a moment apart) is
            # held back by a quota, and is its own row.
            pool_free = max(f for _, _, f, _ in members)
            shared = [x for x in members if x[2] >= pool_free * 0.99]
            for mount, total, free, rate in sorted(x for x in members if x[2] < pool_free * 0.99):
                out.append((host, f"`{mount}` (ZFS quota)", total, free, rate))
            # The largest sharing dataset's trend is the pool's, and the least
            # likely to be new.
            biggest = max(shared, key=lambda x: x[1])
            # Every dataset's used comes out of the pool, a quota-limited one's
            # too: erebor/pbs held most of erebor's data on 2026-12-03, and
            # the pool row read 0% without it.
            used = sum(t - f for _, t, f, _ in members)
            out.append((host, f"{key[4:]} (ZFS pool, live data)", used + pool_free, pool_free, biggest[3]))
        else:
            mount, total, free, rate = min(members, key=lambda x: (len(x[0]), x[0]))
            out.append((host, f"`{mount}`", total, free, rate))
    return out


def kwh(watts: float | None, days: int = WINDOW_DAYS) -> float | None:
    return None if watts is None else watts * 24 * days / 1000


def gib(n: float) -> str:
    return f"{n / 2**30:,.1f} GiB"


def render(r: dict[str, list[dict]], rated: float, rate: float | None, today: dt.date) -> str:
    load = scalar(r["rack_load_pct"])
    rack_w = None if load is None else load / 100 * rated
    rack_now = scalar(r["rack_load_now"])
    sar_w = scalar(r["saruman_watts"])

    def watts(v: float | None) -> str:
        return "no data" if v is None else f"{v:,.0f} W"

    def energy(v: float | None, hours: float | None) -> str:
        if v is None:
            return "no data"
        text = f"{v:,.1f} kWh" + (f" (${v * rate:,.2f})" if rate is not None else "")
        # The total is the average draw times the whole window. When the
        # window is not fully observed, say so rather than pass it off as
        # a measured total.
        observed = (hours or 0) / 24
        if observed < WINDOW_DAYS - 1:
            text += f", extrapolated from {observed:.1f} days observed"
        return text

    out = [
        f"# Energy and capacity, {today.isoformat()}",
        "",
        f"## Energy, last {WINDOW_DAYS} days",
        "",
        "| Source | Average draw | Now | Energy at that draw |",
        "| --- | --- | --- | --- |",
        (
            f"| Rack (UPS load x {rated:,.0f} W, an estimate) | {watts(rack_w)} | "
            f"{watts(None if rack_now is None else rack_now / 100 * rated)} | {energy(kwh(rack_w), scalar(r['rack_hours']))} |"
        ),
        f"| Saruman (iLO power meter) | {watts(sar_w)} | {watts(scalar(r['saruman_now']))} | {energy(kwh(sar_w), scalar(r['saruman_hours']))} |",
        "",
    ]
    if rate is None:
        out += ["No cost line: set `usd_per_kwh` in capacity/energy.yaml, or pass --rate.", ""]
    else:
        year = kwh(rack_w, 365)
        out += [
            f"At ${rate:.4f}/kWh. A year at this rate: "
            + ("no data, with no UPS history." if year is None else f"about ${year * rate:,.0f}."),
            "",
        ]
    inlet, inlet_max = scalar(r["inlet_now"]), scalar(r["inlet_max"])
    out += [
        "## Rack inlet",
        "",
        "no data"
        if inlet is None
        else f"{inlet:.0f} °C now, {inlet_max:.0f} °C at its highest in {WINDOW_DAYS} days (Saruman's ambient sensor).",
        "",
        "## Disks, soonest full first",
        "",
        "| Host | Mount | Used | Free | Filling per day | Full on |",
        "| --- | --- | --- | --- | --- | --- |",
    ]

    def fill(rate_day: float | None) -> str:
        if rate_day is None:
            return "no data"
        return gib(rate_day) if rate_day > 0 else "not filling"

    rows = []
    for host, label, total, free, rate_day in disks(r):
        # rate_day None: no trend yet, which is not "not filling"
        full = ""
        days_left = None
        if rate_day is not None and rate_day > 0:
            days_left = free / rate_day
            full = (today + dt.timedelta(days=int(days_left))).isoformat() if days_left < 3650 else "over 10 years"
        order = days_left if days_left is not None else float("inf")
        rows.append((order, (host, label), total, free, rate_day, full))
    for _, (host, label), total, free, rate_day, full in sorted(rows, key=lambda x: (x[0], -(x[2] - x[3]) / x[2])):
        used = (total - free) / total * 100
        out.append(
            f"| {host} | {label} | {used:.0f}% of {gib(total)} | {gib(free)} | "
            f"{fill(rate_day)} | {full or ('no data' if rate_day is None else '—')} |"
        )
    out += [
        "",
        (
            "Filling rate: the change in free space over the last 7 days. A date is today plus free space over"
            " that rate. Bind mounts of one device are one row. A ZFS pool is one row: its mounted datasets'"
            " used plus its free, so space held only by snapshots is not counted. A dataset with a quota is"
            " its own row. Mounted snapshots are left out."
        ),
        "",
    ]
    return "\n".join(out)


def load_inputs() -> dict:
    from _deps import require_yaml

    return require_yaml().safe_load(INPUTS.read_text()) or {}


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--prometheus", default="http://localhost:9090")
    ap.add_argument("--rate", type=float, help="electricity rate in USD per kWh, overriding capacity/energy.yaml")
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args(argv)
    if args.self_test:
        return self_test()
    inputs = load_inputs()
    rated = float(inputs.get("ups_rated_watts") or 0)
    if rated <= 0:
        raise SystemExit("error: capacity/energy.yaml needs ups_rated_watts")
    rate = args.rate if args.rate is not None else inputs.get("usd_per_kwh")
    results = {name: query(args.prometheus, expr) for name, expr in QUERIES.items()}
    print(render(results, rated, rate, dt.datetime.now(dt.UTC).date()))
    return 0


def self_test() -> int:
    def v(x: float, **labels: str) -> dict:
        return {"metric": labels, "value": [0, str(x)]}

    g = 2**30
    r = {
        "rack_load_pct": [v(25)],
        "rack_load_now": [v(30)],
        "saruman_watts": [v(150)],
        "saruman_now": [v(160)],
        "rack_hours": [v(672)],
        "saruman_hours": [v(672)],
        "inlet_now": [v(24)],
        "inlet_max": [v(29)],
        "fs_avail": [
            v(10 * g, instance="trinity:9100", mountpoint="/"),
            v(500 * g, instance="trinity:9100", mountpoint="/srv"),
            v(4 * g, instance="oracle:9100", mountpoint="/"),
            v(5 * g, instance="oracle:9100", mountpoint="/new"),
        ],
        "fs_size": [
            v(100 * g, instance="trinity:9100", mountpoint="/"),
            v(1000 * g, instance="trinity:9100", mountpoint="/srv"),
            v(50 * g, instance="oracle:9100", mountpoint="/"),
            v(10 * g, instance="oracle:9100", mountpoint="/new"),
        ],
        "fs_shrink_per_day": [
            v(1 * g, instance="trinity:9100", mountpoint="/"),
            v(-2 * g, instance="trinity:9100", mountpoint="/srv"),
            v(0.5 * g, instance="oracle:9100", mountpoint="/"),
        ],
    }

    # The shapes of 2026-12-03's first real run: a container's bind mounts of
    # the host's own disk, a ZFS pool's datasets, and a mounted snapshot.
    def fs(inst: str, mount: str, device: str, fstype: str, size_g: float, free_g: float, rate_g: float) -> dict:
        labels = {"instance": inst, "mountpoint": mount, "device": device, "fstype": fstype}
        return {"avail": v(free_g * g, **labels), "size": v(size_g * g, **labels), "rate": v(rate_g * g, **labels)}

    real = [
        fs("oracle", "/", "/dev/sda2", "ext4", 245, 175, 0.1),
        fs("oracle", "/etc/hosts", "/dev/sda2", "ext4", 245, 175, 0.1),
        fs("oracle", "/var/log", "/dev/sda2", "ext4", 245, 175, 0.1),
        fs("smaug", "/mnt/erebor/media", "erebor/media", "zfs", 15000, 14000, -1),
        fs("smaug", "/mnt/erebor/pbs", "erebor/pbs", "zfs", 4096, 3000, 10),
        fs("smaug", "/mnt/erebor", "erebor", "zfs", 14000, 14000, -1),
        fs("smaug", "/mnt/erebor/media/.zfs/snapshot/auto-1", "erebor/media@auto-1", "zfs", 15000, 14000, 22),
        fs("smaug", "/", "boot-pool/ROOT/25", "zfs", 212, 211, 0),
        fs("smaug", "/usr", "boot-pool/ROOT/25/usr", "zfs", 215, 211, 0),
    ]
    rr = {
        **r,
        "fs_avail": [x["avail"] for x in real],
        "fs_size": [x["size"] for x in real],
        "fs_shrink_per_day": [x["rate"] for x in real],
    }
    real_rows = [ln for ln in render(rr, 1200, None, dt.date(2026, 12, 3)).splitlines() if ln.startswith("| ")][
        1 + 2 + 1 :
    ]
    real_rows = [ln for ln in real_rows if ln.startswith(("| oracle", "| smaug"))]
    today = dt.date(2026, 12, 1)
    report = render(r, 1200, None, today)
    priced = render(r, 1200, 0.20, today)
    empty = render({k: [] for k in r}, 1200, None, today)
    empty_priced = render({k: [] for k in r}, 1200, 0.20, today)
    partial = render({**r, "rack_hours": [v(240)]}, 1200, None, today)
    new_fs = next(ln for ln in report.splitlines() if "`/new`" in ln)
    lines = report.splitlines()
    fs_rows = [ln for ln in lines if ln.startswith(("| trinity", "| oracle"))]
    cases = [
        ("rack: 25% of 1200 W is 300 W", "| 300 W |" in report, True),
        ("rack: 300 W for 28 days is 201.6 kWh", "201.6 kWh" in report, True),
        ("Saruman: 150 W for 28 days is 100.8 kWh", "100.8 kWh" in report, True),
        ("no rate, no cost, and it says why", ("$" in report, "usd_per_kwh" in report), (False, True)),
        ("a rate prices the energy", "201.6 kWh ($40.32)" in priced, True),
        ("a rate gives a yearly figure", "about $526" in priced, True),
        ("inlet now and highest", "24 °C now, 29 °C at its highest" in report, True),
        ("the soonest-full filesystem is first", fs_rows[0].startswith("| oracle | `/`"), True),
        ("full on: 4 GiB at 0.5 GiB a day is eight days", "2026-12-09" in fs_rows[0], True),
        ("full on: 10 GiB at 1 GiB a day", "2026-12-11" in fs_rows[1], True),
        ("a filesystem gaining space is not filling", "not filling" in fs_rows[2] and "—" in fs_rows[2], True),
        ("the port is dropped from the host", "trinity:9100" in report, False),
        ("a full window is not called extrapolated", "extrapolated" in report, False),
        ("a partial window says how much was observed", "extrapolated from 10.0 days observed" in partial, True),
        (
            "no UPS history: no yearly cost, not $0",
            ("about $" in empty_priced, "no UPS history" in empty_priced),
            (False, True),
        ),
        (
            "no fill trend yet is no data, not 'not filling'",
            ("not filling" in new_fs, new_fs.count("no data")),
            (False, 2),
        ),
        ("no data says so rather than failing", empty.count("no data") >= 4, True),
        (
            "bind mounts of one device are one row, at its shortest mountpoint",
            [ln.split(" | ")[1] for ln in real_rows if ln.startswith("| oracle")],
            ["`/`"],
        ),
        ("a ZFS pool's datasets are one row", sum("erebor (ZFS pool, live data)" in ln for ln in real_rows), 1),
        (
            "the pool row is all its datasets' used, a quota one's too, plus its free",
            any("erebor (ZFS pool, live data) | 13% of 16,096.0 GiB | 14,000.0 GiB" in ln for ln in real_rows),
            True,
        ),
        (
            "a mounted snapshot is left out, so its trend is no fill date",
            any(".zfs/snapshot" in ln or "22.0 GiB" in ln for ln in real_rows),
            False,
        ),
        (
            "each pool is its own row",
            sorted(ln.split(" | ")[1] for ln in real_rows if ln.startswith("| smaug")),
            ["`/mnt/erebor/pbs` (ZFS quota)", "boot-pool (ZFS pool, live data)", "erebor (ZFS pool, live data)"],
        ),
        (
            "a dataset under a quota keeps its own free space and date while the pool is not filling",
            next(ln for ln in real_rows if "(ZFS quota)" in ln).split(" | ")[3:6],
            ["3,000.0 GiB", "10.0 GiB", "2027-09-29 |"],
        ),
        (
            "the quota row comes first: it fills first",
            real_rows[0].startswith("| smaug | `/mnt/erebor/pbs` (ZFS quota)"),
            True,
        ),
        ("every query reads at most the 28-day window", all("[30d]" not in q for q in QUERIES.values()), True),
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
    sys.exit(main(sys.argv[1:]))
