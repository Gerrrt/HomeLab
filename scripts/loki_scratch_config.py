#!/usr/bin/env python3
"""Print a throwaway copy of a stack's Loki config, every path inside <work>.

Shared by check_loki_rules.sh (do the rules parse?) and test_loki_rules.py (do
they match what they should?), so both boot Loki on the settings production
uses and differ from it only where a scratch run must.

--for-tests adds what the behaviour tests need on top of that. Every one of
them exists because the fixtures are pushed with timestamps hours or days in
the past, and must stay queryable from the ingester for the length of a run:

  querier.query_ingesters_within: 0
    With the default of 3h the querier does not ask the ingester about anything
    older than three hours, so every older fixture comes back empty. A firing
    case then fails, and worse, a quiet case passes over data it never saw.
    0 means always ask the ingester.

  ingester.max_chunk_age: 168h, ingester.chunk_retain_period: 1h
    A chunk is flushed once its first entry is older than max_chunk_age (2h by
    default), and every fixture chunk is, so the 30s flush loop takes them
    straight to the store. chunk_retain_period (0s by default) then drops them
    from memory before the store's index can serve them, and for the rest of
    the run the lines are nowhere. That is the likeliest reading of the first
    CI run (#893): the streams checked first came through and a stream of
    8-10h-old lines checked after them never did. Each setting closes the gap
    on its own. max_chunk_age also sets the out-of-order window (half of it),
    and wider is harmless here.

Usage: loki_scratch_config.py <loki-config.yaml> <work-dir> [--for-tests]
       loki_scratch_config.py --self-test
"""

import pathlib
import sys

# PyYAML from the one pinned bootstrap, scripts/_deps.py (#848).
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

yaml = require_yaml()


def scratch(cfg: dict, work: str, for_tests: bool = False) -> dict:
    cfg["common"]["path_prefix"] = f"{work}/data"
    # Advertise loopback in the ring. Left unset, Loki looks for an address on
    # eth0/en0 and exits when there is none, which is every run under
    # --network none (#1178). One process with an in-memory ring reaches itself.
    cfg["common"]["instance_addr"] = "127.0.0.1"
    cfg["common"]["storage"]["filesystem"] = {
        "chunks_directory": f"{work}/data/chunks",
        "rules_directory": f"{work}/data/rules",
    }
    cfg["storage_config"]["tsdb_shipper"] = {
        "active_index_directory": f"{work}/data/index",
        "cache_location": f"{work}/data/cache",
    }
    cfg["storage_config"]["filesystem"] = {"directory": f"{work}/data/chunks"}
    cfg["compactor"]["working_directory"] = f"{work}/data/compactor"
    # A stack whose Loki runs no ruler may still have dashboard LogQL to parse,
    # and the ruler is what parses it, so the scratch copy gets one even where
    # production has none.
    ruler = cfg.setdefault("ruler", {})
    ruler.setdefault("storage", {"type": "local"}).setdefault("local", {})["directory"] = f"{work}/rules"
    ruler["rule_path"] = f"{work}/data/rules-temp"
    # stacks/lab's ruler writes its recorded series to lab-prometheus
    # (ADR-0245), which a scratch run has no copy of. The rules are still
    # evaluated; only the delivery goes, and the WAL that feeds it moves.
    ruler.pop("remote_write", None)
    if "wal" in ruler:
        ruler["wal"]["dir"] = f"{work}/data/ruler-wal"
    if for_tests:
        cfg.setdefault("querier", {})["query_ingesters_within"] = "0"
        ingester = cfg.setdefault("ingester", {})
        ingester["max_chunk_age"] = "168h"
        ingester["chunk_retain_period"] = "1h"
    return cfg


def self_test() -> int:
    """scratch() on fixture configs, so a wrong key shows here rather than as a Loki boot failure."""
    failed = 0

    def check(name: str, ok: bool) -> None:
        nonlocal failed
        print(f"\033[0;32m  PASS\033[0m {name}" if ok else f"\033[0;31m  FAIL\033[0m {name}")
        failed |= not ok

    def base() -> dict:
        return {
            "common": {"path_prefix": "/loki", "storage": {"filesystem": {"chunks_directory": "/loki/chunks"}}},
            "storage_config": {"tsdb_shipper": {}, "filesystem": {}},
            "compactor": {"working_directory": "/loki/compactor"},
            "ruler": {"storage": {"type": "local", "local": {"directory": "/etc/loki/rules"}}},
        }

    def paths(node: object) -> list[str]:
        if isinstance(node, dict):
            return [p for v in node.values() for p in paths(v)]
        if isinstance(node, list):
            return [p for v in node for p in paths(v)]
        return [node] if isinstance(node, str) and node.startswith("/") else []

    out = scratch(base(), "/w")
    found = paths(out)
    check("every path is under <work>", bool(found) and all(p.startswith("/w/") for p in found))
    check("the ring advertises loopback", out["common"]["instance_addr"] == "127.0.0.1")
    check("the ruler reads <work>/rules", out["ruler"]["storage"]["local"]["directory"] == "/w/rules")
    check("without --for-tests no querier or ingester is added", "querier" not in out and "ingester" not in out)
    tests = scratch(base(), "/w", for_tests=True)
    check(
        "--for-tests adds the three settings",
        tests["querier"]["query_ingesters_within"] == "0"
        and tests["ingester"]["max_chunk_age"] == "168h"
        and tests["ingester"]["chunk_retain_period"] == "1h",
    )
    recording = base()
    recording["ruler"]["wal"] = {"dir": "/loki/ruler-wal"}
    recording["ruler"]["remote_write"] = {"enabled": True, "clients": {"p": {"url": "http://prometheus:9090/w"}}}
    out = scratch(recording, "/w")
    check(
        "a recording ruler keeps its WAL under <work> and writes to nobody",
        out["ruler"]["wal"]["dir"] == "/w/data/ruler-wal" and "remote_write" not in out["ruler"],
    )
    no_ruler = base()
    del no_ruler["ruler"]
    out = scratch(no_ruler, "/w")
    check(
        "a config with no ruler gains one",
        out["ruler"]["storage"]["local"]["directory"] == "/w/rules"
        and out["ruler"]["rule_path"] == "/w/data/rules-temp",
    )
    return failed


def main(argv: list[str]) -> int:
    if "--self-test" in argv:
        return self_test()
    args = [a for a in argv if not a.startswith("--")]
    if len(args) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    with open(args[0], encoding="utf-8") as f:
        cfg = yaml.safe_load(f)
    yaml.safe_dump(scratch(cfg, args[1], "--for-tests" in argv), sys.stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
