#!/usr/bin/env python3
"""Find Loki rules that are blind to a host whose logs would have matched.

The failure this exists for is #261: five authentication rules that parsed,
loaded and matched nothing on two of four monitored hosts. `promtool`'s Loki
equivalent cannot see it — scripts/check_loki_rules.sh boots the pinned image
against a throwaway config with no data and asks the ruler whether the rules
parse, which is the right question for CI and a different question from this
one. So this runs against the LIVE Loki, on the monitoring host, and `make
validate` does not run it (#327).

The expectation is derived, not tabulated
-----------------------------------------
#327 called the expected set "the hard part", and it is: not every rule should
see every host — `useradd` will never match on `morpheus`, which is FreeBSD,
and the DHCP rules only ever see `morpheus` — so the obvious design is a
per-rule table of which hosts should report. A table like that drifts, and a
drifting table is exactly the class of defect this check exists to catch.

There is no table here. Three questions per rule, in this order:

  REACH       do the rule's own stream selectors, unioned across its `or`
              branches, reach every host that ships host logs at all? This is
              #261's own first measurement, and it is the load-bearing one: it
              holds whether or not anything has matched recently.

  SUBJECT     for a host the rule cannot reach, do lines matching what the rule
              is LOOKING FOR exist on that host anyway? This grades the gap —
              a rule blind to a host that is producing exactly the lines it
              hunts is a live hole; one blind to a host with nothing to see is
              latent.

  SOURCE      for a host the rule does reach, is it through a stream that could
              hold those lines? REACH alone is satisfied by any stream at all,
              which is how #2355 passed; the section below is about this one.

"What the rule is looking for" is its POSITIVE line filters (`|~`, `|=`) with
its negative ones (`!=`, `!~`) dropped, and the distinction matters. The
negatives are the rule's policy — SshLoginFromUnexpectedSubnet excludes
`10.0.50.` and `10.0.99.` because a login from those is not interesting — while
the positives are its subject. Coverage asks whether the rule can SEE a host's
relevant lines, not whether it would fire on them today. Keeping the negatives
would have made this check pass over #261: with them, that rule matches nothing
anywhere, and "matches nothing" is indistinguishable from "matches nothing
here".

Verified against the rules as they stood BEFORE #261 was fixed, and after:

  before   selectors reach oracle, prometheus       -> FAIL, blind to Saruman
           subject lines on Saruman/journal 2,          and morpheus, which are
           morpheus/syslog 46                           producing 48 lines it
                                                        cannot see
  after    authlog OR journal OR syslog+app         -> PASS, all four hosts
           reach all four

The candidate selector, and why it is what it is
------------------------------------------------
    {log_type=~".+", log_type!="docker"}

Every source in alloy/logs.alloy and alloy/syslog.alloy stamps a `log_type` —
journal, authlog, varlog, syslog — and alloy/docker.alloy stamps `log_type="docker"` on container
logs. So this reads "every host log source Alloy defines, and no container
logs". It is derived from how the estate is labelled rather than from a list
kept here, which is the same argument as the paragraph above.

It is NOT `{host=~".+"}`, and the difference is not cosmetic. #327 names the
trap: Loki's ruler logs its own query text at info level, so a selector that
reaches container logs matches the string of its own line filter. Measured here
over 7 days, for SudoFailure's pattern alone:

    {host=~".+"}                            43,913 lines
    {log_type=~".+", log_type!="docker"}         2 lines

30,365 of the difference is `log_type="docker"`, `service_name="loki"` — every
one of them the ruler or the query path quoting a rule back at itself. A check
counting those would report perfect coverage for a rule that sees nothing real.

The remaining 11,721 are why the selector requires `log_type` to be PRESENT
rather than only excluding docker. They are container logs from before a
labelling change, carrying `service_name="loki"` and no `log_type` at all, so
`log_type!="docker"` matches them — `!=` matches a stream where the label is
absent. They appear only in windows long enough to reach back past that change:
at 1h and 24h every matching stream carries `log_type="docker"`. Requiring the
label excludes them structurally rather than by knowing about them.

The cost of requiring it, stated plainly: a genuine host log arriving with no
`log_type` is invisible here. That is an Alloy misconfiguration rather than a
rule defect, and it is a different check from this one.

Reaching a host is not reading the right log (#2355)
----------------------------------------------------
KernelOomKill, FilesystemRemountedReadOnly and DiskIoErrors selected
`{log_type=~"syslog|varlog"}`, and passed here as reaching Saruman. They did
reach it: it ships a `varlog` stream, of dpkg.log and pveam.log. Its kernel
lines are only in the journal, so none of the three could ever have fired for
it. SUBJECT was never asked, because it graded only hosts a rule missed.

So SUBJECT is now asked for every host. Where the lines exist and the rule's
own selectors catch none of them, one fact about the labels decides what that
means. `journal` and `syslog` each carry a host's WHOLE system log. `authlog`
and `varlog` are files a few programs write. So:

  the rule reads neither system log on that host     FAIL. It reached the host
                                                     by way of some other file,
                                                     and is blind to it.

  it reads one of them, narrowed by other labels     WARN. Narrowing is how a
                                                     rule says which writer it
                                                     believes: the kernel's
                                                     transport and not
                                                     `logger`'s. That is a
                                                     choice, but a wrong `unit`
                                                     looks the same, so it is
                                                     said and not failed.

"Reads" is what the selector names, by `log_type` and `host`, and not what
arrived: a `transport="kernel"` branch reads the journal on a day the kernel
says nothing.

The second covers both system logs at once, because on a host that ships both,
syslog is a copy of the journal: a line left out of one turns up in the other.
And where the rule catches the line in either, the copy is not counted at all.

With no such line in the window there is nothing to compare, and the three
rules' lines are ones a healthy host never writes. So the latent form is read
from the streams alone: a rule that reads a system log on some host, and on
this one reaches part files only while the host ships a system log, WARNs. The
first half is what keeps a rule about dpkg.log from being told to read the
journal.

What this still cannot see: a rule that catches SOME of a host's lines and not
others, such as a DiskIoErrors that read the kernel's transport and not
smartd's unit. The count it misses looks the same as syslog's second copy.

What is skipped, and named
--------------------------
Rules that do not aggregate `by (host)` — the firewall, DHCP and IDS groups, and
the `absent_over_time` watchdogs. They are scoped by `app` to a single device,
so "which hosts should report" is not a question they have. They are listed in
the output rather than passed over, because a check that silently examines a
few of the rules is worse than one that says so.

Rules whose every selector names one host by equality, `{host="morpheus", ...}`.
FirewallRootSessionHeldOpen and FirewallGateRefusedRequest aggregate by host so
that the alert carries it, and are still about one device. Until this learnt
the difference they were judged blind to every other host, and failed on any
host that happened to log the same words. A host-scoped rule names its hosts
with `=~`, or not at all.

Usage: scripts/check_loki_coverage.py [--window 24h] [--url http://...] [STACK]
"""

from __future__ import annotations

import argparse
import json
import pathlib
import re
import sys
import urllib.error
import urllib.parse
import urllib.request

# PyYAML from the one pinned bootstrap, scripts/_deps.py (#848).
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from _deps import require_yaml

yaml = require_yaml()

REPO = pathlib.Path(__file__).resolve().parent.parent

GREEN = "\033[0;32m"
RED = "\033[0;31m"
YELLOW = "\033[0;33m"
BLUE = "\033[0;34m"
RESET = "\033[0m"

# See the module docstring. Changing this is changing what the check believes a
# host log is, so it is one constant with the reasoning above it rather than a
# string built somewhere in the query.
CANDIDATE_SELECTOR = '{log_type=~".+", log_type!="docker"}'

# The log types that carry a host's whole system log, as against a file that a
# few programs write (`authlog`, `varlog`). A fact about how Alloy labels logs,
# like the selector above, and not about any rule or host. See the docstring.
SYSTEM_LOGS = frozenset({"journal", "syslog"})

# A rule is host-scoped if it aggregates by host. That is the marker every
# host-scoped rule in this repository uses, and a rule that meant to be
# host-scoped without it could not label an alert with the host it fired for.
# `host` may stand anywhere in the by-list, not only first: `by (login_user,
# host)` aggregates by host as much as `by (host, login_user)` does.
BY_HOST = re.compile(r"\bby\s*\(\s*(?:\w+\s*,\s*)*host\s*[,)]")

# A selector that names exactly one host. `=~` is not this, even with a single
# alternative, because a regex is how a rule says "these hosts", and it grows.
ONE_HOST = re.compile(r'\bhost\s*=\s*"[^"]*"')


def split_fragments(expr: str) -> list[tuple[str, str]]:
    """Every count_over_time(...) in an expr, as (stream selector, pipeline).

    Scanning is string-aware because LogQL line filters are full regexes and
    routinely contain the very characters being balanced: the DHCP rules carry
    `[0-9a-f:]{17}` inside backticks, so a naive brace or bracket count reads
    the selector as ending in the middle of a regex. Backtick strings have no
    escape sequences in LogQL; double-quoted ones do.
    """
    fragments: list[tuple[str, str]] = []
    for match in re.finditer(r"count_over_time\s*\(", expr):
        body, depth, i = [], 1, match.end()
        quote = ""
        while i < len(expr) and depth:
            ch = expr[i]
            if quote:
                if quote == '"' and ch == "\\":
                    body.append(expr[i : i + 2])
                    i += 2
                    continue
                if ch == quote:
                    quote = ""
            elif ch in '`"':
                quote = ch
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if not depth:
                    break
            body.append(ch)
            i += 1
        fragment = "".join(body)

        selector, pipeline = _split_selector(fragment)
        if selector:
            fragments.append((selector, pipeline))
    return fragments


def _split_selector(fragment: str) -> tuple[str, str]:
    """(stream selector, pipeline) for one count_over_time body.

    The pipeline is everything between the selector and the range — the `[5m]`
    is dropped here because the caller substitutes its own window, which is the
    whole point: a rule's 5-minute range answers "is this happening now", and
    coverage is a question about days.
    """
    start = fragment.find("{")
    if start < 0:
        return "", ""
    depth, quote, i = 0, "", start
    while i < len(fragment):
        ch = fragment[i]
        if quote:
            if quote == '"' and ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = ""
        elif ch in '`"':
            quote = ch
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if not depth:
                break
        i += 1
    selector = fragment[start : i + 1]

    rest = fragment[i + 1 :]
    # The range is the last bracketed group outside a string. Found by scanning
    # rather than by rpartition, for the same reason as above: `[0-9]{1,3}` in
    # a regex would otherwise be read as the range.
    quote, last_open, escaped = "", -1, False
    for j, ch in enumerate(rest):
        if escaped:
            escaped = False
        elif quote:
            if quote == '"' and ch == "\\":
                escaped = True
            elif ch == quote:
                quote = ""
        elif ch in '`"':
            quote = ch
        elif ch == "[":
            last_open = j
    pipeline = rest[:last_open] if last_open >= 0 else rest
    return selector, " ".join(pipeline.split())


# A pipeline's tokens, outside and inside strings. Backtick strings have no
# escapes in LogQL; double-quoted ones do.
_TOKEN = re.compile(
    r"""(?P<string>`[^`]*`|"(?:\\.|[^"\\])*")"""
    r"|(?P<op>\|=|\|~|\|>|!=|!~|!>|\|)"
    r"|(?P<word>[A-Za-z_][A-Za-z0-9_]*)"
    r"|(?P<space>\s+)"
    r"|(?P<other>.)",
    re.DOTALL,
)

# Stages after a `|` that take no comparison of their own, so a `!=` straight
# after one is a line filter starting, not this stage's operator.
_STAGE_KEYWORDS = frozenset(
    {
        "json",
        "logfmt",
        "regexp",
        "pattern",
        "unpack",
        "line_format",
        "label_format",
        "drop",
        "keep",
        "decolorize",
        "unwrap",
        "distinct",
    }
)


def pipeline_stages(pipeline: str) -> list[tuple[str, str]]:
    """A pipeline split into whole stages, as (kind, text).

    kind is "line+" or "line-" for a positive or negative line filter, and
    "parse" or "label" for a `|` stage: a parser or formatter, or a label
    filter. Every stage is whole, so that a caller dropping one never leaves a
    fragment of it behind.

    The hard case is that `!=` and `!~` are both a line filter's opening and a
    label filter's operator. `| login !~ "x"` is ONE stage, a label filter;
    `!~ "x"` alone is a line filter. Splitting on the operator alone, as this
    did until #1894's SshLoginOutsideExpectedSet, cut `| login_from != ""` into
    a bare `| login_from` that Loki rejects with a 400. The rule here: inside a
    `|` stage that is not a parser or formatter, a `!=`/`!~` straight after a
    label name is that stage's operator. Anywhere else it starts a line filter.
    """
    stages: list[list] = []  # [kind, [texts], keyword, last token kind]
    for m in _TOKEN.finditer(pipeline):
        kind, text = m.lastgroup, m.group()
        if kind == "space":
            if stages:
                stages[-1][1].append(text)
            continue
        if kind == "op":
            current = stages[-1] if stages else None
            if text in ("|=", "|~", "|>"):
                stages.append(["line+", [text], None, "op"])
                continue
            if text == "|":
                stages.append(["parse", [text], None, "op"])
                continue
            # != !~ !>
            if (
                current is not None
                and current[0] in ("parse", "label")
                and current[2] not in _STAGE_KEYWORDS
                and current[3] == "word"
            ):
                current[0] = "label"
                current[1].append(text)
                current[3] = "op"
                continue
            stages.append(["line-", [text], None, "op"])
            continue
        if not stages:
            # Text before the first stage cannot happen in a rule Loki loaded;
            # keep it attached to nothing rather than inventing a stage.
            continue
        current = stages[-1]
        if current[0] in ("parse", "label") and current[2] is None and kind == "word":
            current[2] = text
            if text not in _STAGE_KEYWORDS:
                current[0] = "label"
        current[1].append(text)
        current[3] = kind
    return [(kind, "".join(texts).strip()) for kind, texts, _kw, _last in stages]


def positive_filters(pipeline: str) -> str:
    """The rule's pipeline with its negative filters dropped, stage by stage.

    `!=` and `!~` are the rule's policy, `|~` and `|=` are its subject. See the
    docstring: keeping the negatives makes a rule that currently matches
    nothing anywhere indistinguishable from one that is blind to a host, which
    is precisely the #261 case this has to be able to fail on.

    The same holds for label filters: SshLoginOutsideExpectedSet's expected
    set is a run of `| login !~ ...` stages, and that is policy. A label filter
    with a negative comparison anywhere in it is dropped whole; parsers,
    formatters and positive label filters (`| vlan = "50"`) are kept whole, so
    a kept label filter still has the stage that made its label.
    """
    kept = []
    for kind, text in pipeline_stages(pipeline):
        if kind == "line-":
            continue
        if kind == "label" and re.search(r"!=|!~", _strip_strings(text)):
            continue
        kept.append(text)
    return " ".join(kept)


def _strip_strings(text: str) -> str:
    """text with its string literals emptied, so an operator inside one is not read."""
    return "".join(m.group() if m.lastgroup != "string" else '""' for m in _TOKEN.finditer(text))


def query(url: str, logql: str) -> list[dict]:
    endpoint = f"{url.rstrip('/')}/loki/api/v1/query?" + urllib.parse.urlencode({"query": logql})
    try:
        with urllib.request.urlopen(endpoint, timeout=180) as response:
            payload = json.load(response)
    except urllib.error.HTTPError as exc:
        # Loki answered. HTTPError is a URLError, so without this branch a 400
        # for a malformed query read as "cannot reach Loki" and sent the reader
        # looking at the network, which is what #1894's
        # SshLoginOutsideExpectedSet did to the nightly run.
        body = exc.read().decode("utf-8", "replace").strip()
        if 400 <= exc.code < 500:
            sys.exit(
                f"Loki at {url} refused a query this script built (HTTP {exc.code}). "
                f"Loki is reachable and the query is malformed: that is a bug in how "
                f"this script reduces a rule, not a network fault.\n"
                f"  query: {logql}\n  loki:  {body[:500]}"
            )
        sys.exit(f"Loki at {url} failed a query (HTTP {exc.code}): {body[:500]}\n  query: {logql}")
    except urllib.error.URLError as exc:
        sys.exit(f"cannot reach Loki at {url}: {exc.reason}")
    if payload.get("status") != "success":
        sys.exit(
            f"Loki at {url} answered without success for a query this script built: "
            f"{str(payload)[:300]}\n  query: {logql}"
        )
    return payload["data"]["result"]


# host -> log_type -> lines
Counts = dict[str, dict[str, int]]


def count_lines(url: str, sources: list[str], window: str) -> Counts:
    """Lines per host and log type over every source, a selector and its filters.

    Each source is asked about once. The `or` branches of a rule repeat one set
    of filters across several selectors, so without that the same query runs
    three times and the counts treble.

    Series without a `host` label are dropped rather than counted as a host:
    there are a handful, they are not a machine, and letting one through would
    make every rule fail against a host that does not exist.
    """
    found: Counts = {}
    for source in dict.fromkeys(sources):
        for series in query(url, f"sum by (host, log_type) (count_over_time({source} [{window}]))"):
            metric = series["metric"]
            host, log_type = metric.get("host"), metric.get("log_type", "?")
            if host:
                by_type = found.setdefault(host, {})
                by_type[log_type] = by_type.get(log_type, 0) + int(float(series["value"][1]))
    return found


def hosts_with_logs(url: str, window: str) -> Counts:
    """Every host shipping host logs in the window — the denominator."""
    return count_lines(url, [CANDIDATE_SELECTOR], window)


def selector_reach(url: str, fragments: list[tuple[str, str]], window: str) -> Counts:
    """What the rule's stream selectors reach, line filters removed.

    The filters are dropped on purpose. This is the question "can the rule see
    this host at all", which has an answer on a quiet week; "did the rule match
    something" does not.
    """
    return count_lines(url, [selector for selector, _pipeline in fragments], window)


def subject_lines(url: str, fragments: list[tuple[str, str]], window: str) -> Counts:
    """Lines the rule is looking for, under any host log source.

    The rule's stream selector is replaced and its positive filters kept, which
    is the whole trick: the filters are what the rule is looking FOR, the
    selector is only where it happens to be looking.
    """
    return count_lines(url, [f"{CANDIDATE_SELECTOR} {positive_filters(p)}" for _selector, p in fragments], window)


def caught_lines(url: str, fragments: list[tuple[str, str]], window: str) -> Counts:
    """Lines the rule is looking for that its own selectors catch."""
    return count_lines(url, [f"{selector} {positive_filters(p)}" for selector, p in fragments], window)


_MATCHER = re.compile(r"""(\w+)\s*(=~|!~|!=|=)\s*("(?:\\.|[^"\\])*"|`[^`]*`)""")


def selected_types(fragments: list[tuple[str, str]], estate: Counts) -> dict[str, set[str]]:
    """The log types each host ships that the rule's selectors name.

    Only the `host` and `log_type` matchers are read, so this is what the rule
    means to read whether or not its other labels matched anything in the
    window. A `transport="kernel"` branch reads the journal of a host whose
    kernel said nothing today. A selector with no `log_type` names none.
    """
    found: dict[str, set[str]] = {host: set() for host in estate}
    for selector, _pipeline in fragments:
        matchers = [
            (label, op, text[1:-1] if text[0] == "`" else json.loads(text))
            for label, op, text in _MATCHER.findall(selector)
            if label in ("host", "log_type")
        ]
        if not any(label == "log_type" for label, _op, _want in matchers):
            continue
        for host, types in estate.items():
            for log_type in types:
                have = {"host": host, "log_type": log_type}
                if all(
                    bool(re.fullmatch(want, have[label]) if "~" in op else want == have[label]) != op.startswith("!")
                    for label, op, want in matchers
                ):
                    found[host].add(log_type)
    return found


def _tally(counts: dict[str, int]) -> str:
    return ", ".join(f"{log_type} {n}" for log_type, n in sorted(counts.items()))


def judge(
    host: str, estate: Counts, reach: Counts, selected: dict[str, set[str]], subject: Counts, caught: Counts
) -> tuple[str, str]:
    """(verdict, what to say) for one rule on one host. See the docstring.

    The verdict is "ok", "live" (fails), "latent" or "narrowed" (both warn).
    """
    reached = set(reach.get(host, {}))
    lines = subject.get(host, {})
    there = f"{sum(lines.values())} line(s) it is looking for ({_tally(lines)})"

    if not reached:
        if lines:
            return "live", f"cannot see {host}, which has {there}"
        return "latent", f"cannot see {host} at all, though nothing there matches it today"
    if caught.get(host):
        return "ok", ""

    only = ", ".join(sorted(reached))
    reads_one = (reached | selected[host]) & SYSTEM_LOGS
    if lines:
        if reads_one:
            return "narrowed", f"{host} has {there}, all outside the labels the rule selects there"
        return "live", f"reaches {host} only through {only}, and catches none of its {there}"

    unread = set(estate[host]) & SYSTEM_LOGS
    reads_system_log = any(SYSTEM_LOGS & set(types) for types in reach.values())
    if unread and reads_system_log and not reads_one:
        return "latent", (
            f"reaches {host} only through {only}, and does not read its "
            f"{', '.join(sorted(unread))}, though nothing there matches it today"
        )
    return "ok", ""


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("stack", nargs="?", default="observability")
    ap.add_argument("--url", default="http://127.0.0.1:3100", help="live Loki")
    ap.add_argument(
        "--window",
        default="24h",
        help="how far back to look (default 24h, the Makefile's WINDOW). The "
        "window sets detection lag, so it is as short as the quietest host "
        "allows — the Makefile's WINDOW comment says why (#335).",
    )
    args = ap.parse_args()

    rules_dir = REPO / "stacks" / args.stack / "loki" / "rules"
    files = sorted(rules_dir.glob("*.rules.yaml"))
    if not files:
        print(f"{args.stack}: no Loki rules — nothing to check")
        return 0

    print(f"{BLUE}--{RESET} asking {args.url} about the last {args.window}")
    estate = hosts_with_logs(args.url, args.window)
    if not estate:
        sys.exit(
            f"no host produced any log in {args.window} — either Loki is empty "
            f"or {CANDIDATE_SELECTOR} no longer describes how logs are "
            f"labelled. Either way this check cannot say anything, and saying "
            f"nothing is not the same as passing."
        )
    shipping = ", ".join(f"{host} ({sum(types.values())})" for host, types in sorted(estate.items()))
    print(f"{BLUE}--{RESET} hosts shipping logs: {shipping}")

    checked = 0
    skipped: list[str] = []
    latent: list[str] = []
    narrowed: list[str] = []
    live: list[str] = []

    for path in files:
        document = yaml.safe_load(path.read_text(encoding="utf-8"))
        for group in document.get("groups") or []:
            for rule in group.get("rules") or []:
                name = rule.get("alert") or rule.get("record") or "<unnamed>"
                expr = rule.get("expr", "")

                if not BY_HOST.search(expr):
                    skipped.append(name)
                    continue
                fragments = split_fragments(expr)
                if not fragments or all(ONE_HOST.search(selector) for selector, _ in fragments):
                    skipped.append(name)
                    continue

                checked += 1
                reach = selector_reach(args.url, fragments, args.window)
                subject = subject_lines(args.url, fragments, args.window)
                # Nothing to catch unless the lines exist, so a quiet rule costs
                # no third query.
                caught = caught_lines(args.url, fragments, args.window) if subject else {}
                selected = selected_types(fragments, estate)
                clean = True
                for host in sorted(estate):
                    verdict, why = judge(host, estate, reach, selected, subject, caught)
                    if verdict == "ok":
                        continue
                    clean = False
                    {"live": live, "latent": latent, "narrowed": narrowed}[verdict].append(f"{name}/{host}")
                    label = f"{RED}  FAIL{RESET}" if verdict == "live" else f"{YELLOW}  WARN{RESET}"
                    print(f"{label} {name}: {why}")
                if clean:
                    print(f"{GREEN}  PASS{RESET} {name}: reaches all {len(estate)} hosts")

    if skipped:
        # Named, not counted away. A check that silently examined eight of
        # sixteen rules would be worse than one that says which eight.
        print(
            f"{YELLOW}  NOTE{RESET} not host-scoped or pinned to one host, so not checked ({len(skipped)}): {', '.join(skipped)}"
        )

    if live:
        sys.stdout.flush()
        print(
            f"\n{len(live)} rule/host pair(s) where the lines exist and the rule cannot see them: {', '.join(live)}",
            file=sys.stderr,
        )
        return 1

    # The counts are the point. "OK" over a rule set nothing matched would be
    # the same green line as "OK" over one every host exercised, and the
    # difference between them is the whole value of the run.
    print(
        f"\nLoki coverage OK — {checked} host-scoped rule(s) over "
        f"{args.window} against {len(estate)} host(s); no rule is blind to a "
        f"host that is producing lines it hunts. "
        f"{len(latent)} latent gap(s) and {len(narrowed)} narrowed source(s) "
        f"warned, {len(skipped)} rule(s) not "
        f"host-scoped."
    )
    return 0


def self_test() -> int:
    """The parsers on the shapes that broke them, and main() against a fake Loki.

    The #261 shape must FAIL: a rule whose selectors miss a host that is
    producing the lines it hunts. A rule that misses a quiet host must only
    warn, and one that reaches every host must pass, so the verdict is graded
    rather than all-or-nothing.
    """
    import contextlib
    import io
    import tempfile

    global REPO, query
    failed = 0

    def check(name: str, expected: object, got: object) -> None:
        nonlocal failed
        if got == expected:
            print(f"{GREEN}  PASS{RESET} {name}")
        else:
            print(f"{RED}  FAIL{RESET} {name}\n       got      {got!r}\n       expected {expected!r}")
            failed = 1

    dhcp = 'sum by (host) (count_over_time({app="dhcpd"} |~ `DHCPACK on [0-9.]+ to [0-9a-f:]{17}` [5m]))'
    check(
        "a regex holding braces and brackets does not end the selector early",
        [('{app="dhcpd"}', "|~ `DHCPACK on [0-9.]+ to [0-9a-f:]{17}`")],
        split_fragments(dhcp),
    )
    either = (
        'sum by (host) (count_over_time({log_type="authlog"} |~ "Failed password" [5m])'
        ' or count_over_time({log_type="journal"} |~ "Failed password" [5m]))'
    )
    check(
        "each `or` branch is its own fragment",
        [('{log_type="authlog"}', '|~ "Failed password"'), ('{log_type="journal"}', '|~ "Failed password"')],
        split_fragments(either),
    )
    paren = 'sum by (host) (count_over_time({app="x"} |~ `session closed) for user` [5m]))'
    check(
        "a ) inside a backtick filter does not close count_over_time",
        [('{app="x"}', "|~ `session closed) for user`")],
        split_fragments(paren),
    )
    check(
        "an escaped quote does not end a string, in the selector, the filter or the range scan",
        [('{app="a\\"}b"}', '|= "c\\") [d" |= "e"')],
        split_fragments('sum(count_over_time({app="a\\"}b"} |= "c\\") [d" |= "e" [5m]))'),
    )
    check(
        "a backslash in a backtick string escapes nothing",
        [("{app=`a\\`}", "|= `b\\`")],
        split_fragments("sum(count_over_time({app=`a\\`} |= `b\\` [5m]))"),
    )
    check(
        "a nested call's ) does not close count_over_time, and what follows it is left out",
        [('{app="x"}', "| unwrap duration(took) | took > 1")],
        split_fragments('sum(count_over_time({app="x"} | unwrap duration(took) | took > 1 [5m])) > (3)'),
    )
    check(
        "a fragment with no selector is no fragment, and one with no range keeps its whole pipeline",
        [[], [('{app="x"}', '|= "y"')], [('{app="x"}', "")]],
        [
            split_fragments("count_over_time(x [5m])"),
            split_fragments('count_over_time({app="x"} |= "y")'),
            split_fragments('count_over_time({app="x"}[5m])'),
        ],
    )
    check(
        "negative filters are dropped and positive ones kept",
        '|~ "Accepted" |= "ssh"',
        positive_filters('|~ "Accepted" != "10.0.50." |= "ssh" !~ "10\\\\.0\\\\.99\\\\."'),
    )
    check("a `!` inside a filter's own regex is not a filter", '|~ "a!=b"', positive_filters('|~ "a!=b"'))
    check(
        "host is a by-label wherever it stands in the list",
        [True, True, True, False, False],
        [
            bool(BY_HOST.search(e))
            for e in (
                "sum by (host) (x)",
                "sum by (host, login_user) (x)",
                "sum by (login_user, host) (x)",
                "sum by (hostname) (x)",
                "sum by (login_user, host_ip) (x)",
            )
        ],
    )

    # #1894's SshLoginOutsideExpectedSet, cut down to one line of its set. The
    # old reducer split `| login_from != ""` at the `!=` and kept `| login_from`,
    # which Loki refused with a 400 every night from 2026-11-30.
    expected_set = (
        "sum by (host, login_user, login_from) (count_over_time("
        '{host=~"oracle", source=~"authlog"} |= "Accepted "'
        " | regexp `Accepted \\S+ for (?P<login_user>\\S+) from (?P<login_from>[0-9A-Fa-f.:]+) port [0-9]+`"
        ' | login_from != ""'
        " | label_format login=`{{ .host }} {{ .login_user }} {{ .login_from }}`"
        " | login !~ `oracle atropos 10\\.0\\.50\\.(80|90|100)`"
        " [10m])) > 0"
    )
    ((_selector, pipeline),) = split_fragments(expected_set)
    check(
        "label filters after a parser are dropped whole, not cut at their operator",
        '|= "Accepted " | regexp `Accepted \\S+ for (?P<login_user>\\S+) from (?P<login_from>[0-9A-Fa-f.:]+) port [0-9]+`'
        " | label_format login=`{{ .host }} {{ .login_user }} {{ .login_from }}`",
        positive_filters(pipeline),
    )
    check(
        "a positive label filter is kept whole with the parser that made its label",
        '|= "DHCPACK" | regexp `10\\.0\\.(?P<vlan>[0-9]{1,3})\\.` | vlan = "50"',
        positive_filters('|= "DHCPACK" | regexp `10\\.0\\.(?P<vlan>[0-9]{1,3})\\.` | vlan = "50"'),
    )
    check(
        "a chained label filter with a negative in it goes whole",
        '|= "logged in" | regexp `(?P<user>\\S+)`',
        positive_filters('|= "logged in" | regexp `(?P<user>\\S+)` | user != "ha" or via != "api"'),
    )
    check(
        "a line filter after a parser is still a line filter",
        '|= "a" | json |= "b"',
        positive_filters('|= "a" | json != "x" |= "b"'),
    )
    # Every host-scoped rule in the repository, reduced: no `|` stage may be a
    # bare label name, which is the fragment Loki refuses.
    dangling = []
    for rules_file in sorted(REPO.glob("stacks/*/loki/rules/*.rules.yaml")):
        for group in (yaml.safe_load(rules_file.read_text(encoding="utf-8")) or {}).get("groups") or []:
            for each in group.get("rules") or []:
                for _sel, pipe in split_fragments(each.get("expr", "")):
                    for kind, text in pipeline_stages(positive_filters(pipe)):
                        if kind == "label" and re.fullmatch(r"\|\s*[A-Za-z_][A-Za-z0-9_]*", text):
                            dangling.append(f"{each.get('alert')}: {text}")
    check("no rule in the repository reduces to a dangling label name", [], dangling)

    # A Loki that answers 400 is a malformed query, not an unreachable Loki.
    import http.server
    import threading

    class Refuses(http.server.BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            body = b"parse error at line 1, col 99: syntax error: unexpected ["
            self.send_response(400)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_args: object) -> None:
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Refuses)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        query(f"http://127.0.0.1:{server.server_port}", "{a=1} | b [1h]")
        refused = ""
    except SystemExit as exc:
        refused = str(exc.code)
    finally:
        server.shutdown()
    check(
        "a 400 is reported as a bad query, with the query, not as an unreachable Loki",
        (True, True, False),
        ("not a network fault" in refused, "{a=1} | b [1h]" in refused, "cannot reach" in refused),
    )

    # A fake Loki that holds streams and evaluates what this script asks of it:
    # label matchers, then `|=` and `|~`. Canned per-host counts cannot show
    # #2355, where a selector reached a host through the wrong stream.
    Stream = tuple[dict[str, str], list[str]]

    def fake(streams: list[Stream]):
        def answer(_url: str, logql: str) -> list[dict]:
            by = re.match(r"sum by \(([^)]*)\)", logql)
            ((selector, pipeline),) = split_fragments(logql)
            matchers = re.findall(r'(\w+)\s*(=~|!~|!=|=)\s*"([^"]*)"', selector)
            filters = [(t[:2], t[2:].strip()[1:-1]) for _kind, t in pipeline_stages(pipeline)]
            totals: dict[tuple, int] = {}
            for labels, lines in streams:
                tests = {
                    "=": lambda have, want: have == want,
                    "!=": lambda have, want: have != want,
                    "=~": lambda have, want: bool(re.fullmatch(want, have)),
                    "!~": lambda have, want: not re.fullmatch(want, have),
                }
                if not all(tests[op](labels.get(key, ""), want) for key, op, want in matchers):
                    continue
                hits = sum(
                    all(want in line if op == "|=" else bool(re.search(want, line)) for op, want in filters)
                    for line in lines
                )
                if hits:
                    key = tuple((k.strip(), labels[k.strip()]) for k in by.group(1).split(",") if k.strip() in labels)
                    totals[key] = totals.get(key, 0) + hits
            return [{"metric": dict(key), "value": [0, str(n)]} for key, n in totals.items()]

        return answer

    rule = 'sum by (host) (count_over_time({log_type="authlog"} |~ "sudo: .*incorrect password" [5m])) > 0'
    watchdog = 'absent_over_time({app="filterlog"} [15m])'
    # Counts lines but does not aggregate by host: BY_HOST alone has to skip it.
    device = 'sum(count_over_time({app="filterlog"} |= "block" [5m])) > 100'
    # Aggregates by host so the alert carries it, and is still about one device.
    pinned = 'sum by (host, gate_from) (count_over_time({host="morpheus", app="gate"} |= "refused from " [5m])) > 0'
    rules = {
        "groups": [
            {
                "name": "auth",
                "rules": [
                    {"alert": "SudoFailure", "expr": rule},
                    {"alert": "FilterlogSilent", "expr": watchdog},
                    {"alert": "FirewallBlocks", "expr": device},
                    {"alert": "GateRefused", "expr": pinned},
                ],
            }
        ]
    }

    def run(streams: list[Stream]) -> tuple[int, str]:
        global query
        query = fake(streams)
        out = io.StringIO()
        saved = sys.argv
        sys.argv = ["check_loki_coverage.py", "est"]
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
                code = main()
        except SystemExit as exc:
            code = exc.code if isinstance(exc.code, int) else 2
        finally:
            sys.argv = saved
        return code, out.getvalue()

    saved_repo, saved_query = REPO, query
    try:
        with tempfile.TemporaryDirectory() as tmp:
            REPO = pathlib.Path(tmp)
            rules_dir = REPO / "stacks/est/loki/rules"
            rules_dir.mkdir(parents=True)
            (rules_dir / "auth.rules.yaml").write_text(yaml.safe_dump(rules), encoding="utf-8")
            auth = ({"host": "oracle", "log_type": "authlog"}, ["session opened"])
            guess = "sudo: pam_unix: incorrect password attempt"

            code, out = run([auth, ({"host": "saruman", "log_type": "journal"}, [guess, guess])])
            check("a rule blind to a host producing its lines fails (#261)", 1, code)
            check("and names the host and the log type", True, "cannot see saruman" in out and "journal 2" in out)
            code, out = run([auth, ({"host": "saruman", "log_type": "journal"}, ["quiet"])])
            check("a rule blind to a quiet host only warns", (0, True), (code, "WARN" in out))
            code, out = run([auth, ({"host": "saruman", "log_type": "authlog"}, ["quiet"])])
            check("a rule that reaches every host passes", (0, True), (code, "reaches all 2 hosts" in out))
            check(
                "a rule not aggregated by host is skipped and named, not checked",
                (True, False),
                ("FilterlogSilent, FirewallBlocks" in out, "FirewallBlocks: reaches" in out),
            )
            check(
                "a rule pinned to one host by equality is skipped and named, though it aggregates by host",
                (True, False),
                ("FirewallBlocks, GateRefused" in out, "GateRefused: reaches" in out),
            )
            code, _ = run([])
            check("a Loki with no host logs at all stops rather than passing", True, code != 0)
            code, _ = run([({"log_type": "journal"}, ["no host label"])])
            check("a stream with no host label is not a host", True, code != 0)

            # #2355: the rules as they stood at 83cee888, over the streams those
            # hosts ship. Saruman's varlog is package logs.
            def kernel_rule(*selectors: str) -> None:
                counts = " or ".join(
                    f'sum by (host) (count_over_time({sel} |~ "Out of memory: Kill(ed)? process" [15m]))'
                    for sel in selectors
                )
                group = {"name": "system", "rules": [{"alert": "KernelOomKill", "expr": f"({counts}) > 0"}]}
                (rules_dir / "auth.rules.yaml").write_text(yaml.safe_dump({"groups": [group]}), encoding="utf-8")

            def ships(host: str, log_type: str, *lines: str, **labels: str) -> Stream:
                return {"host": host, "log_type": log_type, **labels}, list(lines)

            files = '{log_type=~"syslog|varlog"}'
            kernel = '{log_type="journal", transport="kernel"}'
            oom = "Out of memory: Killed process 4242 (java)"
            packages = ships("Saruman", "varlog", "status installed libc6", source="varlog")
            quiet = [
                ships("oracle", "syslog", "oracle kernel: eth0: link up", source="syslog"),
                ships("oracle", "journal", "eth0: link up", transport="kernel"),
                packages,
                ships("Saruman", "journal", "vmbr0: port 1 entered forwarding state", transport="kernel"),
            ]

            kernel_rule(files)
            code, out = run([*quiet, ships("Saruman", "journal", oom, transport="kernel")])
            check(
                "a rule that reaches a host only through an unrelated stream fails when its lines are elsewhere (#2355)",
                (1, True, True),
                (code, "FAIL" in out and "Saruman" in out, "journal 1" in out and "varlog" in out),
            )
            code, out = run(quiet)
            check(
                "and warns before any such line exists, naming the host and the log it does not read",
                (0, True, False, 1),
                (code, "only through varlog" in out, "reaches all" in out, out.count("WARN")),
            )
            code, out = run([*quiet, ships("golem", "varlog", "startup"), ships("golem", "journal", "up")])
            check("a second host of the same shape does not vouch for the first", 2, out.count("only through varlog"))
            code, out = run([*quiet, ships("oracle", "varlog", oom)])
            check("nor does a part log that carried the line on another host", 1, out.count("only through varlog"))
            code, out = run([*quiet, ships("Saruman", "varlog", oom)])
            check("one that carried it on this host is a source for it", True, "reaches all 2" in out)

            kernel_rule('{log_type="varlog"}')
            code, out = run([packages, quiet[3]])
            check("a rule about a part log alone is not told to read the system log", True, "reaches all 1" in out)
            code, out = run([packages])
            check("nor is one on a host that ships no system log", True, "reaches all 1" in out)

            kernel_rule(files, kernel)
            code, out = run([*quiet, ships("Saruman", "journal", oom, transport="kernel")])
            check("the rule widened to the kernel's journal passes", (0, True), (code, "reaches all 2 hosts" in out))

            # The kernel branch is quiet: what the rule reads is in its selector,
            # not in whether the kernel happened to log today.
            no_kernel = [*quiet[:3], ships("Saruman", "journal", "up", transport="syslog")]
            code, out = run([*no_kernel, ships("Saruman", "journal", oom, transport="syslog")])
            check(
                "a logger line is narrowed out, not a failure, though the kernel's branch is quiet",
                (0, True),
                (code, "WARN" in out and "outside" in out),
            )
            code, out = run(no_kernel)
            check("nor is a journal the rule selects called unread while that branch is quiet", 0, out.count("WARN"))
            kernel_rule(files, '{log_type="journal", host!="Saruman", transport="kernel"}')
            code, out = run([*no_kernel, ships("Saruman", "journal", oom, transport="kernel")])
            check("a journal branch that leaves this host out does not read its journal", 1, code)

            kernel_rule(kernel)
            code, out = run(
                [
                    quiet[1],
                    ships("oracle", "journal", oom, transport="syslog"),
                    ships("oracle", "syslog", f"oracle logger: {oom}"),
                ]
            )
            check(
                "lines left out of a system log the rule reads are warned about, not failed (logger)",
                (0, True),
                (code, "WARN" in out and "outside" in out and "journal 1, syslog 1" in out),
            )
            code, out = run(
                [
                    ships("oracle", "journal", oom, transport="kernel"),
                    ships("oracle", "syslog", f"oracle kernel: {oom}"),
                ]
            )
            check("syslog's copy of a line the rule caught is nothing", (0, True), (code, "reaches all 1" in out))
    finally:
        REPO, query = saved_repo, saved_query

    return failed


if __name__ == "__main__":
    if "--self-test" in sys.argv[1:]:
        sys.exit(self_test())
    sys.exit(main())
