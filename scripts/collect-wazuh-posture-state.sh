#!/usr/bin/env bash
#
# The lab's security posture as Wazuh measures it: each agent's SCA score and
# its open vulnerabilities by severity, for the lab's Prometheus.
#
# THE GAP. The SOC has run SCA (every 12 h) and vulnerability detection since
# it was built, and nothing looked at either. A guest whose CIS score fell
# after a change, or that picked up a Critical CVE, showed only in the Wazuh
# dashboard, for whoever happened to open it. This writes the two numbers to
# the textfile collector beside collect-wazuh-manager-state.sh's, so that
# soc.rules.yaml can say when one moves the wrong way. It pages no one
# (ADR-0020). The raw results, which check failed and which CVE, stay in the
# SOC: only counts leave it.
#
# WHAT THIS READS, from inside soc-wazuh-manager by `docker exec`:
#   /var/ossec/bin/agent_control -l -j   agent ids and names. Agent 000, the
#       manager's own container, is left out: its SCA policy is the image's
#       distribution, not a host of this estate.
#   /var/ossec/queue/db/<id>.db           each agent's sca_scan_info rows (the
#       last scan of each policy: pass, fail, invalid, score, end time), read
#       read-only by the manager's own Python. 4.x keeps SCA here; 5.0 moves it
#       to the indexer (#1176), where it is read instead (below).
#   wazuh-states-vulnerabilities-*        the indexer's current vulnerability
#       state, one document per agent and CVE, counted by agent and severity.
#       The alert stream is no use for this: a manager upgrade re-scans and
#       writes "Solved" and "Active" for every CVE again (765 and 764 on
#       2026-11-30), so new alerts are not new vulnerabilities.
#
# ON WAZUH 5.0 (ADR-0219), told by wazuh-db's HTTP socket, agent_control and
# the per-agent databases are gone and both counts live in the indexer:
#   wdb-http.sock /v1/agents/all         agent ids and names, as the manager
#       collector reads them.
#   wazuh-states-sca-*                   one document per agent, policy and
#       check, with check.result Passed, Failed, Not applicable or Not run.
#       5.0 stores no score, so it is rebuilt as 4.x made it, passed * 100 //
#       (passed + failed); the other two are 4.x's invalid. 5.0 keeps no scan
#       end time, so that series is 4.x only.
#   wazuh-states-vulnerabilities-*       the same count, by wazuh.agent.name.
# The 5.0 manager keeps its indexer credential in a keystore, so those two
# queries run inside the indexer's container (INDEXER_CONTAINER, default
# soc-wazuh-indexer) as the admin certificate mounted there, as
# scripts/wazuh5_ruleset.py does. Read off a 5.0.0 indexer, 2026-12-17.
#
# THE CREDENTIAL (4.x) never leaves the manager container. The query runs in the
# container's own shell, from INDEXER_USERNAME and INDEXER_PASSWORD, which
# compose.yaml already gives the manager, and reaches curl on stdin (-K -),
# not on a command line. TLS is verified against the root CA the manager
# already mounts. Nothing is stored or printed.
#
# Each source reports whether it was read, as homelab_wazuh_posture_source_ok,
# and WazuhPostureStateUnreadable fires on a 0, for the reason the manager
# collector gives: an upgrade that moves a source is a loud alert, not a quiet
# absence of series.
#
# Usage: scripts/collect-wazuh-posture-state.sh [--print]
#        scripts/collect-wazuh-posture-state.sh --self-test
set -euo pipefail

TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/node_exporter/textfile_collector}"
PROM="${TEXTFILE_DIR}/wazuh-posture-state.prom"
CONTAINER="${CONTAINER:-soc-wazuh-manager}"
EXEC_TIMEOUT="${EXEC_TIMEOUT:-60}"
# The real answers are tens of KB. Anything near this is not them.
MAX_BYTES="${MAX_BYTES:-4194304}"

die() { printf '\033[0;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${WORK_DIR}"' EXIT

# render DIR — the exposition, from DIR/{agents,sca,vulns}.{out,rc}; DIR/wazuh5
# marks a 5.0 manager's shapes.
render() {
  MAX_BYTES="$MAX_BYTES" python3 - "$1" <<'PY'
import json, os, re, sys

d = sys.argv[1]
MAX = int(os.environ["MAX_BYTES"])
SEVERITIES = ("critical", "high", "medium", "low")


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


def load(name):
    try:
        return json.loads(read(name) or "")
    except (ValueError, RecursionError):
        return None


def label(value):
    """Lowercased, and kept to characters a label value needs no escaping for."""
    return re.sub(r"[^a-z0-9_.-]", "", str(value).lower())


def count(v):
    return v if isinstance(v, int) and not isinstance(v, bool) and v >= 0 else None


ok, lines = {}, []
# A 5.0 manager (ADR-0219), as the collection below found it.
WAZUH5 = os.path.exists(f"{d}/wazuh5")

doc = load("agents")
if WAZUH5:
    # wazuh-db's list: a bare array, ids as numbers, 0 the manager.
    agents = doc if isinstance(doc, list) else None
else:
    agents = doc["data"] if isinstance(doc, dict) and doc.get("error") == 0 and isinstance(doc.get("data"), list) else None
ok["agents"] = int(agents is not None)
names = {}
for agent in agents or []:
    if isinstance(agent, dict) and str(agent.get("id")).lstrip("0") not in ("", "None"):
        name = label(agent.get("name", ""))
        if name:
            names[str(agent["id"])] = name


def buckets(agg, key):
    """agg[key]'s buckets, or None when it is not that shape or ran out of buckets."""
    try:
        b = agg[key]["buckets"]
        return b if isinstance(b, list) and agg[key].get("sum_other_doc_count", 0) == 0 else None
    except (TypeError, KeyError):
        return None


def sca5():
    """5.0 keeps one document per check, not a score per scan. So the score is
    rebuilt the way 4.x made it, passed * 100 // (passed + failed), from the
    indexer's counts by agent, policy and result; Not applicable and Not run
    are 4.x's invalid. An unknown result is a changed shape, so unreadable."""
    v = load("sca")
    top = buckets(v.get("aggregations") if isinstance(v, dict) else None, "a")
    if top is None:
        return None
    known = set(names.values())
    out = []
    for a in top:
        pols = buckets(a, "p") if isinstance(a, dict) else None
        if pols is None:
            return None
        name = label(a.get("key", ""))
        for p in pols:
            results = buckets(p, "r") if isinstance(p, dict) else None
            policy = label(p.get("key", "")) if isinstance(p, dict) else ""
            if results is None or not policy:
                return None
            n = {"passed": 0, "failed": 0, "invalid": 0}
            for r in results:
                c = count(r.get("doc_count")) if isinstance(r, dict) else None
                result = str(r.get("key", "")).lower() if isinstance(r, dict) else ""
                if c is None or result not in ("passed", "failed", "not applicable", "not run"):
                    return None
                n[result if result in n else "invalid"] += c
            if name in known:  # an agent removed since its scan is left out
                out.append((name, policy, n["passed"], n["failed"], n["invalid"]))
    return out

# SCA on 4.x: a list of {"id", "policy", "pass", "fail", "invalid", "score", "end"}.
# Unreadable when the list is not a list, or any row is not the shape: a
# half-read table must not look like a lower score.
rows = load("sca")
good = isinstance(rows, list) and ok["agents"]
sca = []
for row in rows if isinstance(rows, list) else []:
    if not isinstance(row, dict):
        good = False
        break
    fields = [count(row.get(k)) for k in ("pass", "fail", "invalid", "end")]
    score = row.get("score")
    policy = label(row.get("policy", ""))
    if None in fields or not policy or not (isinstance(score, int) and 0 <= score <= 100):
        good = False
        break
    name = names.get(str(row.get("id")))
    if name:  # 000, and an agent removed since its scan, are left out
        sca.append((name, policy, *fields, score))
ok["sca"] = int(bool(good))
if WAZUH5:
    sca5_rows = sca5() if ok["agents"] else None
    ok["sca"] = int(sca5_rows is not None)
    sca = []
    for name, policy, passed, failed, invalid in sorted(sca5_rows or []):
        lab = f'agent="{name}",policy="{policy}"'
        # No check passed or failed is no score, not a score of 0: an agent
        # mid-first-scan must not read as a regression.
        if passed + failed:
            lines.append(f"homelab_wazuh_sca_score_ratio{{{lab}}} {passed * 100 // (passed + failed) / 100}")
        for result, n in (("pass", passed), ("fail", failed), ("invalid", invalid)):
            lines.append(f'homelab_wazuh_sca_checks{{{lab},result="{result}"}} {n}')
# homelab_wazuh_sca_checks and homelab_wazuh_sca_scan_end_timestamp_seconds
# are informational: no rule reads them, so nothing notices an agent whose SCA
# stopped scanning, and its last score stands (audit 2026-12-21, F0703).
if ok["sca"]:
    for name, policy, passed, failed, invalid, end, score in sorted(sca):
        lab = f'agent="{name}",policy="{policy}"'
        lines.append(f"homelab_wazuh_sca_score_ratio{{{lab}}} {score / 100}")
        for result, n in (("pass", passed), ("fail", failed), ("invalid", invalid)):
            lines.append(f'homelab_wazuh_sca_checks{{{lab},result="{result}"}} {n}')
        lines.append(f"homelab_wazuh_sca_scan_end_timestamp_seconds{{{lab}}} {end}")

# Vulnerabilities: the indexer's aggregation, by agent then severity. Every
# known severity is written for every agent it lists, zeros included, so that
# a count falling to nothing is a 0 and not a series that stops.
v = load("vulns")
try:
    buckets = v["aggregations"]["a"]["buckets"]
    good = isinstance(buckets, list) and v["aggregations"]["a"].get("sum_other_doc_count", 0) == 0
except (TypeError, KeyError):
    buckets, good = [], False
vulns = {}
for b in buckets if good else []:
    try:
        name = label(b["key"])
        per = {label(s["key"]): count(s["doc_count"]) for s in b["s"]["buckets"]}
    except (TypeError, KeyError):
        good = False
        break
    if not name or None in per.values():
        good = False
        break
    vulns[name] = per
ok["vulnerabilities"] = int(bool(good))
if ok["vulnerabilities"]:
    for name in sorted(vulns):
        for sev in SEVERITIES:
            lines.append(f'homelab_wazuh_vulnerabilities{{agent="{name}",cve_severity="{sev}"}} {vulns[name].get(sev, 0)}')

for source in ("agents", "sca", "vulnerabilities"):
    lines.append(f'homelab_wazuh_posture_source_ok{{source="{source}"}} {ok[source]}')

print("# Wazuh SCA scores and vulnerability counts, by scripts/collect-wazuh-posture-state.sh.")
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

  # The shapes read on odin on 2026-11-30, trimmed.
  agents='{"error":0,"data":[{"id":"000","name":"wazuh.manager","ip":"127.0.0.1","status":"Active"},{"id":"001","name":"titan","ip":"any","status":"Active"},{"id":"008","name":"Siren","ip":"any","status":"Disconnected"}]}'
  put agents 0 "${agents}"
  put sca 0 '[{"id":"000","policy":"cis_amazon_linux_2023","pass":50,"fail":46,"invalid":87,"score":52,"end":1796015365},{"id":"001","policy":"cis_win2025","pass":103,"fail":295,"invalid":0,"score":25,"end":1796044443},{"id":"008","policy":"cis_win11_enterprise","pass":122,"fail":350,"invalid":10,"score":25,"end":1795995287},{"id":"099","policy":"cis_win2025","pass":1,"fail":1,"invalid":0,"score":50,"end":1}]'
  put vulns 0 '{"hits":{"total":{"value":3066}},"aggregations":{"a":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"titan","doc_count":3066,"s":{"buckets":[{"key":"High","doc_count":2220},{"key":"Medium","doc_count":731},{"key":"Critical","doc_count":110},{"key":"Low","doc_count":5}]}},{"key":"siren","doc_count":2,"s":{"buckets":[{"key":"High","doc_count":1},{"key":"Medium","doc_count":1}]}}]}}}'
  out="$(render "${WORK_DIR}")"

  has "an agent's SCA score, as a ratio" 'homelab_wazuh_sca_score_ratio{agent="titan",policy="cis_win2025"} 0.25'
  has "its failed checks" 'homelab_wazuh_sca_checks{agent="titan",policy="cis_win2025",result="fail"} 295'
  has "its passed checks" 'homelab_wazuh_sca_checks{agent="titan",policy="cis_win2025",result="pass"} 103'
  has "its invalid checks, zero included" 'homelab_wazuh_sca_checks{agent="titan",policy="cis_win2025",result="invalid"} 0'
  has "when the scan ended" 'homelab_wazuh_sca_scan_end_timestamp_seconds{agent="titan",policy="cis_win2025"} 1796044443'
  has "a disconnected agent's last score is still its score" 'homelab_wazuh_sca_score_ratio{agent="siren",policy="cis_win11_enterprise"} 0.25'
  lacks "the manager's own container is not an agent" 'cis_amazon_linux_2023'
  lacks "an agent removed since its scan is left out" 'policy="cis_win2025"} 0.5'
  has "critical vulnerabilities by agent" 'homelab_wazuh_vulnerabilities{agent="titan",cve_severity="critical"} 110'
  has "high" 'homelab_wazuh_vulnerabilities{agent="titan",cve_severity="high"} 2220'
  has "a severity the agent has none of is a 0" 'homelab_wazuh_vulnerabilities{agent="siren",cve_severity="critical"} 0'
  for s in agents sca vulnerabilities; do has "${s} read" "homelab_wazuh_posture_source_ok{source=\"${s}\"} 1"; done

  # A 5.0 manager with no sca_scan_info, an indexer that refused the query,
  # and an aggregation that ran out of buckets.
  put sca 1 "sqlite3.OperationalError: no such table: sca_scan_info"
  put vulns 0 '{"error":{"type":"security_exception","reason":"unauthorized"},"status":401}'
  out="$(render "${WORK_DIR}")"
  has "a failed SCA read is a 0, not silence" 'homelab_wazuh_posture_source_ok{source="sca"} 0'
  has "an indexer error is a 0" 'homelab_wazuh_posture_source_ok{source="vulnerabilities"} 0'
  lacks "and no score is made up" 'homelab_wazuh_sca_score_ratio'
  lacks "and no count either" 'homelab_wazuh_vulnerabilities{'
  put vulns 0 '{"aggregations":{"a":{"sum_other_doc_count":4,"buckets":[{"key":"titan","s":{"buckets":[{"key":"High","doc_count":1}]}}]}}}'
  out="$(render "${WORK_DIR}")"
  has "agents past the bucket limit make the counts unreadable" 'homelab_wazuh_posture_source_ok{source="vulnerabilities"} 0'

  # A half-shaped SCA row must not read as a lower score.
  put sca 0 '[{"id":"001","policy":"cis_win2025","pass":103,"fail":295,"invalid":0,"score":25,"end":1},{"id":"001","policy":"cis_win2025","pass":"103","fail":295,"invalid":0,"score":25,"end":1}]'
  out="$(render "${WORK_DIR}")"
  has "a row with a string for a number makes SCA unreadable" 'homelab_wazuh_posture_source_ok{source="sca"} 0'
  lacks "and the good row beside it is not written alone" 'homelab_wazuh_sca_score_ratio'
  put sca 0 '[{"id":"001","policy":"cis_win2025","pass":1,"fail":1,"invalid":0,"score":101,"end":1}]'
  out="$(render "${WORK_DIR}")"
  has "a score over 100 makes SCA unreadable" 'homelab_wazuh_posture_source_ok{source="sca"} 0'

  # Without the agent list there are no names to put the scores under.
  put agents 0 'not json'
  put sca 0 '[{"id":"001","policy":"cis_win2025","pass":1,"fail":1,"invalid":0,"score":50,"end":1}]'
  out="$(render "${WORK_DIR}")"
  has "an unreadable agent list is a 0" 'homelab_wazuh_posture_source_ok{source="agents"} 0'
  has "and takes SCA with it" 'homelab_wazuh_posture_source_ok{source="sca"} 0'
  put agents 0 "${agents}"
  out="$(MAX_BYTES=5 render "${WORK_DIR}")"
  has "an answer over the byte cap is a 0" 'homelab_wazuh_posture_source_ok{source="agents"} 0'

  # Wazuh 5.0 (ADR-0219): wazuh-db's agent list and the indexer's
  # aggregations, in the shapes a 5.0.0 indexer answered on 2026-12-17.
  rm -f "${WORK_DIR}"/*.out "${WORK_DIR}"/*.rc
  : > "${WORK_DIR}/wazuh5"
  put agents 0 '[{"id":0,"name":"wazuh.manager","status":"active"},{"id":1,"name":"Titan","status":"active"},{"id":8,"name":"siren","status":"disconnected"}]'
  sca5='{"aggregations":{"a":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"Titan","doc_count":11,"p":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"cis_win2025","doc_count":11,"r":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"Failed","doc_count":5},{"key":"Passed","doc_count":3},{"key":"Not applicable","doc_count":2},{"key":"Not run","doc_count":1}]}}]}},{"key":"siren","doc_count":1,"p":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"cis_win11_enterprise","doc_count":1,"r":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"Not run","doc_count":1}]}}]}}]}}}'
  put sca 0 "${sca5}"
  put vulns 0 '{"aggregations":{"a":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"Titan","doc_count":4,"s":{"doc_count_error_upper_bound":0,"sum_other_doc_count":0,"buckets":[{"key":"High","doc_count":2},{"key":"Critical","doc_count":1},{"key":"Medium","doc_count":1}]}}]}}}'
  out="$(render "${WORK_DIR}")"
  for s in agents sca vulnerabilities; do has "5.0: ${s} read" "homelab_wazuh_posture_source_ok{source=\"${s}\"} 1"; done
  has "5.0: the score is passed over passed and failed, as 4.x made it" 'homelab_wazuh_sca_score_ratio{agent="titan",policy="cis_win2025"} 0.37'
  has "5.0: failed checks" 'homelab_wazuh_sca_checks{agent="titan",policy="cis_win2025",result="fail"} 5'
  has "5.0: Not applicable and Not run are 4.x's invalid" 'homelab_wazuh_sca_checks{agent="titan",policy="cis_win2025",result="invalid"} 3'
  lacks "5.0: an agent with no check passed or failed has no score yet" 'score_ratio{agent="siren"'
  has "5.0: but its checks are still counted" 'homelab_wazuh_sca_checks{agent="siren",policy="cis_win11_enterprise",result="invalid"} 1'
  lacks "5.0: no scan end time, which 5.0 does not keep" 'sca_scan_end_timestamp_seconds'
  has "5.0: vulnerabilities by agent, as before" 'homelab_wazuh_vulnerabilities{agent="titan",cve_severity="critical"} 1'
  has "5.0: a severity with none is a 0" 'homelab_wazuh_vulnerabilities{agent="titan",cve_severity="low"} 0'
  put sca 0 "${sca5/Not run/Skipped}"
  out="$(render "${WORK_DIR}")"
  has "5.0: a result this does not know makes SCA unreadable" 'homelab_wazuh_posture_source_ok{source="sca"} 0'
  lacks "5.0: and writes no score" 'homelab_wazuh_sca_score_ratio'
  put sca 0 "${sca5/\"sum_other_doc_count\":0,\"buckets\":[{\"key\":\"cis_win2025\"/\"sum_other_doc_count\":3,\"buckets\":[{\"key\":\"cis_win2025\"}"
  out="$(render "${WORK_DIR}")"
  has "5.0: policies past the bucket limit make SCA unreadable" 'homelab_wazuh_posture_source_ok{source="sca"} 0'
  put sca 0 "${sca5}"
  put agents 0 '{"error":0,"data":[]}'
  out="$(render "${WORK_DIR}")"
  has "5.0: a 4.x-shaped agent list is a 0" 'homelab_wazuh_posture_source_ok{source="agents"} 0'
  has "5.0: and takes SCA with it" 'homelab_wazuh_posture_source_ok{source="sca"} 0'
  exit $fail
fi

PRINT_ONLY=0
[[ "${1:-}" == "--print" ]] && PRINT_ONLY=1

command -v docker >/dev/null 2>&1 || die "no docker on this host."
command -v python3 >/dev/null 2>&1 || die "no python3 to parse the manager's answers."

# A manager that is not running writes nothing, for the manager collector's
# reason: every source would be a false 0. WazuhPostureStateStale says the
# file stopped moving.
[[ "$(docker inspect --format '{{.State.Running}}' "${CONTAINER}" 2>/dev/null)" == "true" ]] \
  || die "${CONTAINER} is not running; nothing written."

write_prom() {
  [[ -d "${TEXTFILE_DIR}" ]] || die "no ${TEXTFILE_DIR}"
  local tmp="${PROM}.$$"
  printf '%s\n' "$out" > "${tmp}" || { rm -f "${tmp}"; die "could not write ${tmp}"; }
  chmod 0644 "${tmp}"
  mv -f "${tmp}" "${PROM}"
  printf 'wazuh-posture-state %s\n' "$(grep -o 'source="[a-z]*"} [01]' <<<"$out" | tr '\n' ' ')"
}

# Under set -e a failed read would end the run and write nothing, which reads
# as WazuhPostureStateStale rather than the source that failed. `|| rc=` keeps
# it going, with the command's own status.
grab() {
  local rc=0
  timeout -k 5 "${EXEC_TIMEOUT}" docker exec -i "${CONTAINER}" "${@:2}" 2>/dev/null \
    | head -c "$((MAX_BYTES + 1))" > "${WORK_DIR}/$1.out" || rc="${PIPESTATUS[0]}"
  printf '%s' "${rc}" > "${WORK_DIR}/$1.rc"
}

# Wazuh 5.0 (ADR-0219), told by wazuh-db's HTTP socket: agent_control and the
# per-agent databases are gone, SCA and vulnerabilities both live in the
# indexer, and the manager keeps its indexer credential in a keystore no shell
# can read. So the two counts are asked of the indexer from inside its own
# container, as its admin certificate, the way scripts/wazuh5_ruleset.py does:
# no password exists to leak, and the certificate never leaves the container.
WDB=/var/wazuh-manager/queue/sockets/wdb-http.sock
if docker exec "${CONTAINER}" test -S "${WDB}" 2>/dev/null; then
  INDEXER_CONTAINER="${INDEXER_CONTAINER:-soc-wazuh-indexer}"
  : > "${WORK_DIR}/wazuh5"
  grab agents curl -sf --max-time 30 --unix-socket "${WDB}" http://localhost/v1/agents/all
  certs=/usr/share/wazuh-indexer/config/certs
  # search INDEX QUERY — an aggregation, run in the indexer's container.
  search() {
    timeout -k 5 "${EXEC_TIMEOUT}" docker exec -i "${INDEXER_CONTAINER}" curl -sS --fail --max-time 30 \
      --cacert "${certs}/root-ca.pem" --cert "${certs}/admin.pem" --key "${certs}/admin-key.pem" \
      --resolve wazuh.indexer:9200:127.0.0.1 -H "Content-Type: application/json" \
      "https://wazuh.indexer:9200/$1/_search?filter_path=aggregations" -d "$2" 2>/dev/null
  }
  grab_search() {
    local rc=0
    search "$2" "$3" | head -c "$((MAX_BYTES + 1))" > "${WORK_DIR}/$1.out" || rc="${PIPESTATUS[0]}"
    printf '%s' "${rc}" > "${WORK_DIR}/$1.rc"
  }
  grab_search sca 'wazuh-states-sca-*' \
    '{"size":0,"aggs":{"a":{"terms":{"field":"wazuh.agent.name","size":500},"aggs":{"p":{"terms":{"field":"policy.id","size":50},"aggs":{"r":{"terms":{"field":"check.result","size":10}}}}}}}}'
  grab_search vulns 'wazuh-states-vulnerabilities-*' \
    '{"size":0,"aggs":{"a":{"terms":{"field":"wazuh.agent.name","size":500},"aggs":{"s":{"terms":{"field":"vulnerability.severity","size":10}}}}}}'
  out="$(render "${WORK_DIR}")" || die "could not render the manager's answers."
  if ((PRINT_ONLY)); then printf '%s\n' "$out"; exit 0; fi
  write_prom
  exit 0
fi

grab agents /var/ossec/bin/agent_control -l -j

# The manager's own Python, read-only, every agent database. A table that is
# not there fails the read, which is the 0 this is meant to produce.
grab sca /var/ossec/framework/python/bin/python3 -c '
import glob, json, sqlite3
out = []
for f in sorted(glob.glob("/var/ossec/queue/db/[0-9][0-9][0-9].db")):
    db = sqlite3.connect("file:" + f + "?mode=ro", uri=True)
    for p, ok, bad, inv, score, end in db.execute(
            "SELECT policy_id, pass, fail, invalid, score, end_scan FROM sca_scan_info"):
        out.append({"id": f[-6:-3], "policy": p, "pass": ok, "fail": bad,
                    "invalid": inv, "score": score, "end": end})
print(json.dumps(out))
'

# The credential is expanded by the container's shell, from the container's
# environment, and handed to curl on stdin. Single quotes keep this host's
# shell from expanding it, and printf is a builtin, so it is on no command line.
# shellcheck disable=SC2016  # expanded inside the container, on purpose
grab vulns sh -c '
printf "user = \"%s:%s\"\n" "$INDEXER_USERNAME" "$INDEXER_PASSWORD" |
  curl -sS --fail -K - --max-time 30 --cacert /etc/ssl/root-ca.pem \
    -H "Content-Type: application/json" \
    "https://wazuh.indexer:9200/wazuh-states-vulnerabilities-*/_search?filter_path=aggregations" \
    -d "{\"size\":0,\"aggs\":{\"a\":{\"terms\":{\"field\":\"agent.name\",\"size\":500},\"aggs\":{\"s\":{\"terms\":{\"field\":\"vulnerability.severity\",\"size\":10}}}}}}"
'

out="$(render "${WORK_DIR}")" || die "could not render the manager's answers."
if ((PRINT_ONLY)); then printf '%s\n' "$out"; exit 0; fi
write_prom
