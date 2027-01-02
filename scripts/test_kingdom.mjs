#!/usr/bin/env node
// What the kingdom map says in each kind of outage (ADR-0235), tried on made-up
// answers: stacks/sensitive/kingdom/state.js decides every word on the page
// from the answers alone, so no machine has to be down to test it.
//
// The one promise under all of them: no building says "on" without a fresh
// answer that says so. Also checks map.json against itself and the drawings,
// and that kingdom.js asks this site for nothing but its own files and lists.
//
// The watch room (ADR-0237) has a promise of its own: no move is "caught"
// without an alert behind it, and what replays.json says a run did is in the
// run's record.
//
// Run by scripts/check_wall_proxy.sh, so by `make validate` and CI.
// Usage: node scripts/test_kingdom.mjs

import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";

const dir = new URL("../stacks/sensitive/kingdom/", import.meta.url);
const load = (name) => readFileSync(new URL(name, dir), "utf8");
const map = JSON.parse(load("map.json"));
const { read, chain, GUEST_REPORT_MAX_S, STALE_MS } = await import(new URL("state.js", dir));
const B = map.buildings;
const ids = Object.keys(B);
const NOW = 1_800_000_000_000;

// A lab with nothing wrong: every source answers, the on-demand guests are off.
const IDLE = ["ms2", "ms3-ub1404", "mrrobot", "nidhogg"];
const row = (metric, v = 1) => ({ metric, value: [NOW / 1000, String(v)] });
const named = (kind) => ids.filter((id) => B[id].source.kind === kind);
function lab(change = () => {}) {
  const rows = {
    alerts: [row({ alertname: "Watchdog", severity: "none" })],
    hosts: named("host").map((id) => row({ instance: B[id].source.name })),
    snmp: named("snmp").map((id) => row({ device: B[id].source.name })),
    internet: [row({})],
    guests: named("guest").flatMap((id) =>
      B[id].source.names.map((guest) => row({ guest, host: B[id].depends_on }, IDLE.includes(guest) ? 0 : 1))),
    may_be_off: [...IDLE, "eden"].map((guest) => row({ guest, host: guest === "eden" ? "Saruman" : "gandalf" })),
    guest_report: ["Saruman", "gandalf"].map((host) => row({ host }, 120)),
    services: [row({ guest: "odin", host: "Saruman", service: "soc-wazuh-manager" })],
    "am:alerts": [],
  };
  const s = { answers: Object.fromEntries(Object.entries(rows).map(([k, r]) => [k, { at: NOW - 5000, rows: r }])), contact: NOW - 5000, now: NOW };
  change(s.answers, s);
  // The promise, checked in every case below.
  const said = read(map, s);
  for (const id of ids) if (said.buildings[id].state === "on") assert.ok(proven(id, s), `${id} says "on" with no fresh answer behind it`);
  return said;
}
function proven(id, { answers, now }) {
  const src = B[id].source;
  const [q, key, names] = { host: ["hosts", "instance", [src.name]], snmp: ["snmp", "device", [src.name]], internet: ["internet"], guest: ["guests", "guest", src.names], none: [] }[src.kind];
  if (!q || !answers[q] || now - answers[q].at >= STALE_MS) return false;
  if (src.kind === "guest") {
    const age = answers.guest_report?.rows.find((r) => r.metric.host === B[id].depends_on);
    if (!age || Number(age.value[1]) > GUEST_REPORT_MAX_S) return false;
  }
  return answers[q].rows.some((r) => (!key || names.some((n) => n.toLowerCase() === r.metric[key].toLowerCase())) && r.value[1] === "1");
}
const drop = (a, q, key, name) => (a[q].rows = a[q].rows.filter((r) => r.metric[key] !== name));
const set = (a, q, key, name, v) => (a[q].rows = a[q].rows.map((r) => (r.metric[key] === name ? row(r.metric, v) : r)));
const state = (said, id) => said.buildings[id].state;
const alert = (labels) => row({ alertname: "Test", severity: "warning", ...labels });

let failed = 0;
function test(name, run) {
  try {
    run();
    console.log(`\x1b[0;32m  PASS\x1b[0m kingdom: ${name}`);
  } catch (e) {
    failed = 1;
    console.log(`\x1b[0;31m  FAIL\x1b[0m kingdom: ${name}: ${e.message}`);
  }
}

test("map.json holds together, and every building has a drawing", () => {
  const drawings = load("landmarks.js");
  for (const id of ids) {
    const b = B[id];
    assert.ok(b.zone || ["internet", "morpheus", "neo"].includes(id), `${id} has no zone`);
    for (const k of ["label", "what", "drawn_as", "because"]) assert.ok(b[k], `${id} has no ${k}`);
    assert.ok(id === "morpheus" || b.depends_on in B, `${id} depends on ${b.depends_on}, which is not on the map`);
    assert.ok(id === "morpheus" || chain(B, id).at(-1) === "morpheus", `${id} does not lead back to morpheus`);
    assert.match(drawings, new RegExp(`^  "?${id}"?: \\[`, "m"), `${id} has no drawing in landmarks.js`);
    const s = b.source;
    assert.ok(["host", "snmp", "internet", "guest", "none"].includes(s.kind), `${id}: source ${s.kind}`);
    if (s.kind === "guest") assert.ok(s.names.length && ["Saruman", "gandalf"].includes(b.depends_on), `${id}: a guest of nothing`);
    if (s.kind === "host" || s.kind === "snmp") assert.ok(s.name, `${id}: no name to look for`);
  }
  const page = load("draw.js");
  for (const id of ids.filter((i) => !["morpheus", "neo", "internet"].includes(i)))
    assert.match(page.match(/const CITY = \{(.*?)\n\};/s)[1], new RegExp(`"${id}"`), `${id} stands nowhere in draw.js`);
});

test("the page fetches only its own three files and its listed questions", () => {
  const page = load("kingdom.js");
  assert.equal(page.match(/\bfetch\(/g).length, 1);
  assert.deepEqual([...page.matchAll(/\bget\((["`].*?["`])\)/g)].map((m) => m[1]).sort(),
    ['"alert-guide.json"', '"map.json"', '"replays.json"', "`api/am/${name}`", "`api/q/${name}`"]);
  for (const f of ["watch.js", "screens.js", "replay.js", "state.js", "draw.js", "landmarks.js"]) assert.doesNotMatch(load(f), /\bfetch\b/, f);
  for (const f of ["kingdom.js", "watch.js", "screens.js", "replay.js", "state.js", "draw.js", "landmarks.js"])
    assert.doesNotMatch(load(f), /innerHTML|insertAdjacentHTML|document\.write|XMLHttpRequest|sendBeacon|WebSocket|EventSource|method:/, f);
});

test("nothing wrong: all quiet, and what may be off is asleep", () => {
  const s = lab();
  assert.equal(s.mood, "quiet");
  assert.equal(state(s, "targets"), "asleep");
  assert.equal(state(s, "cameras"), "unwatched");
  assert.equal(s.count.on + s.count.asleep + s.count.unwatched, ids.length);
});

test("a machine that may be off goes to sleep; any other is off, and is the headline", () => {
  assert.equal(state(lab((a) => set(a, "guests", "guest", "eden", 0)), "eden"), "asleep");
  const s = lab((a) => set(a, "guests", "guest", "bahamut", 0));
  assert.equal(state(s, "bahamut"), "off");
  assert.equal(s.mood, "trouble");
  assert.match(s.headline, /^bahamut is off/);
});

test("off with no list of what may be off is unknown, not a guess", () =>
  assert.equal(state(lab((a) => { set(a, "guests", "guest", "eden", 0); delete a.may_be_off; }), "eden"), "unknown"));

test("one of the test boxes off: the building says how many are on", () => {
  const s = lab((a) => { set(a, "guests", "guest", "dot-arch", 0); a.may_be_off.rows.push(row({ guest: "dot-arch", host: "Saruman" })); });
  assert.equal(s.buildings.dots.text, "10 of 11 on");
});

test("Saruman silent: it is the cause, and its guests are cut off", () => {
  for (const change of [(a) => drop(a, "hosts", "instance", "Saruman"), (a) => set(a, "hosts", "instance", "Saruman", 0)]) {
    const s = lab(change);
    assert.equal(state(s, "Saruman"), "silent");
    assert.equal(s.buildings.odin.cause, "Saruman");
    assert.equal(state(s, "ragnarok"), "on");
    assert.match(s.headline, /^Saruman is not answering, and it cut off \d+ other buildings/);
  }
});

test("neo silent with everything behind it: neo alone is the cause", () => {
  const s = lab((a) => { a.hosts.rows = []; drop(a, "snmp", "device", "neo"); drop(a, "snmp", "device", "mjolnir"); });
  assert.equal(state(s, "neo"), "silent");
  assert.equal(s.count.silent, 1);
  assert.equal(s.buildings.odin.cause, "neo");
});

test("a hypervisor whose report is old: its guests are unknown", () => {
  const s = lab((a) => set(a, "guest_report", "host", "Saruman", GUEST_REPORT_MAX_S + 60));
  assert.equal(state(s, "odin"), "unknown");
  assert.equal(state(s, "ragnarok"), "on");
  assert.equal(s.mood, "unsure");
});

test("prometheus down: every watched building is unknown, and the page says it is blind", () => {
  const s = lab((a, all) => { for (const q in a) a[q].at = NOW - STALE_MS; all.contact = NOW; });
  assert.equal(s.mood, "blind");
  assert.equal(s.count.unknown + s.count.unwatched, ids.length);
});

test("trinity gone: the page says it lost contact and keeps no old answer", () => {
  const s = lab((a, all) => { all.contact = NOW - STALE_MS; });
  assert.equal(s.mood, "lost");
  assert.equal(s.count.on, 0);
});

test("no Watchdog, or no alert list: never all quiet", () => {
  assert.equal(lab((a) => (a.alerts.rows = [])).mood, "blind");
  assert.equal(lab((a) => delete a.alerts).mood, "unsure");
  assert.match(lab((a) => delete a["am:alerts"]).note, /security alerts can't be read/);
});

test("one question unanswered: only its buildings are unknown", () => {
  const s = lab((a) => delete a.internet);
  assert.equal(state(s, "internet"), "unknown");
  assert.equal(s.count.unknown, 1);
});

test("a sick service inside a running guest is a warning", () => {
  const s = lab((a) => set(a, "services", "guest", "odin", 0));
  assert.equal(s.buildings.odin.text, "on, service down");
  assert.equal(s.mood, "unsure");
});

test("the map labels a building only when there is something to say", () => {
  const tag = (said, id) => said.buildings[id].tag;
  const fine = lab();
  for (const id of ids) assert.equal(tag(fine, id), { on: "", unwatched: "" }[state(fine, id)] ?? fine.buildings[id].text, id);
  assert.equal(tag(fine, "targets"), "asleep");
  const s = lab((a) => {
    a.alerts.rows.push(alert({ instance: "trinity" }), alert({ instance: "oracle" }));
    set(a, "hosts", "instance", "oracle", 0);
    set(a, "guests", "guest", "bahamut", 0);
  });
  assert.equal(tag(s, "trinity"), "1 alert");
  assert.equal(tag(s, "oracle"), "not answering");
  assert.equal(s.buildings.oracle.text, "not answering, 1 alert");
  assert.equal(tag(s, "bahamut"), "off");
});
test("each alert lands on its building, and one that fits none is still listed", () => {
  const s = lab((a) => {
    a.alerts.rows.push(alert({ guest: "odin", host: "Saruman" }), alert({ device: "shiva" }), alert({ instance: "10.0.0.9:9100" }),
      alert({ host: "nowhere" }), alert({ alertname: "Quiet", severity: "info", host: "trinity" }));
    a["am:alerts"].rows.push({ labels: { alertname: "Sigma", severity: "critical", host: "trinity" } });
  });
  assert.equal(s.buildings.odin.alerts.length, 1);
  assert.equal(s.buildings.Saruman.alerts.length, 1, "shiva is Saruman's own controller");
  assert.equal(s.buildings.trinity.alerts.length, 1, "info is not counted, Alertmanager's is");
  assert.equal(s.buildings.trinity.level, "bad");
  assert.equal(s.elsewhere.length, 2);
  assert.match(s.headline, /critical alert firing on trinity/);
});

test("a guest nobody drew is named rather than left out", () =>
  assert.match(lab((a) => a.guests.rows.push(row({ guest: "newbox", host: "Saruman" }))).note, /Not drawn on this map: newbox/));

// ---------- the watch room ----------
const { verdict, tally, score, cast, LATE_S } = await import(new URL("replay.js", dir));
const { paint } = await import(new URL("screens.js", dir));
const RULE = "homelab-reg-save-hive";
const at = (s) => new Date(NOW + s * 1000).toISOString();
const heard = (change = {}) => ({ host: "titan", rule: RULE, event: at(2), written: at(8), ...change });
const move = (alerts, change = {}) => ({ from: "phoenix", to: "titan", start: at(0), end: at(10), expect: [RULE], alerts, ...change });

test("a move is caught only with an alert behind it", () => {
  assert.equal(verdict(move([heard()])).text, "caught, 6 s");
  for (const [why, alerts] of Object.entries({
    "no alert": [],
    "an alert from another machine": [heard({ host: "carbuncle" })],
    "an alert from a rule nobody expected": [heard({ rule: "homelab-user-created" })],
    "an alert that names no rule": [heard({ rule: "" })],
    "an alert with no time": [heard({ event: null })],
    "an alert from before the move": [heard({ event: at(-1) })],
    "an alert from after the move": [heard({ event: at(11) })],
  })) assert.equal(verdict(move(alerts)).word, "missed", why);
  assert.equal(verdict(move([], { verdict: "caught", caught: true })).word, "missed", "a run that only claims it");
});

test("the seconds are real, late is late, and an unknown wait has no number", () => {
  assert.equal(verdict(move([heard({ written: at(2 + LATE_S) })])).text, `caught, ${LATE_S} s`);
  assert.equal(verdict(move([heard({ written: at(2.2 + LATE_S) })])).text, `caught late, ${LATE_S + 1} s`);
  assert.equal(verdict(move([heard({ written: at(2.1) })])).text, "caught, 1 s");
  for (const written of [null, at(1)]) assert.equal(verdict(move([heard({ written })])).text, "caught");
  assert.deepEqual(verdict(move([heard()], { expect: [RULE, "homelab-net-user-add"] })).quiet, ["homelab-net-user-add"]);
});

test("the score counts late as caught, and leaves out what never ran", () => {
  const run = { attacker: "phoenix", steps: [move([heard()]), move([heard({ written: at(50) })]), move([]), move([], { not_run: "a check failed" })] };
  assert.deepEqual(tally(run), { caught: 2, late: 1, missed: 1, notRun: 1, of: 3 });
  assert.equal(score(run), "odin caught 2 of 3 moves, 1 of them late, 1 did not run");
  assert.equal(tally(run, 1).of, 1);
  assert.deepEqual(cast(run), ["phoenix", "odin", "titan"]);
});

test("every recording holds together, and agrees with its record", () => {
  const { runs } = JSON.parse(load("replays.json"));
  assert.ok(runs.length);
  assert.equal(new Set(runs.map((r) => r.id)).size, runs.length, "two runs share an id");
  assert.deepEqual(runs.map((r) => r.date), runs.map((r) => r.date).sort().reverse(), "newest first");
  assert.doesNotMatch(load("replays.json").replaceAll("127.0.0.1", ""), /\b\d{1,3}(\.\d{1,3}){3}\b/, "an address is in replays.json");
  for (const r of runs) {
    for (const k of ["title", "about", "attacker"]) assert.ok(r[k], `${r.id} has no ${k}`);
    assert.match(r.record, /^docs\/exercises\/[\w-]+\.md$/);
    const file = new URL(`../${r.record}`, import.meta.url);
    assert.ok(existsSync(file), `${r.record} is not there`);
    const record = readFileSync(file, "utf8");
    assert.ok(record.includes(r.date), `${r.record} is not about ${r.date}`);
    for (const id of cast(r)) assert.ok(id in B, `${r.id}: ${id} is not on the map`);
    for (const s of r.steps) {
      for (const k of Object.keys(s)) assert.ok(["name", "why", "technique", "from", "to", "start", "end", "expect", "alerts", "witness", "not_run", "screen"].includes(k), `${s.name}: ${k}`);
      for (const k of ["name", "why"]) assert.ok(s[k], `a move of ${r.id} has no ${k}`);
      assert.ok(record.includes(s.technique), `${s.name}: ${s.technique} is not in the record`);
      if (s.witness) assert.ok(record.includes(s.witness.who), `${s.name}: ${s.witness.who} is not in the record`);
      if (s.start && !s.end) assert.ok(record.includes(s.start.slice(11)), `${s.name}: ${s.start} is not in the record`);
      for (const a of s.alerts) assert.ok(record.includes(a.rule), `${s.name}: the record names no alert ${a.rule}`);
    }
    if (tally(r).missed) assert.ok(r.gap?.text && Number.isInteger(r.gap.issue), `${r.id} missed a move and names no gap`);
  }
});

// The screens show a run's own commands and network records, and this
// repository is public (ADR-0243).
const SECRETS = {
  "an address": /\b\d{1,3}(\.\d{1,3}){3}\b/,
  "a MAC address": /\b[0-9a-f]{2}([:-][0-9a-f]{2}){5}\b/i,
  "a hash or a key": /\b[0-9a-f]{32,}\b/i,
  "a password flag": /(^|\s)(-p|-P|--?pass(word)?|--?hash(es)?|-H|\/p(ass)?)([\s:=]|$)/,
  "a new account's password": /\bnet1?\s+user(\s+\/\S+)*\s+[^\s\/]\S*(\s+\/\S+)*\s+[^\s\/]/i,
  "a sign-in with its password": /\/user:|\S+:\S+@|\b(password|passwd|secret|token)\s*[:=]/i,
};
const secret = (line) => Object.keys(SECRETS).find((k) => SECRETS[k].test(line.replaceAll("127.0.0.1", "")));

test("a line that carries a secret or an address is refused", () => {
  for (const line of ["nmap 10.9.8.7", "Coercer coerce -u someone -p x", "nxc smb titan -H x", "net user T1136 Example! /add", 'net user /add "T1136" "Example!"', "net user /add T1136 /domain x", "net use \\\\titan\\c$ /user:AD\\someone x",
    "secretsdump.py ad/someone:x@titan", `ntlm ${"0123456789abcdef".repeat(2)}`, "conn 02:00:00:aa:bb:cc", "set password=x"]) assert.ok(secret(line), line);
  for (const line of ["net user /domain", "nc 127.0.0.1 11000", "net use \\\\ragnarok\\IPC$", "net user someone /domain"]) assert.equal(secret(line), undefined, line);
});

test("the screens name only machines on the map, inside the move, and no secret", () => {
  for (const r of JSON.parse(load("replays.json")).runs) {
    const shown = r.steps.filter((s) => s.screen);
    assert.ok(!shown.length || shown.length === r.steps.length, `${r.id}: some moves have a screen and some do not`);
    let last = "";
    for (const { name, start, end, screen } of shown) {
      for (const k of Object.keys(screen)) assert.ok(["ran", "note", "wire"].includes(k), `${name}: ${k}`);
      assert.ok(screen.ran?.length || screen.note, `${name}: nothing ran, and no note says why`);
      assert.equal(secret(screen.note || ""), undefined, `${name}: ${screen.note}`);
      for (const c of screen.ran || []) {
        assert.ok(c.on in B && c.line && c.means, `${name}: ${JSON.stringify(c)}`);
        for (const words of [c.line, c.means]) assert.equal(secret(words), undefined, `${name}: ${words}`);
        assert.equal(paint(c.line).map(([, text]) => text).join(""), c.line, "coloring a command must not change it");
      }
      for (const w of screen.wire) {
        assert.ok(w.from in B && w.to in B && w.what, `${name}: ${JSON.stringify(w)}`);
        assert.equal(secret(w.what), undefined, `${name}: ${w.what}`);
        assert.match(w.at, /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/);
        assert.ok(w.at.startsWith(r.date), `${name}: ${w.at} is another day`);
        if (start && end) assert.ok(w.at >= start && w.at <= end, `${name}: ${w.at} is outside the move`);
      }
      const times = screen.wire.map((w) => w.at);
      assert.deepEqual(times, [...times].sort(), `${name}: out of order`);
      if (times.length) last = times.at(-1);
    }
    assert.ok(!shown.length || last, `${r.id}: fenrir recorded nothing at all`);
  }
});

test("a command is cut into the pieces that get a color", () => {
  const kinds = (line) => paint(line).filter(([k]) => k).map(([k, text]) => `${k} ${text}`);
  assert.deepEqual(kinds("reg delete HKCU\\A\\B /v X /f >nul 2>&1"), ["prog reg", "place HKCU\\A\\B", "flag /v", "flag /f", "redir >nul", "redir 2>&1"]);
  assert.deepEqual(kinds('net group "domain admins" /domain'), ["prog net", 'str "domain admins"', "flag /domain"]);
  assert.deepEqual(kinds("ntlmrelayx.py -t smb://titan -i"), ["prog ntlmrelayx.py", "flag -t", "place smb://titan", "flag -i"]);
  assert.deepEqual(kinds('say "no end'), ["prog say"]);
});

process.exit(failed);
