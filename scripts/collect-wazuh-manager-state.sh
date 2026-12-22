#!/usr/bin/env bash
#
# The Wazuh manager's own working numbers, for the lab's Prometheus (#1038).
#
# THE GAP. The lab Prometheus had the indexer's metrics (opensearch.alloy) and
# nothing from the manager. A manager whose agents have quietly disconnected,
# or whose analysis queue is full and dropping events, looks healthy from the
# indexer: it is simply written to less. GuestServiceUnhealthy (#858) on the
# estate says whether wazuh-remoted is running at all. This says how well the
# manager is doing its job, in the lab, for whoever is already looking. It
# pages no one (ADR-0020).
#
# WHAT THIS READS, from inside soc-wazuh-manager by `docker exec`:
#   /var/ossec/var/run/wazuh-analysisd.state   queue usage per queue (a 0..1
#       fraction, elements / (size - 1), queue_op.c), events received and
#       dropped, and alerts written to disk. Rewritten every 5 s
#       (analysisd.state_interval). Alerts written is the manager's side of
#       WazuhAlertsNotIndexed: alerts it produced, set against the alerts the
#       indexer took, because nothing else on the indexer tells a dead filebeat
#       from a quiet SIEM.
#   /var/ossec/var/run/wazuh-remoted.state     its queue, TCP sessions,
#       discarded messages. Also every 5 s.
#   /var/ossec/bin/agent_control -l -j         every agent and its status:
#       Active, Disconnected, Never connected, Pending or Unknown
#       (read-agents.c). Agent 000, the manager itself, is not counted.
#       Written twice: a count per status (homelab_wazuh_agents), and one
#       series per agent, homelab_wazuh_agent_active{agent="<name>"} 1 or 0,
#       which WazuhAgentsNotConnected joins to each guest's windows_exporter
#       by name.
# Keys and formats read from the 4.14.8 source, when the stack ran it; the
# version it runs now is in stacks/soc/compose.yaml alone.
#
# ON WAZUH 5.0 (ADR-0219) those files and agent_control are gone, and the
# manager lives under /var/wazuh-manager. It is told apart by its engine's
# socket, and read over the manager's own unix sockets instead, still by
# `docker exec`:
#   queue/sockets/engine-api-http.sock  POST /metrics/dump: the engine's
#       router and indexer queues (percent, written as 0..1 like 4.x), events
#       received, processed and dropped. Dropped is the router's plus the
#       indexer connector's: 5.0 has no alerts file and no filebeat, so an
#       event the indexer never took is the one WazuhAlertsNotIndexed used to
#       catch. Its source name stays analysisd.
#   remoted's getstats, through the framework's own python: its received
#       queue, TCP sessions and discarded messages, as the 4.x state file.
#   queue/sockets/remote-admin-http.sock  GET /metrics: the days left on the
#       certificate agents connect to on 1517, and open HTTPS connections.
#       Optional; WazuhRemotedCertificateExpiring reads the first.
#   queue/sockets/wdb-http.sock  GET /v1/agents/all: every agent and its
#       status in wazuh-db's words (active, disconnected, never_connected,
#       pending), written as the same two agent series.
# Read off a 5.0.0 manager, 2026-12-17.
#
# THE 4.x STATE FILES SAID "THIS FILE WILL BE DEPRECATED IN FUTURE VERSIONS",
# and 5.0 removed them. So each source reports whether it was read, as
# homelab_wazuh_manager_source_ok, and WazuhManagerStateUnreadable fires on a
# 0. An upgrade that changes a source is a loud alert, not a quiet absence of
# series.
#
# No credentials: the files, sockets and command need only `docker exec`, which root
# on odin already has. No new container, image or API user.
#
# Usage: scripts/collect-wazuh-manager-state.sh [--print]
#        scripts/collect-wazuh-manager-state.sh --self-test
set -uo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
PROM="${TEXTFILE_DIR}/wazuh-manager-state.prom"
CONTAINER="${CONTAINER:-soc-wazuh-manager}"
EXEC_TIMEOUT="${EXEC_TIMEOUT:-20}"
# The real answers are a few KB. Anything near this is not them.
MAX_BYTES="${MAX_BYTES:-1048576}"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

# render DIR — the exposition, from DIR/<source>.{out,rc} (4.x: analysisd,
# remoted, agents; 5.0, told by DIR/engine.rc: engine, remoted, remoted_admin,
# agents).
render() {
  MAX_BYTES="$MAX_BYTES" python3 - "$1" <<'PY'
import json, os, re, sys

d = sys.argv[1]
MAX = int(os.environ["MAX_BYTES"])
LINE = re.compile(r"^([a-z_]+)='([^']*)'$")
STATUS = {"Active": "active", "Disconnected": "disconnected", "Never connected": "never_connected",
          "Pending": "pending", "Unknown": "unknown"}


def read(name):
    """The command's output, or None when it failed, was too big, or is absent."""
    try:
        with open(f"{d}/{name}.rc") as fh:
            if fh.read().strip() != "0":
                return None
        if os.path.getsize(f"{d}/{name}.out") > MAX:
            return None
        with open(f"{d}/{name}.out", encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except (OSError, ValueError):
        return None


def state(text):
    out = {}
    for line in (text or "").splitlines():
        m = LINE.match(line.strip())
        if m:
            out[m[1]] = m[2]
    return out


def num(v):
    try:
        f = float(v)
    except (TypeError, ValueError):
        return None
    return f if f == f and abs(f) != float("inf") else None


def count(v):
    """A non-negative number, or None. 0 is a count, not a missing value."""
    f = num(v)
    return f if f is not None and f >= 0 else None


ok, lines = {}, []


def load(name):
    """A source's answer parsed as JSON, or None."""
    try:
        return json.loads(read(name) or "")
    except (ValueError, RecursionError):
        return None


def agent_lines(agents, status_of):
    """The per-status counts and per-agent series, from a list of agent rows."""
    counts = dict.fromkeys(STATUS.values(), 0)
    per_agent = {}
    for agent in agents:
        if not isinstance(agent, dict) or str(agent.get("id")) in ("000", "0"):
            continue
        status = status_of(agent)
        counts[status] += 1
        # One series per agent, so WazuhAgentsNotConnected can join each
        # running guest to its own agent by name rather than compare two
        # counts, where any other Active agent would fill a missing guest's
        # place. The name is the guest's hostname, which is what its
        # windows_exporter's `instance` label is too: lowercased, and kept to
        # characters a label value needs no escaping for. A name that comes
        # out empty is left out rather than guessed.
        name = re.sub(r"[^a-z0-9_.-]", "", str(agent.get("name", "")).lower())
        if name:
            per_agent[name] = max(per_agent.get(name, 0), int(status == "active"))
    out = [f'homelab_wazuh_agents{{status="{status}"}} {n}' for status, n in counts.items()]
    out += [f'homelab_wazuh_agent_active{{agent="{name}"}} {active}' for name, active in sorted(per_agent.items())]
    return out


def wazuh5():
    """Wazuh 5.0: the engine's metrics, remoted's getstats and wazuh-db's agents.

    The same series as 4.x where they mean the same thing, so the alerts carry
    across the upgrade, and the source names stay analysisd, remoted, agents.
    """
    dump = load("engine")
    g = {}
    if isinstance(dump, dict) and dump.get("status") == "OK" and isinstance(dump.get("global"), list):
        g = {m.get("name"): num(m.get("value")) for m in dump["global"] if isinstance(m, dict)}
    # The engine says percent, 0..100, where 4.x's state file said 0..1.
    router = g.get("router.queue.usage.percent")
    ok["analysisd"] = int(
        router is not None and 0 <= router <= 100
        and all(count(g.get(k)) is not None for k in ("server.events.received", "router.events.dropped",
                                                      "router.events.processed", "indexer.events.dropped"))
    )
    if ok["analysisd"]:
        for queue in ("router", "indexer"):
            v = g.get(f"{queue}.queue.usage.percent")
            if v is not None and 0 <= v <= 100:
                lines.append(f'homelab_wazuh_analysisd_queue_usage_ratio{{queue="{queue}"}} {v / 100}')
        lines.append(f"homelab_wazuh_analysisd_events_received_total {int(g['server.events.received'])}")
        # Dropped on the way in (a full router queue) or on the way out (the
        # indexer refused or could not take them): either way the SOC never
        # sees them, which is what WazuhEventsDropped means.
        dropped = g["router.events.dropped"] + g["indexer.events.dropped"]
        lines.append(f"homelab_wazuh_analysisd_events_dropped_total {int(dropped)}")
        # 5.0 writes no alerts: every event is indexed and the indexer's
        # detectors raise findings. So there is no alerts_written, and these
        # two carry what WazuhAlertsNotIndexed read about filebeat. No rule
        # reads them: on 5.0 only the summed drop counter above is alerted on,
        # through WazuhEventsDropped, and these two are for reading by hand.
        lines.append(f"homelab_wazuh_engine_events_processed_total {int(g['router.events.processed'])}")
        lines.append(f"homelab_wazuh_engine_indexer_events_dropped_total {int(g['indexer.events.dropped'])}")

    r = load("remoted")
    m = r.get("metrics") if isinstance(r, dict) else None
    received = (m or {}).get("queues", {}).get("received", {}) if isinstance(m, dict) else {}
    size = num(received.get("size")) if isinstance(received, dict) else None
    usage = num(received.get("usage")) if isinstance(received, dict) else None
    ok["remoted"] = int(size is not None and size > 0 and usage is not None and 0 <= usage <= 1)
    if ok["remoted"]:
        lines.append(f"homelab_wazuh_remoted_queue_usage_ratio {usage}")
        sessions = count(m.get("tcp_sessions"))
        if sessions is not None:
            lines.append(f"homelab_wazuh_remoted_tcp_sessions {int(sessions)}")
        breakdown = m.get("messages", {}).get("received_breakdown", {})
        discarded = count(breakdown.get("discarded")) if isinstance(breakdown, dict) else None
        if discarded is not None:
            lines.append(f"homelab_wazuh_remoted_discarded_total {int(discarded)}")

    # 5.0's agents reach remoted over HTTPS (1517). Its admin socket says how
    # many days its certificate has left: the one certificate an agent pins.
    admin = load("remoted_admin")
    if isinstance(admin, dict) and isinstance(admin.get("metrics"), list):
        am = {x.get("name"): num(x.get("value")) for x in admin["metrics"] if isinstance(x, dict)}
        for key, metric in (("remoted.server.tls.cert_expiry_days", "homelab_wazuh_remoted_tls_cert_expiry_days"),
                            ("remoted.server.connections.open", "homelab_wazuh_remoted_https_connections")):
            if am.get(key) is not None:
                lines.append(f"{metric} {am[key]:g}")

    agents = load("agents")
    ok["agents"] = int(isinstance(agents, list))
    if ok["agents"]:
        # wazuh-db's own words: active, disconnected, never_connected, pending.
        lines.extend(agent_lines(agents, lambda a: str(a.get("status", "")) if str(a.get("status", "")) in
                                 STATUS.values() else "unknown"))


def wazuh4():
    a = state(read("analysisd"))
    # Readable means the values this reads are numbers in range, not merely that
    # the keys exist: a file of 'nan's is as unreadable as no file.
    event_usage = num(a.get("event_queue_usage"))
    ok["analysisd"] = int(
        event_usage is not None and 0 <= event_usage <= 1
        and all(count(a.get(k)) is not None for k in ("events_received", "events_dropped", "alerts_written"))
    )
    if ok["analysisd"]:
        for key, value in sorted(a.items()):
            if key.endswith("_queue_usage"):
                v = num(value)
                if v is not None and 0 <= v <= 1:  # -1 is "no such queue"
                    q = key[: -len("_queue_usage")]
                    lines.append(f'homelab_wazuh_analysisd_queue_usage_ratio{{queue="{q}"}} {v}')
        for key, metric in (("events_received", "homelab_wazuh_analysisd_events_received_total"),
                            ("events_dropped", "homelab_wazuh_analysisd_events_dropped_total"),
                            ("alerts_written", "homelab_wazuh_analysisd_alerts_written_total")):
            v = num(a.get(key))
            if v is not None and v >= 0:
                lines.append(f"{metric} {int(v)}")

    r = state(read("remoted"))
    used, size = num(r.get("queue_size")), num(r.get("total_queue_size"))
    ok["remoted"] = int(used is not None and used >= 0 and size is not None and size > 0)
    if ok["remoted"]:
        lines.append(f"homelab_wazuh_remoted_queue_usage_ratio {used / size}")
        for key, metric in (("tcp_sessions", "homelab_wazuh_remoted_tcp_sessions"),
                            ("discarded_count", "homelab_wazuh_remoted_discarded_total")):
            v = num(r.get(key))
            if v is not None and v >= 0:
                lines.append(f"{metric} {int(v)}")

    try:
        doc = json.loads(read("agents") or "")
        agents = doc["data"] if isinstance(doc, dict) and doc.get("error") == 0 else None
    except (ValueError, RecursionError):
        agents = None
    ok["agents"] = int(isinstance(agents, list))
    if ok["agents"]:
        # agent_control's words; the manager's own row (000) says "Active/Local".
        lines.extend(agent_lines(agents, lambda a: STATUS.get(str(a.get("status", "")), "unknown")))

if os.path.exists(f"{d}/engine.rc"):
    wazuh5()
else:
    wazuh4()

for source in ("analysisd", "remoted", "agents"):
    lines.append(f'homelab_wazuh_manager_source_ok{{source="{source}"}} {ok[source]}')

print("# Wazuh manager state, by scripts/collect-wazuh-manager-state.sh (#1038).")
for line in lines:
    print(line)
PY
}

if [[ "${1:-}" == "--self-test" ]]; then
  fail=0
  pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$1"; }
  flunk() { printf '\033[0;31m  FAIL\033[0m %s\n%s\n' "$1" "$2"; fail=1; }
  has() { if grep -qxF -- "$2" <<<"$out"; then pass "$1"; else flunk "$1" "       missing  $2"; fi; }
  lacks() { if grep -qF -- "$2" <<<"$out"; then flunk "$1" "       present  $2"; else pass "$1"; fi; }
  put() { printf '%s' "$3" > "${WORK_DIR}/$1.out"; printf '%s' "$2" > "${WORK_DIR}/$1.rc"; }

  # The shapes state.c at 4.14.8 writes, trimmed to the keys read here plus a
  # comment line and a key that is not.
  put analysisd 0 "# State file for wazuh-analysisd
# THIS FILE WILL BE DEPRECATED IN FUTURE VERSIONS

# Events received
events_received='48211'

# Events dropped
events_dropped='0'

# Alerts written to disk
alerts_written='5120'

# Event queue
event_queue_usage='0.12'
event_queue_size='16384'
alerts_queue_usage='0.97'
syscheck_queue_usage='-1.00'
firewall_written='3'
"
  put remoted 0 "# State file for wazuh-remoted
queue_size='2048'
total_queue_size='131072'
tcp_sessions='6'
discarded_count='12'
"
  put agents 0 '{"error":0,"data":[{"id":"000","name":"odin","ip":"127.0.0.1","status":"Active/Local"},{"id":"001","name":"bahamut","ip":"any","status":"Active"},{"id":"002","name":"leviathan","ip":"any","status":"Disconnected"},{"id":"003","name":"titan","ip":"any","status":"Never connected"},{"id":"004","name":"ramuh","ip":"any","status":"Active"},{"id":"005","name":"x","ip":"any","status":"something new"}]}'
  out="$(render "${WORK_DIR}")"

  has "the event queue, as a 0..1 ratio" 'homelab_wazuh_analysisd_queue_usage_ratio{queue="event"} 0.12'
  has "the alerts queue near full" 'homelab_wazuh_analysisd_queue_usage_ratio{queue="alerts"} 0.97'
  lacks "a -1, no such queue, is not a ratio" 'queue="syscheck"'
  has "events received is a counter" 'homelab_wazuh_analysisd_events_received_total 48211'
  has "events dropped is a counter" 'homelab_wazuh_analysisd_events_dropped_total 0'
  has "alerts written is a counter" 'homelab_wazuh_analysisd_alerts_written_total 5120'
  lacks "firewall alerts are not alerts written" 'firewall'
  has "remoted's queue as used over total" 'homelab_wazuh_remoted_queue_usage_ratio 0.015625'
  has "remoted's TCP sessions" 'homelab_wazuh_remoted_tcp_sessions 6'
  has "remoted's discarded messages" 'homelab_wazuh_remoted_discarded_total 12'
  has "active agents, not counting the manager" 'homelab_wazuh_agents{status="active"} 2'
  has "disconnected agents" 'homelab_wazuh_agents{status="disconnected"} 1'
  has "never-connected agents" 'homelab_wazuh_agents{status="never_connected"} 1'
  has "a status this does not know is unknown" 'homelab_wazuh_agents{status="unknown"} 1'
  has "an empty status is reported as zero" 'homelab_wazuh_agents{status="pending"} 0'
  has "each agent by name: an active one is 1" 'homelab_wazuh_agent_active{agent="bahamut"} 1'
  has "a disconnected one is 0" 'homelab_wazuh_agent_active{agent="leviathan"} 0'
  has "a never-connected one is 0" 'homelab_wazuh_agent_active{agent="titan"} 0'
  lacks "the manager's own row has no per-agent series" 'agent="odin"'
  for s in analysisd remoted agents; do has "${s} read" "homelab_wazuh_manager_source_ok{source=\"${s}\"} 1"; done

  # A future version without the state files, and an agent_control that failed.
  put analysisd 1 ""
  put remoted 0 "cat: /var/ossec/var/run/wazuh-remoted.state: No such file or directory"
  put agents 0 '{"error":1,"message":"Unable to read agents"}'
  out="$(render "${WORK_DIR}")"
  has "a failed read is a 0, not silence" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'
  has "output that is not a state file is a 0" 'homelab_wazuh_manager_source_ok{source="remoted"} 0'
  has "agent_control reporting an error is a 0" 'homelab_wazuh_manager_source_ok{source="agents"} 0'
  lacks "and no numbers are made up" 'homelab_wazuh_agents{'
  lacks "and no agent is made up either" 'homelab_wazuh_agent_active{'
  lacks "or ratios" '_ratio'

  # Garbage and oversize.
  put agents 0 'not json'
  put analysisd 0 "event_queue_usage='nan'
events_received='10'
events_dropped='0'"
  put remoted 0 "queue_size='12'
total_queue_size='0'"
  out="$(render "${WORK_DIR}")"
  has "agent_control output that is not JSON is a 0" 'homelab_wazuh_manager_source_ok{source="agents"} 0'
  lacks "a NaN usage is not reported" 'queue="event"'
  has "and a NaN event queue makes analysisd unreadable" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'
  has "a zero total queue size makes remoted unreadable" 'homelab_wazuh_manager_source_ok{source="remoted"} 0'
  put analysisd 0 "event_queue_usage='0.10'
events_received='10'"
  out="$(render "${WORK_DIR}")"
  has "a missing events_dropped makes analysisd unreadable" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'
  # A version that stops writing alerts_written would otherwise starve
  # WazuhAlertsNotIndexed of its left-hand side, which reads as "no alerts" and
  # never fires. Unreadable is the loud way to say it.
  put analysisd 0 "event_queue_usage='0.10'
events_received='10'
events_dropped='0'"
  out="$(render "${WORK_DIR}")"
  has "a missing alerts_written makes analysisd unreadable" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'
  lacks "and reports no alerts count" 'alerts_written'
  put analysisd 0 "event_queue_usage='0.50'
events_received='1'
events_dropped='0'
alerts_written='1'"
  out="$(MAX_BYTES=5 render "${WORK_DIR}")"
  has "an answer over the byte cap is a 0" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'

  # Wazuh 5.0. The shapes 5.0.0's sockets gave on the scratch stack
  # (2026-12-17), trimmed and given numbers. The agent rows are wazuh-db's
  # /v1/agents/all fields as 5.0's own metrics_snapshot.py reads them: an
  # integer id, 0 for the manager, and a lowercase status.
  put engine 0 '{"status":"OK","global":[{"name":"router.queue.usage.percent","type":"pull","value":92.5},{"name":"indexer.queue.usage.percent","type":"pull","value":3},{"name":"router.events.dropped","type":"counter","value":4},{"name":"indexer.events.dropped","type":"pull","value":2},{"name":"router.events.processed","type":"counter","value":9000},{"name":"server.events.received","type":"counter","value":9100},{"name":"router.eps.1m","type":"pull","value":7}],"spaces":[],"name":"wazuh-manager-analysisd"}'
  put remoted 0 '{"name":"wazuh-manager-remoted","metrics":{"queues":{"received":{"size":131072,"usage":0.25}},"tcp_sessions":3,"messages":{"received_breakdown":{"discarded":7,"events":500}}}}'
  put remoted_admin 0 '{"name":"remoted","metrics":[{"name":"remoted.server.tls.cert_expiry_days","value":3649.0},{"name":"remoted.server.connections.open","value":2.0},{"name":"remoted.enroll.accepted","value":0}]}'
  put agents 0 '[{"id":0,"name":"odin","status":"active"},{"id":1,"name":"Bahamut","status":"active"},{"id":2,"name":"leviathan","status":"disconnected"},{"id":3,"name":"titan","status":"never_connected"},{"id":4,"name":"ramuh","status":"pending"},{"id":5,"name":"x","status":"something new"}]'
  out="$(render "${WORK_DIR}")"
  has "5.0: the router queue, percent made a 0..1 ratio" 'homelab_wazuh_analysisd_queue_usage_ratio{queue="router"} 0.925'
  has "5.0: the indexer queue too" 'homelab_wazuh_analysisd_queue_usage_ratio{queue="indexer"} 0.03'
  has "5.0: events received is the engine server's" 'homelab_wazuh_analysisd_events_received_total 9100'
  has "5.0: dropped is the router's and the indexer's together" 'homelab_wazuh_analysisd_events_dropped_total 6'
  has "5.0: events processed" 'homelab_wazuh_engine_events_processed_total 9000'
  has "5.0: events the indexer dropped, on their own" 'homelab_wazuh_engine_indexer_events_dropped_total 2'
  lacks "5.0: no alerts written, because 5.0 writes no alerts" 'alerts_written'
  lacks "5.0: a metric this does not read is not written" 'eps'
  has "5.0: remoted's received queue" 'homelab_wazuh_remoted_queue_usage_ratio 0.25'
  has "5.0: remoted's TCP sessions" 'homelab_wazuh_remoted_tcp_sessions 3'
  has "5.0: remoted's discarded messages" 'homelab_wazuh_remoted_discarded_total 7'
  has "5.0: days left on the certificate agents pin" 'homelab_wazuh_remoted_tls_cert_expiry_days 3649'
  has "5.0: open HTTPS agent connections" 'homelab_wazuh_remoted_https_connections 2'
  has "5.0: active agents, not counting the manager" 'homelab_wazuh_agents{status="active"} 1'
  has "5.0: pending is its own status" 'homelab_wazuh_agents{status="pending"} 1'
  has "5.0: never_connected as wazuh-db spells it" 'homelab_wazuh_agents{status="never_connected"} 1'
  has "5.0: a status this does not know is unknown" 'homelab_wazuh_agents{status="unknown"} 1'
  has "5.0: an agent's name is lowercased" 'homelab_wazuh_agent_active{agent="bahamut"} 1'
  has "5.0: a disconnected agent is 0" 'homelab_wazuh_agent_active{agent="leviathan"} 0'
  lacks "5.0: the manager's own row (id 0) has no series" 'agent="odin"'
  for s in analysisd remoted agents; do has "5.0: ${s} read" "homelab_wazuh_manager_source_ok{source=\"${s}\"} 1"; done

  put engine 0 '{"status":"OK","global":[{"name":"router.queue.usage.percent","value":140},{"name":"router.events.dropped","value":0},{"name":"indexer.events.dropped","value":0},{"name":"router.events.processed","value":1},{"name":"server.events.received","value":1}]}'
  put remoted 0 '{"metrics":{"queues":{"received":{"size":0,"usage":0}}}}'
  put remoted_admin 1 ''
  put agents 22 ''
  out="$(render "${WORK_DIR}")"
  has "5.0: a percent over 100 makes analysisd unreadable" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'
  has "5.0: a zero-size received queue makes remoted unreadable" 'homelab_wazuh_manager_source_ok{source="remoted"} 0'
  has "5.0: a failed agents request is a 0" 'homelab_wazuh_manager_source_ok{source="agents"} 0'
  lacks "5.0: an unread admin socket writes no expiry" 'cert_expiry'
  lacks "5.0: and no agent is made up" 'homelab_wazuh_agents{'
  put engine 0 '{"status":"OK","global":[{"name":"router.queue.usage.percent","value":1},{"name":"router.events.dropped","value":0},{"name":"server.events.received","value":1},{"name":"router.events.processed","value":1}]}'
  put remoted 0 '{"metrics":{"queues":{"received":{"size":10,"usage":4}}}}'
  out="$(render "${WORK_DIR}")"
  has "5.0: no indexer.events.dropped makes analysisd unreadable" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'
  has "5.0: a usage that is a count, not a fraction, makes remoted unreadable" 'homelab_wazuh_manager_source_ok{source="remoted"} 0'
  put engine 0 '{"status":"ERROR","global":[]}'
  out="$(render "${WORK_DIR}")"
  has "5.0: an engine that answers ERROR is a 0" 'homelab_wazuh_manager_source_ok{source="analysisd"} 0'
  exit $fail
fi

PRINT_ONLY=0
[[ "${1:-}" == "--print" ]] && PRINT_ONLY=1

command -v docker >/dev/null 2>&1 || die "no docker on this host."
command -v python3 >/dev/null 2>&1 || die "no python3 to parse the manager's answers."

# A manager that is not running writes nothing: GuestServiceUnhealthy on the
# estate and InstanceDown-shaped rules already say so, and every source here
# would be a false 0 for a known reason. WazuhManagerStateStale says the file
# stopped moving.
[[ "$(docker inspect --format '{{.State.Running}}' "${CONTAINER}" 2>/dev/null)" == "true" ]] \
  || die "${CONTAINER} is not running; nothing written."

grab() {
  timeout -k 5 "${EXEC_TIMEOUT}" docker exec "${CONTAINER}" "${@:2}" 2>/dev/null \
    | head -c "$((MAX_BYTES + 1))" > "${WORK_DIR}/$1.out"
  printf '%s' "${PIPESTATUS[0]}" > "${WORK_DIR}/$1.rc"
}
# 5.0 (ADR-0219) moved the manager to /var/wazuh-manager and removed both
# state files and agent_control. Its daemons answer HTTP on Unix sockets
# instead, which the image's curl reaches; remoted's getstats is still the
# framework's own binary protocol, so its own Python asks it.
W5=/var/wazuh-manager
SOCK="${W5}/queue/sockets"
if timeout -k 5 "${EXEC_TIMEOUT}" docker exec "${CONTAINER}" test -S "${SOCK}/engine-api-http.sock" 2>/dev/null; then
  grab engine curl -sf -m 10 -X POST --unix-socket "${SOCK}/engine-api-http.sock" \
    -H 'Content-Type: application/json' -d '{}' http://localhost/metrics/dump
  grab remoted sh -c "cd /tmp && exec ${W5}/framework/python/bin/python3 -c 'import json
from wazuh.core import common
from wazuh.core.stats import get_daemons_stats_socket
print(json.dumps(get_daemons_stats_socket(common.REMOTED_SOCKET), default=str))'"
  grab remoted_admin curl -sf -m 10 --unix-socket "${SOCK}/remote-admin-http.sock" http://localhost/metrics
  grab agents curl -sf -m 10 --unix-socket "${SOCK}/wdb-http.sock" http://localhost/v1/agents/all
else
  grab analysisd cat /var/ossec/var/run/wazuh-analysisd.state
  grab remoted cat /var/ossec/var/run/wazuh-remoted.state
  grab agents /var/ossec/bin/agent_control -l -j
fi

out="$(render "${WORK_DIR}")" || die "could not render the manager's answers."
if ((PRINT_ONLY)); then printf '%s\n' "$out"; exit 0; fi

[[ -d "${TEXTFILE_DIR}" ]] || die "no ${TEXTFILE_DIR}"
tmp="${PROM}.$$"
printf '%s\n' "$out" > "${tmp}" || { rm -f "${tmp}"; die "could not write ${tmp}"; }
chmod 0644 "${tmp}"
mv -f "${tmp}" "${PROM}"
printf 'wazuh-manager-state %s\n' "$(grep -o 'source="[a-z]*"} [01]' <<<"$out" | tr '\n' ' ')"
