#!/usr/bin/env bash
#
# Run Glance's custom-api templates against recorded answers, in the pinned
# Glance, and read what each card says.
#
# WHY. check_glance_config.sh runs `config:validate`, which parses every
# template and never executes one: a template only runs against a live answer.
# So a card that reads the wrong cell, divides by a header row, or fails on a
# null renders on the page and nowhere else. The TSP card did exactly that
# until this check: it read row 0 as the latest price, so a header row in A1
# showed "$0.0000" and drew the sparkline to zero.
#
# HOW. Each case in stacks/sensitive/glance/tests/templates.test.yaml names a
# widget by its title. The widget is copied out of glance.yml or pages/*.yml,
# its url (and each subrequest's) pointed at a stand-in Caddy that answers
# with the case's recorded status and body, and its own ${...} values replaced
# with placeholders, so no key, sheet id or token is needed or seen. A URL
# the template fetches itself is pointed at the stand-in when the case lists
# it under `fetches`; one it does not list is left as written. Each case
# is a page of its own in a throwaway Glance; the check fetches each page's
# content and reads the card: Glance's error header always fails, `expect`
# must be there and `absent` must not.
#
# Both images are the ones compose.yaml pins (scripts/image-for.sh). The two
# containers share a network of their own; Glance is published on loopback
# only, for this script to read.
#
# Skips are recorded, not just printed, on check_glance_config.sh's contract:
# without docker there is nothing to run, and the caller counts the skip.
#
# Usage: scripts/check_glance_templates.sh [--skips-file PATH]
#        scripts/check_glance_templates.sh --self-test
#
# --self-test runs the real cases, then three copies each broken one way: a
# template that errors, a template that renders the wrong figure, and a case
# that names no widget. The real run must pass and each copy must fail.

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
CONFIG_DIR="${STACK_DIR}/glance"
CASES="${CONFIG_DIR}/tests/templates.test.yaml"

[[ -f "${CASES}" ]] || { fail "sensitive: ${CASES#"${REPO_ROOT}/"} is missing"; exit 1; }

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  if ((SELF_TEST)); then
    printf '\033[0;33m  SKIP\033[0m %s\n' "check_glance_templates.sh --self-test: no docker daemon"
    exit 0
  fi
  msg="sensitive: no docker daemon — Glance's templates not run"
  printf '\033[0;33m  SKIP\033[0m %s\n' "${msg}"
  [[ -n "${SKIPS_FILE}" ]] && printf '%s\n' "${msg}" >> "${SKIPS_FILE}"
  exit 0
fi

# PyYAML for the heredocs below, from the one bootstrap (scripts/_deps.py,
# #848): the host's python3-yaml, or on a runner the pinned, hashed
# requirements.txt in a scratch directory the child python3 sees only through
# PYTHONPATH.
pydeps="$(python3 "${REPO_ROOT}/scripts/_deps.py" --pythonpath)" \
  || { fail "PyYAML is required: sudo apt install python3-yaml"; exit 1; }
[[ -n "${pydeps}" ]] && export PYTHONPATH="${pydeps}${PYTHONPATH:+:${PYTHONPATH}}"

glance_image="$(COMPOSE_FILE="${STACK_DIR}/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" glance)"
caddy_image="$(COMPOSE_FILE="${STACK_DIR}/compose.yaml" "${REPO_ROOT}/scripts/image-for.sh" caddy)"

work="$(mktemp -d)"
RUNS=()
cleanup() {
  local net
  for net in "${RUNS[@]}"; do
    docker rm -f "${net}-glance" "${net}-fixtures" >/dev/null 2>&1 || true
    docker network rm "${net}" >/dev/null 2>&1 || true
  done
  rm -rf "${work}"
}
trap cleanup EXIT

# build CONFIG_DIR CASES OUT: write OUT/config/glance.yml (one page per case),
# OUT/Caddyfile (one answer per request) and OUT/cases.json for `judge`.
build() {
  python3 - "$@" <<'PY'
import copy, json, pathlib, re, sys
import yaml

config_dir, cases_path, out = map(pathlib.Path, sys.argv[1:4])
VAR = re.compile(r"\$\{[A-Za-z_][A-Za-z0-9_]*\}")

def widgets(node, page=""):
    """(page name, widget) for every custom-api widget under node."""
    if isinstance(node, dict):
        if "columns" in node and "name" in node:
            page = str(node["name"])
        if node.get("type") == "custom-api" and "title" in node:
            yield page, node
        for v in node.values():
            yield from widgets(v, page)
    elif isinstance(node, list):
        for v in node:
            yield from widgets(v, page)

# Glance replaces an `$include: PATH` line with that file, each line indented
# as the include was, before it parses anything: the pages use anchors
# (*prometheus, *meals) that glance.yml defines, so they parse only together.
INCLUDE = re.compile(r"^(\s*)\$include:\s*(\S+)\s*$")
lines = []
for line in (config_dir / "glance.yml").read_text(encoding="utf-8").splitlines():
    m = INCLUDE.match(line)
    if m:
        part = (config_dir / m.group(2)).read_text(encoding="utf-8").splitlines()
        lines += [m.group(1) + x if x.strip() else x for x in part]
    else:
        lines.append(line)
found, on_page = {}, {}
for page, w in widgets(yaml.safe_load("\n".join(lines))):
    found.setdefault(str(w["title"]), []).append(w)
    on_page.setdefault((page, str(w["title"])), []).append(w)

def scrub(node):
    if isinstance(node, str):
        return VAR.sub("placeholder", node)
    if isinstance(node, dict):
        return {k: scrub(v) for k, v in node.items()}
    if isinstance(node, list):
        return [scrub(v) for v in node]
    return node

cases = (yaml.safe_load(cases_path.read_text(encoding="utf-8")) or {}).get("tests") or []
pages, handles, meta, problems = [], [], [], []

def answer(path, reply, prefix=False):
    reply = reply or {"status": 404, "body": {}}
    body = json.dumps(reply.get("body", {}), separators=(",", ":"))
    if "`" in body:
        problems.append(f"{path}: a reply body may not contain a backtick")
    handles.append(
        f"\thandle {path}{'*' if prefix else ''} {{\n\t\theader Content-Type application/json\n"
        f"\t\trespond `{body}` {int(reply.get('status', 200))}\n\t}}\n"
    )

for i, case in enumerate(cases):
    title = str(case.get("widget", ""))
    label = f"{title}: {case.get('name', f'case {i}')}"
    hits = on_page.get((str(case["page"]), title), []) if "page" in case else found.get(title, [])
    if len(hits) != 1:
        where = f" on page {case['page']!r}" if "page" in case else ""
        problems.append(f"{label}: {len(hits)} custom-api widgets are titled {title!r}{where}, not one")
        continue
    w = scrub(copy.deepcopy(hits[0]))
    w.pop("cache", None)
    # A case may give options in place of the widget's own, where an option
    # is a ${...} list that the placeholder string cannot stand in for.
    if "options" in case:
        w["options"] = {**(w.get("options") or {}), **case["options"]}
    w["url"] = f"http://fixtures:8080/c{i}/main.json"
    answer(f"/c{i}/main.json", case.get("reply"))
    subs = case.get("subrequests") or {}
    for name, sub in (w.get("subrequests") or {}).items():
        sub["url"] = f"http://fixtures:8080/c{i}/sub-{name}.json"
        answer(f"/c{i}/sub-{name}.json", subs.get(name))
    for name in subs:
        if name not in (w.get("subrequests") or {}):
            problems.append(f"{label}: the widget has no subrequest {name!r}")
    # A request the template makes itself (newRequest ... | getResponse) is
    # pointed at the stand-in the same way, by its URL in the template.
    for j, (url, reply) in enumerate((case.get("fetches") or {}).items()):
        if url not in str(w.get("template", "")):
            problems.append(f"{label}: the template fetches no {url!r}")
            continue
        # Matched as a prefix, so a template that appends to the URL (an id
        # after .../albums/) still reaches the stand-in.
        w["template"] = w["template"].replace(url, f"http://fixtures:8080/c{i}/fetch-{j}.json")
        answer(f"/c{i}/fetch-{j}.json", reply, prefix=True)
    pages.append({"name": f"c{i}", "slug": f"c{i}", "columns": [{"size": "full", "widgets": [w]}]})
    meta.append({"slug": f"c{i}", "label": label,
                 "expect": [str(x) for x in case.get("expect") or []],
                 "absent": [str(x) for x in case.get("absent") or []]})

if not cases:
    problems.append(f"{cases_path}: no tests")
(out / "config").mkdir(parents=True, exist_ok=True)
(out / "config" / "glance.yml").write_text(
    yaml.safe_dump({"server": {"host": "0.0.0.0", "port": 8080}, "pages": pages or [
        {"name": "empty", "columns": [{"size": "full", "widgets": []}]}]}, sort_keys=False),
    encoding="utf-8")
(out / "Caddyfile").write_text(
    "{\n\tadmin off\n\tauto_https off\n}\n:8080 {\n\trespond /ready 200\n" + "".join(handles) + "\trespond 404\n}\n",
    encoding="utf-8",
)
(out / "cases.json").write_text(json.dumps({"cases": meta, "problems": problems}), encoding="utf-8")
PY
}

# judge OUT PORT: read each case's card from the running Glance.
judge() {
  python3 - "$@" <<'PY'
import html, json, pathlib, re, sys, time, urllib.request

out, port = pathlib.Path(sys.argv[1]), sys.argv[2]
spec = json.loads((out / "cases.json").read_text(encoding="utf-8"))
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
squash = lambda s: re.sub(r"\s+", " ", s)

def fetch(slug):
    with opener.open(f"http://127.0.0.1:{port}/api/pages/{slug}/content/", timeout=20) as r:
        return r.read().decode("utf-8")

failed = bool(spec["problems"])
for p in spec["problems"]:
    print(f"\033[0;31m  FAIL\033[0m {p}")
deadline = time.time() + 60
cases = spec["cases"]
while cases:
    try:
        fetch(cases[0]["slug"])
        break
    except Exception:
        if time.time() > deadline:
            print("\033[0;31m  FAIL\033[0m Glance did not answer within 60 s")
            sys.exit(1)
        time.sleep(1)
for c in cases:
    page = squash(html.unescape(fetch(c["slug"])))
    why = []
    if "widget-error-header" in page:
        m = re.search(r'<p class="break-all">(.*?)</p>', page)
        why.append(f"Glance's error: {m.group(1) if m else 'see the card'}")
    why += [f"no {e!r}" for e in c["expect"] if squash(e) not in page]
    why += [f"has {a!r}" for a in c["absent"] if squash(a) in page]
    if why:
        failed = True
        print(f"\033[0;31m  FAIL\033[0m {c['label']}: " + "; ".join(why))
    else:
        print(f"\033[0;32m  PASS\033[0m {c['label']}")
sys.exit(1 if failed else 0)
PY
}

# run CONFIG_DIR CASES: build, boot the two containers, judge, tear down.
run() {
  local out="${work}/run-$RANDOM" net="homelab-glance-templates-$$-$RANDOM" port rc=0
  mkdir -p "${out}"
  build "$1" "$2" "${out}"
  RUNS+=("${net}")
  docker network create "${net}" >/dev/null
  # Backslash-continued for check_image_pins.py, as in check_glance_config.sh.
  docker run -d --rm --name "${net}-fixtures" --network "${net}" --network-alias fixtures \
    -v "${out}/Caddyfile:/etc/caddy/Caddyfile:ro" \
    "${caddy_image}" >/dev/null
  # Glance fetches each card's answer on its first page load, so the stand-in
  # must be listening first, or a valid case renders as a fetch error. Asked
  # from inside its container with the image's own busybox wget, for up to
  # 30 s.
  local tries=0
  until docker exec "${net}-fixtures" wget -q -O /dev/null http://127.0.0.1:8080/ready 2>/dev/null; do
    tries=$((tries + 1))
    if ((tries >= 60)); then
      fail "the stand-in Caddy did not answer within 30 s"
      return 1
    fi
    sleep 0.5
  done
  docker run -d --rm --name "${net}-glance" --network "${net}" -p 127.0.0.1::8080 \
    -v "${out}/config:/app/config:ro" \
    "${glance_image}" >/dev/null
  port="$(docker port "${net}-glance" 8080/tcp | head -1 | sed 's/.*://')"
  judge "${out}" "${port}" || rc=1
  docker rm -f "${net}-glance" "${net}-fixtures" >/dev/null 2>&1 || true
  docker network rm "${net}" >/dev/null 2>&1 || true
  return "${rc}"
}

if ((SELF_TEST)); then
  failed=0
  # broken NAME FILE EDIT: copy glance/ and its cases, apply the sed EDIT to
  # FILE (relative to the copy), and expect the run to fail.
  broken() {
    local name="$1" file="$2" edit="$3" dir="${work}/copy-$RANDOM"
    cp -R "${CONFIG_DIR}" "${dir}"
    cp "${dir}/${file}" "${dir}/before"
    sed -i -E "${edit}" "${dir}/${file}"
    if cmp -s "${dir}/before" "${dir}/${file}"; then
      fail "${name}: the edit changed nothing — the fixture is stale"
      failed=1
      return
    fi
    if run "${dir}" "${dir}/tests/templates.test.yaml" >/dev/null 2>&1; then
      fail "${name}: the run passed"
      failed=1
    else
      pass "${name}"
    fi
  }
  if run "${CONFIG_DIR}" "${CASES}" >/dev/null 2>&1; then
    pass "the real templates pass every case"
  else
    fail "the real templates do not pass — run scripts/check_glance_templates.sh"
    failed=1
  fi
  # The $s are the template's own, for sed to match, not the shell's.
  # shellcheck disable=SC2016
  broken "a template that errors is caught" pages/markets.yml \
    '0,/\{\{ \$p := 0\.0 \}\}\{\{ \$q := 0\.0 \}\}/s//{{ $p := index (.JSON.Array "values") 99 }}{{ $q := 0.0 }}/'
  # The $s are the template's own, for sed to match, not the shell's.
  # shellcheck disable=SC2016
  broken "a card that renders the wrong figure is caught" pages/markets.yml \
    '0,/printf "\$%\.4f" \$p/s//printf "$%.2f" $p/'
  broken "a case that names no widget is caught" tests/templates.test.yaml \
    '0,/- widget: TSP L 2060$/s//- widget: No such card/'
  exit "${failed}"
fi

if run "${CONFIG_DIR}" "${CASES}"; then
  pass "sensitive: every Glance template case renders as expected"
else
  fail "sensitive: a Glance template renders wrongly — see above"
  exit 1
fi
