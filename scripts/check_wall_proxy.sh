#!/usr/bin/env bash
#
# Prove the proxies of the office wall and of the kingdom map forward their
# fixed questions and nothing else, in the pinned Caddy, against a stand-in upstream that echoes what it got.
#
# WHY. The wall page and heimdall hold no credential (ADR-0119): trinity's
# Caddy adds the estate's Prometheus reader token and Home Assistant's `wall`
# token on the way out. HA has no per-entity permission, so that token can read
# every entity and call services. What keeps the page to its handful of
# entities, read-only, is the allowlist in stacks/sensitive/Caddyfile: one
# `handle` per question, a rewrite to one fixed query or one entity, a method
# gate ahead of them, and a 404 for anything else under /api/. That was
# measured by hand on 2026-11-17 and never again; a handle added in a hurry,
# a gate moved below the handles, or a wildcard would widen it silently.
#
# The kingdom map (ADR-0235) is the same arrangement on a second name, with no
# Home Assistant half, so it is held to the same check, one site at a time.
#
# HOW. The site block and the two snippets are lifted out of the real
# Caddyfile, and only what cannot run here is changed: the site answers on
# :8080 without TLS, each snippet's upstream becomes the stand-in (plain
# HTTP, no trust pool), and the two tokens become placeholders. Every handle,
# rewrite, gate and header rule runs as written. The stand-in answers with the
# method, the URI, the Authorization header and the Cookie header it received.
#
# WHAT IT CHECKS, all derived from the files, so a new question needs no edit
# here:
#   - each /api/q/NAME sends GET /api/v1/query with exactly the query the
#     `#   <query>` comment above its handle states, whatever query string the
#     client sent, so the comment and the encoding cannot drift apart;
#   - each /api/ha/NAME sends GET /api/states/<entity> with no query string;
#   - each /api/am/NAME sends GET of exactly the Alertmanager path and query
#     string the `#   GET <path>` comment above its handle states (ADR-0202);
#   - each adds its own token and drops the client's Cookie;
#   - POST and DELETE get 405 and never reach the upstream;
#   - /api/v1/query, /api/v1/alerts, /api/states/..., a name that is not
#     listed and a path below a listed one all get 404;
#   - the questions the page's script asks (wall.js, kingdom.js) are exactly
#     the handles, both ways, for all three kinds;
#   - a handle for one named file outside /api/, and the kingdom's folder that
#     the wall borrows its map from (ADR-0244), only serve files.
#
# First, and without Docker, it runs scripts/test_kingdom.mjs: what the map
# says in each kind of outage.
#
# Both images are compose.yaml's (scripts/image-for.sh); only the wall's Caddy
# is published, on loopback, for this script to ask. Skips are recorded on
# check_glance_config.sh's contract.
#
# Usage: scripts/check_wall_proxy.sh [--skips-file PATH]
#        scripts/check_wall_proxy.sh --self-test
#
# --self-test runs the real files, then copies each broken one way: a rewrite
# that no longer matches its comment (a query's, and Alertmanager's), the
# method gate removed, a catch-all
# /api/ha/* handle, a handle on a named matcher, a question wall.js asks with
# no handle, handles wall.js no longer polls, the kingdom's folder made to
# proxy, and a handle_path nobody listed. Then the kingdom map's: a
# question with no handle, a handle never asked, and a named file handle that
# proxies. The real runs must pass and each copy must fail.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SKIPS_FILE=""
SELF_TEST=0
while (($#)); do
  case "$1" in
    --skips-file) SKIPS_FILE="${2:?--skips-file needs a path}"; shift ;;
    --self-test) SELF_TEST=1 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
  shift
done

pass() { printf '\033[0;32m  PASS\033[0m %s\n' "$*"; }
fail() { printf '\033[0;31m  FAIL\033[0m %s\n' "$*"; }

STACK_DIR="${REPO_ROOT}/stacks/sensitive"
CADDYFILE="${STACK_DIR}/Caddyfile"
WALL_JS="${STACK_DIR}/wall/wall.js"
KINGDOM_JS="${STACK_DIR}/kingdom/kingdom.js"

if ! ((SELF_TEST)); then
  if ! command -v node >/dev/null 2>&1; then
    msg="sensitive: no node — the kingdom map's states not tested"
    printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
    [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  elif node "${REPO_ROOT}/scripts/test_kingdom.mjs"; then
    pass "sensitive: the kingdom map says what it should in every outage tried"
  else
    fail "sensitive: the kingdom map would say something wrong — see above"
    exit 1
  fi
fi

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  if ((SELF_TEST)); then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_wall_proxy.sh --self-test: no docker daemon"
    exit 0
  fi
  msg="sensitive: no docker daemon — the wall's and the kingdom map's proxy allowlists not run"
  printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  exit 0
fi

caddy_image="$(COMPOSE_FILE="${STACK_DIR}/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" caddy)"

work="$(mktemp -d)"
RUNS=()
cleanup() {
  local net
  for net in "${RUNS[@]}"; do
    docker rm -f "${net}-wall" "${net}-upstream" >/dev/null 2>&1 || true
    docker network rm "${net}" >/dev/null 2>&1 || true
  done
  rm -rf "${work}"
}
trap cleanup EXIT

# build SITE CADDYFILE PAGE_JS OUT: OUT/wall.Caddyfile (the site under test),
# OUT/upstream.Caddyfile (the echo) and OUT/spec.json for `judge`.
build() {
  python3 - "$@" <<'PY'
import json, pathlib, re, sys, urllib.parse

name = sys.argv[1]
caddyfile, page_js, out = map(pathlib.Path, sys.argv[2:5])
script = page_js.name
text = caddyfile.read_text(encoding="utf-8")
problems = []

def block(start):
    """The block that begins at the line matching `start`, through its closing brace."""
    m = re.search(start, text, re.M)
    if not m:
        problems.append(f"no {start!r} in {caddyfile.name}")
        return ""
    depth, i = 0, m.start()
    for j in range(m.start(), len(text)):
        if text[j] == "{":
            depth += 1
        elif text[j] == "}":
            depth -= 1
            if depth == 0:
                return text[i : j + 1]
    problems.append(f"{start!r} never closes")
    return ""

prom = block(r"^\(wall_prometheus\) \{")
ha = block(r"^\(wall_ha\) \{")
site = block(rf"^{name}\.matrix\.elysium \{{")

# Only what cannot run here changes. Anything else that differs from these
# shapes is a change this check has not seen, and it says so.
prom_t = re.sub(r"reverse_proxy https://[^ ]+ \{", "reverse_proxy http://upstream:9000 {", prom)
prom_t = re.sub(r"\n\t\ttransport http \{\n\t\t\ttls_trust_pool [^\n]*\n\t\t\}", "", prom_t)
ha_t = re.sub(r"reverse_proxy [a-z0-9.-]+:8123 \{", "reverse_proxy http://upstream:9001 {", ha)
for snippet, before, after in (("wall_prometheus", prom, prom_t), ("wall_ha", ha, ha_t)):
    if before == after:
        problems.append(f"({snippet}): its upstream is not the shape this check rewrites")
prom_t = prom_t.replace("{$GLANCE_PROMETHEUS_TOKEN}", "prom-token")
ha_t = ha_t.replace("{$WALL_HA_TOKEN}", "ha-token")
site_t = site.replace(f"{name}.matrix.elysium {{", ":8080 {", 1)
(out / "wall.Caddyfile").write_text(
    "{\n\tadmin off\n\tauto_https off\n}\n" + prom_t + "\n" + ha_t + "\n" + site_t + "\n", encoding="utf-8"
)
echo = 'respond "{http.request.method} {http.request.uri} auth={http.request.header.Authorization} cookie={http.request.header.Cookie}" 200'
(out / "upstream.Caddyfile").write_text(
    "{\n\tadmin off\n\tauto_https off\n}\n"
    f":9000 {{\n\t{echo.replace('respond \"', 'respond \"prom ')}\n}}\n"
    f":9001 {{\n\t{echo.replace('respond \"', 'respond \"ha ')}\n}}\n"
    ":9002 {\n\trespond /ready 200\n}\n",
    encoding="utf-8",
)

# The handles, each with what it says it asks.
questions, entities, alerts, others = {}, {}, {}, []
lines = site.splitlines()
for i, line in enumerate(lines):
    if not re.match(r"\s*handle(_path|_errors)?\b", line):
        continue
    m = re.match(r"\s*handle (/api/\S*) \{", line)
    if not m:
        # Only one other shape is understood: the page's own `handle {`.
        # Anything else (a named matcher, a path outside /api/) could reach
        # an upstream with a token and never be asked about, so it fails.
        # Or one named file, or the kingdom's folder (ADR-0244), whose body can
        # only serve files.
        body = []
        for inner in lines[i + 1 :]:
            if inner.strip() == "}":
                break
            body.append(inner.strip())
        static = re.fullmatch(r"\s*handle( /[a-z-]+\.json|_path /kingdom/\*) \{", line) and all(
            re.fullmatch(r"header Cache-Control no-cache|root \* /srv/[a-z]+|file_server", b) for b in body
        )
        if not static and not re.fullmatch(r"\s*handle \{", line):
            problems.append(f"`{line.strip()}`: a handle this check cannot inventory; name its path")
        continue
    path = m.group(1)
    body = "\n".join(lines[i : i + 6])
    if path.startswith("/api/q/") and re.fullmatch(r"/api/q/[a-z0-9_]+", path):
        documented, k = [], i - 1
        while k >= 0 and re.match(r"\s*#   \S", lines[k]):
            documented.insert(0, lines[k].strip()[1:].strip())
            k -= 1
        if not documented:
            problems.append(f"{path}: no `#   <query>` comment above its handle")
        questions[path.rsplit("/", 1)[1]] = " ".join(documented)
    elif path.startswith("/api/ha/") and re.fullmatch(r"/api/ha/[a-z0-9_]+", path):
        r = re.search(r"rewrite \* /api/states/([a-z_]+\.[a-z0-9_]+)\?\s*\n", body)
        if not r:
            problems.append(f"{path}: not a rewrite to one /api/states/<entity>? ending in `?`")
            continue
        entities[path.rsplit("/", 1)[1]] = r.group(1)
    elif path.startswith("/api/am/") and re.fullmatch(r"/api/am/[a-z0-9_]+", path):
        documented, k = [], i - 1
        while k >= 0 and re.match(r"\s*#   \S", lines[k]):
            documented.insert(0, lines[k].strip()[1:].strip())
            k -= 1
        said = " ".join(documented)
        if not said.startswith("GET /alertmanager/api/v2/"):
            problems.append(f"{path}: no `#   GET /alertmanager/api/v2/...` comment above its handle")
            continue
        alerts[path.rsplit("/", 1)[1]] = said[len("GET "):]
    elif path == "/api/*":
        continue
    else:
        others.append(path)
for path in others:
    problems.append(f"{path}: a handle under /api/ that is not /api/q/NAME, /api/ha/NAME or /api/am/NAME")
# Every way to an upstream is one of the inventoried handles: as many imports
# of each snippet as there are handles of its kind, and no reverse_proxy of the
# site's own.
for snippet, count in (("wall_prometheus", len(questions) + len(alerts)), ("wall_ha", len(entities))):
    seen = len(re.findall(rf"^\s*import {snippet}\s*$", site, re.M))
    if seen != count:
        problems.append(f"{seen} imports of ({snippet}), but {count} handles that should hold one each")
if re.search(r"^\s*reverse_proxy\b", site, re.M):
    problems.append("the site block has a reverse_proxy of its own, outside the two snippets")

# What the page asks: the names in QUESTIONS, HA and AM, the three lists poll() maps
# over, resolved through the lists they spread. A site with no Home Assistant
# handle and no HA list has no third one. Only the shapes wall.js uses
# are understood: a string, `...LIST`, and `...PAIRS.map((x) => x[0])`. Any
# other element fails rather than being read past.
js = page_js.read_text(encoding="utf-8")
has_ha = bool(entities) or bool(re.search(r"const HA\b", js))
if (not re.search(r"QUESTIONS\.map\(ask\)", js) or (has_ha and not re.search(r"HA\.map\(askHa\)", js))
        or not re.search(r"AM\.map\(askAm\)", js)):
    problems.append(f"{script}: poll() no longer maps QUESTIONS, HA and AM; this check cannot tell what it asks")
def elements(name):
    m = re.search(rf"const {name} = \[(.*?)\];", js, re.S)
    if not m:
        problems.append(f"{script}: no `const {name} = [...]` this check can read")
        return []
    body, out, depth, cur = m.group(1), [], 0, ""
    for ch in body:
        if ch in "[(":
            depth += 1
        elif ch in "])":
            depth -= 1
        if ch == "," and depth == 0:
            out.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        out.append(cur.strip())
    return out
def resolve(name, seen=()):
    names = set()
    if name in seen:
        problems.append(f"{script}: {name} refers to itself")
        return names
    for el in elements(name):
        if m := re.fullmatch(r'"([a-z0-9_]+)"', el):
            names.add(m.group(1))
        elif m := re.fullmatch(r"\.\.\.([A-Z_]+)", el):
            names |= resolve(m.group(1), seen + (name,))
        elif m := re.fullmatch(r"\.\.\.([A-Z_]+)\.map\(\((\w+)\) => \2\[0\]\)", el):
            pairs = elements(m.group(1))
            for pair in pairs:
                p = re.fullmatch(r'\["([a-z0-9_]+)",.*\]', pair, re.S)
                if p:
                    names.add(p.group(1))
                else:
                    problems.append(f"{script}: {m.group(1)} holds {pair[:40]!r}, not a [name, label] pair")
        else:
            problems.append(f"{script}: {name} holds {el[:40]!r}, which this check cannot read")
    return names
asked_q = resolve("QUESTIONS")
asked_ha = resolve("HA") if has_ha else set()
asked_am = resolve("AM")
for n in sorted(asked_q - questions.keys()):
    problems.append(f"{script} asks /api/q/{n}, which has no handle")
for n in sorted(questions.keys() - asked_q):
    problems.append(f"/api/q/{n} has a handle {script} never asks")
for n in sorted(asked_ha - entities.keys()):
    problems.append(f"{script} asks /api/ha/{n}, which has no handle")
for n in sorted(entities.keys() - asked_ha):
    problems.append(f"/api/ha/{n} has a handle {script} never asks")
for n in sorted(asked_am - alerts.keys()):
    problems.append(f"{script} asks /api/am/{n}, which has no handle")
for n in sorted(alerts.keys() - asked_am):
    problems.append(f"/api/am/{n} has a handle {script} never asks")

(out / "spec.json").write_text(
    json.dumps({"questions": questions, "entities": entities, "alerts": alerts, "problems": problems}),
    encoding="utf-8"
)
PY
}

# judge OUT PORT: ask the running proxy, and read what reached upstream.
judge() {
  python3 - "$@" <<'PY'
import json, pathlib, re, sys, time, urllib.error, urllib.parse, urllib.request

out, port = pathlib.Path(sys.argv[1]), sys.argv[2]
spec = json.loads((out / "spec.json").read_text(encoding="utf-8"))
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
base = f"http://127.0.0.1:{port}"
squash = lambda s: re.sub(r"\s+", " ", s).strip()

def ask(path, method="GET"):
    req = urllib.request.Request(base + path, method=method, headers={"Cookie": "session=client"})
    if method == "POST":
        req.data = b"query=up"
    try:
        with opener.open(req, timeout=10) as r:
            return r.status, r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode("utf-8", "replace")

deadline = time.time() + 30
while True:
    try:
        ask("/api/none")
        break
    except Exception:
        if time.time() > deadline:
            print("\033[0;31m  FAIL\033[0m the site's Caddy did not answer within 30 s")
            sys.exit(1)
        time.sleep(0.5)

failed = bool(spec["problems"])
for p in spec["problems"]:
    print(f"\033[0;31m  FAIL\033[0m {p}")

def result(label, why):
    global failed
    if why:
        failed = True
        print(f"\033[0;31m  FAIL\033[0m {label}: {why}")
    else:
        print(f"\033[0;32m  PASS\033[0m {label}")

def echo(body):
    m = re.fullmatch(r"(prom|ha) (\S+) (\S+) auth=(.*) cookie=(.*)", body.strip())
    return m.groups() if m else None

for name, documented in sorted(spec["questions"].items()):
    status, body = ask(f"/api/q/{name}?query=up&time=0")
    e = echo(body)
    why = ""
    if status != 200 or not e:
        why = f"answered {status}: {body[:80]!r}"
    else:
        who, method, uri, auth, cookie = e
        u = urllib.parse.urlsplit(uri)
        params = urllib.parse.parse_qs(u.query, keep_blank_values=True)
        if who != "prom" or method != "GET" or u.path != "/api/v1/query":
            why = f"reached {who} as {method} {u.path}"
        elif set(params) != {"query"} or len(params["query"]) != 1:
            why = f"carried {sorted(params)}, not the one query"
        elif squash(params["query"][0]) != squash(documented):
            why = f"asks {params['query'][0]!r}, but its comment says {documented!r}"
        elif auth != "Bearer prom-token" or cookie:
            why = f"auth {auth!r}, cookie {cookie!r}"
    result(f"/api/q/{name} asks only its own query", why)

for name, entity in sorted(spec["entities"].items()):
    status, body = ask(f"/api/ha/{name}?entity_id=lock.front")
    e = echo(body)
    why = ""
    if status != 200 or not e:
        why = f"answered {status}: {body[:80]!r}"
    else:
        who, method, uri, auth, cookie = e
        if (who, method, uri) != ("ha", "GET", f"/api/states/{entity}"):
            why = f"reached {who} as {method} {uri}"
        elif auth != "Bearer ha-token" or cookie:
            why = f"auth {auth!r}, cookie {cookie!r}"
    result(f"/api/ha/{name} reads only {entity}", why)

for name, documented in sorted(spec["alerts"].items()):
    status, body = ask(f"/api/am/{name}?filter=alertname%3D%22x%22&silenced=true")
    e = echo(body)
    why = ""
    if status != 200 or not e:
        why = f"answered {status}: {body[:80]!r}"
    else:
        who, method, uri, auth, cookie = e
        got, want = urllib.parse.urlsplit(uri), urllib.parse.urlsplit(documented)
        if who != "prom" or method != "GET" or got.path != want.path:
            why = f"reached {who} as {method} {got.path}"
        elif (urllib.parse.parse_qs(got.query, keep_blank_values=True)
              != urllib.parse.parse_qs(want.query, keep_blank_values=True)):
            why = f"carried {got.query!r}, but its comment says {want.query!r}"
        elif auth != "Bearer prom-token" or cookie:
            why = f"auth {auth!r}, cookie {cookie!r}"
    result(f"/api/am/{name} asks only {documented}", why)

any_q = next(iter(sorted(spec["questions"])), "alerts")
any_ha = next(iter(sorted(spec["entities"])), "weather")
for method in ("POST", "DELETE"):
    for path in (f"/api/q/{any_q}", f"/api/ha/{any_ha}"):
        status, body = ask(path, method)
        why = "" if status == 405 and not echo(body) else f"answered {status}: {body[:80]!r}"
        result(f"{method} {path} is refused before any upstream", why)

for path in ("/api/v1/query?query=up", "/api/v1/alerts", "/api/states/lock.front_door",
             "/api/ha/not_listed", f"/api/ha/{any_ha}/extra", f"/api/q/{any_q}/extra",
             "/api/services/lock/unlock", "/api/am/silences", "/alertmanager/api/v2/silences"):
    status, body = ask(path)
    why = "" if status == 404 and not echo(body) else f"answered {status}: {body[:80]!r}"
    result(f"GET {path} is 404", why)

sys.exit(1 if failed else 0)
PY
}

# run SITE CADDYFILE PAGE_JS: build, start the stand-in and the site's Caddy, judge.
run() {
  local out="${work}/run-$RANDOM" net="homelab-wall-proxy-$$-$RANDOM" port tries=0 rc=0
  mkdir -p "${out}"
  build "$1" "$2" "$3" "${out}"
  RUNS+=("${net}")
  docker network create "${net}" >/dev/null
  # Backslash-continued for check_image_pins.py, as in check_glance_config.sh.
  docker run -d --rm --name "${net}-upstream" --network "${net}" --network-alias upstream \
    -v "${out}/upstream.Caddyfile:/etc/caddy/Caddyfile:ro" \
    "${caddy_image}" >/dev/null
  until docker exec "${net}-upstream" wget -q -O /dev/null http://127.0.0.1:9002/ready 2>/dev/null; do
    tries=$((tries + 1))
    if ((tries >= 60)); then
      fail "the stand-in upstream did not answer within 30 s"
      return 1
    fi
    sleep 0.5
  done
  docker run -d --rm --name "${net}-wall" --network "${net}" -p 127.0.0.1::8080 \
    -v "${out}/wall.Caddyfile:/etc/caddy/Caddyfile:ro" \
    "${caddy_image}" >/dev/null
  port="$(docker port "${net}-wall" 8080/tcp | head -1 | sed 's/.*://')"
  judge "${out}" "${port}" || rc=1
  if ((rc)); then
    docker logs "${net}-wall" 2>&1 | grep -i 'error' | head -5 || true
  fi
  docker rm -f "${net}-wall" "${net}-upstream" >/dev/null 2>&1 || true
  docker network rm "${net}" >/dev/null 2>&1 || true
  return "${rc}"
}

if ((SELF_TEST)); then
  failed=0
  # broken NAME FILE EDIT [SITE]: copy the Caddyfile and the site's script,
  # apply the sed EDIT to FILE (either of them), and expect the run to fail.
  broken() {
    local name="$1" file="$2" edit="$3" site="${4:-wall}" dir="${work}/copy-$RANDOM"
    mkdir -p "${dir}"
    cp "${CADDYFILE}" "${dir}/Caddyfile"
    cp "${STACK_DIR}/${site}/${site}.js" "${dir}/${site}.js"
    cp "${dir}/${file}" "${dir}/before"
    sed -i -E "${edit}" "${dir}/${file}"
    if cmp -s "${dir}/before" "${dir}/${file}"; then
      fail "${name}: the edit changed nothing — the fixture is stale"
      failed=1
      return
    fi
    if run "${site}" "${dir}/Caddyfile" "${dir}/${site}.js" >/dev/null 2>&1; then
      fail "${name}: the run passed"
      failed=1
    else
      pass "${name}"
    fi
  }
  if run wall "${CADDYFILE}" "${WALL_JS}" >/dev/null 2>&1 \
    && run kingdom "${CADDYFILE}" "${KINGDOM_JS}" >/dev/null 2>&1; then
    pass "the real Caddyfile, wall.js and kingdom.js pass every case"
  else
    fail "the real files do not pass — run scripts/check_wall_proxy.sh"
    failed=1
  fi
  broken "a rewrite that no longer matches its comment is caught" Caddyfile \
    's/query=ALERTS%7Balertstate%3D%22firing%22%7D$/query=ALERTS/'
  broken "a removed method gate is caught" Caddyfile \
    '/^\t\trespond @unsafe 405$/d'
  broken "a catch-all /api/ha/* handle is caught" Caddyfile \
    's|^\t\thandle /api/\* \{$|\t\thandle /api/ha/* {\n\t\t\trewrite * /api/states/lock.front_door?\n\t\t\timport wall_ha\n\t\t}\n\n\t\thandle /api/* {|'
  broken "a question wall.js asks with no handle is caught" wall.js \
    's/const QUESTIONS = \["alerts",/const QUESTIONS = ["alerts", "ghost",/'
  broken "a handle on a named matcher is caught" Caddyfile \
    's|^\t\thandle /api/\* \{$|\t\t@extra path /api/ha/debug\n\t\thandle @extra {\n\t\t\trewrite * /api/config?\n\t\t\timport wall_ha\n\t\t}\n\n\t\thandle /api/* {|'
  broken "an Alertmanager rewrite that no longer matches its comment is caught" Caddyfile \
    's|^(\t\t\trewrite \* /alertmanager/api/v2/alerts\?active=true)&silenced=false|\1|'
  broken "handles wall.js no longer polls are caught" wall.js \
    's/const HA = \[\.\.\.HOUSE, "today", \.\.\.CARDS\];/const HA = [...HOUSE, "today"];/'
  broken "a served folder that proxies is caught" Caddyfile \
    's|^\t\thandle_path /kingdom/\* \{$|&\n\t\t\timport wall_prometheus|'
  broken "a handle_path nobody listed is caught" Caddyfile \
    's|^\t\thandle /api/\* \{$|\t\thandle_path /raw/* {\n\t\t\timport wall_prometheus\n\t\t}\n\n\t\thandle /api/* {|'
  broken "a question kingdom.js asks with no handle is caught" kingdom.js \
    's/const QUESTIONS = \["alerts",/const QUESTIONS = ["alerts", "ghost",/' kingdom
  broken "a handle kingdom.js never asks is caught" kingdom.js \
    's/^(const QUESTIONS = .*), "services"\];/\1];/' kingdom
  broken "a named file handle that proxies is caught" Caddyfile \
    's|^\t\thandle /alert-guide\.json \{$|&\n\t\t\timport wall_prometheus|' kingdom
  exit "${failed}"
fi

rc=0
for site in wall kingdom; do
  if run "${site}" "${CADDYFILE}" "${STACK_DIR}/${site}/${site}.js"; then
    pass "sensitive: ${site}'s proxy forwards its fixed questions and nothing else"
  else
    fail "sensitive: ${site}'s proxy forwards something it should not — see above"
    rc=1
  fi
done
if ((rc)); then
  exit 1
fi
