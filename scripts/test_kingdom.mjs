#!/usr/bin/env node
// What the kingdom map says in each kind of outage (ADR-0235), tried on made-up
// answers: stacks/sensitive/kingdom/state.js decides every word on the page
// from the answers alone, so no machine has to be down to test it.
//
// The one promise under all of them: no building says "on" without a fresh
// answer that says so. Also checks map.json against itself and the drawings,
// and that kingdom.js asks this site for nothing but its own files and lists.
//
// Run by scripts/check_wall_proxy.sh, so by `make validate` and CI.
// Usage: node scripts/test_kingdom.mjs

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const dir = new URL("../stacks/sensitive/kingdom/", import.meta.url);
const load = (name) => readFileSync(new URL(name, dir), "utf8");
const map = JSON.parse(load("map.json"));
const { read, chain, GUEST_REPORT_MAX_S, STALE_MS } = await import(new URL("state.js", dir));
const B = map.buildings;
const ids = Object.keys(B);
const NOW = 1_800_000_000_000;

// A lab with nothing wrong: every source answers, the on-demand guests are off.
const IDLE = ["ms2", "ms3-ub1404", "mrrobot"];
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
  const page = load("kingdom.js");
  for (const id of ids.filter((i) => !["morpheus", "neo", "internet"].includes(i)))
    assert.match(page.match(/const CITY = \{(.*?)\n\};/s)[1], new RegExp(`"${id}"`), `${id} stands nowhere in kingdom.js`);
});

test("the page fetches only its own two files and its listed questions", () => {
  const page = load("kingdom.js");
  assert.equal(page.match(/\bfetch\(/g).length, 1);
  assert.deepEqual([...page.matchAll(/\bget\((["`].*?["`])\)/g)].map((m) => m[1]).sort(),
    ['"alert-guide.json"', '"map.json"', "`api/am/${name}`", "`api/q/${name}`"]);
  for (const f of ["kingdom.js", "state.js", "landmarks.js"])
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
  assert.equal(s.buildings.dots.text, "7 of 8 on");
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

process.exit(failed);
