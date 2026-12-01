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


def by_fs(result: list[dict]) -> dict[tuple[str, str], float]:
    return {
        (r["metric"].get("instance", "?"), r["metric"].get("mountpoint", "?")): float(r["value"][1]) for r in result
    }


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
        "## Filesystems, fullest first",
        "",
        "| Host | Mount | Used | Free | Filling per day | Full on |",
        "| --- | --- | --- | --- | --- | --- |",
    ]

    def fill(rate_day: float | None) -> str:
        if rate_day is None:
            return "no data"
        return gib(rate_day) if rate_day > 0 else "not filling"

    avail, size, shrink = by_fs(r["fs_avail"]), by_fs(r["fs_size"]), by_fs(r["fs_shrink_per_day"])
    rows = []
    for key, free in avail.items():
        total = size.get(key) or 0
        if total <= 0:
            continue
        rate_day = shrink.get(key)  # None: no trend yet, which is not "not filling"
        full = ""
        days_left = None
        if rate_day is not None and rate_day > 0:
            days_left = free / rate_day
            full = (today + dt.timedelta(days=int(days_left))).isoformat() if days_left < 3650 else "over 10 years"
        order = days_left if days_left is not None else float("inf")
        rows.append((order, key, total, free, rate_day, full))
    for _, (host, mount), total, free, rate_day, full in sorted(rows, key=lambda x: (x[0], -(x[2] - x[3]) / x[2])):
        used = (total - free) / total * 100
        out.append(
            f"| {host.split(':')[0]} | `{mount}` | {used:.0f}% of {gib(total)} | {gib(free)} | "
            f"{fill(rate_day)} | {full or ('no data' if rate_day is None else '—')} |"
        )
    out += [
        "",
        "Filling rate: the change in free space over the last 7 days. A date is today plus free space over that rate.",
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
