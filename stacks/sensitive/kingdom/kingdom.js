// The kingdom map's page (ADR-0235): ask the fixed questions, hand the answers
// to state.js, and paint what it says. The map is drawn once; after that only
// classes and words change. Text goes in as text, never as HTML: a label or an
// annotation from the lab is data.

import { read, chain, dependents, listed, WORDS, STALE_MS } from "./state.js";
import { LANDMARKS, el, iso, kit, J } from "./landmarks.js";
import { watchRoom } from "./watch.js";

const POLL_MS = 30_000;
const FETCH_MS = 20_000;
const RELOAD_MS = 6 * 3600 * 1000;

// Everything this page can ask. Each name is a handle in the Caddyfile, and
// scripts/check_wall_proxy.sh fails if the two lists ever differ.
const QUESTIONS = ["alerts", "hosts", "snmp", "internet", "guests", "may_be_off", "guest_report", "services"];
const AM = ["alerts"];

const $ = (id) => document.getElementById(id);
const calm = matchMedia("(prefers-reduced-motion: reduce)");
const small = matchMedia("(max-width: 1180px)");

let map = null;
let guide = { alerts: {}, hosts: {} };
let contact = 0;
let lastGood = 0;
const answers = {};
let now = null; // what state.js last said
let open = null; // the panel: a building's id, "@alerts", "@key", "@watch" or null
let room = null; // the watch room (ADR-0237)
const spot = {}; // where each building stands on the drawing

// ---------- asking ----------
async function get(path) {
  const res = await fetch(path, { cache: "no-store", signal: AbortSignal.timeout(FETCH_MS) });
  contact = Date.now(); // trinity answered, whatever it said
  if (!res.ok) throw new Error(`${path}: ${res.status}`);
  return res.json();
}
async function ask(name) {
  const at = Date.now();
  const body = await get(`api/q/${name}`);
  if (body.status !== "success" || !Array.isArray(body.data.result)) throw new Error(`${name}: not an answer`);
  answers[name] = { at, rows: body.data.result };
  lastGood = Math.max(lastGood, at);
}
async function askAm(name) {
  const at = Date.now();
  const body = await get(`api/am/${name}`);
  if (!Array.isArray(body)) throw new Error(`am ${name}: not a list`);
  answers[`am:${name}`] = { at, rows: body };
}
let asking = false;
async function poll() {
  if (asking) return;
  asking = true;
  await Promise.allSettled([...QUESTIONS.map(ask), ...AM.map(askAm)]);
  asking = false;
  paint();
}

// ---------- the drawing ----------
const CENTRE = [980, 647];
const RX = 960;
const RY = 565;
const BIG = 1.42;
const ZONES = {
  win: ["Winterfell", "management", "#e5484d"],
  hicks: ["Hicks", "trusted", "#f0862e"],
  casa: ["CasaBonita", "media", "#e8c53a"],
  skids: ["Skids", "smart home", "#4a90e8"],
  degens: ["Degens", "guest", "#a56be0"],
  lab: ["ImaginationLAN", "lab, on Saruman", "#3fae63"],
  range: ["ImaginationLAN", "attack range", "#3fae63"],
};
// Each district: its middle, how many buildings to a row, the size of one plot,
// and who stands there, back to front. Tall ones go at the back, or where the
// plot behind is empty (""), so nothing hides a neighbour.
const CITY = {
  win: [965, 372, 2, [112, 64], ["oracle", "trinity", "prometheus", "mjolnir"]],
  hicks: [470, 420, 2, [112, 65], ["desks", "devbox-linux", "heimdall", "devbox-win"]],
  casa: [328, 702, 3, [110, 64], ["smaug", "tvs", "consoles"]],
  skids: [628, 972, 3, [110, 64], ["cameras", "lights", "sensors"]],
  degens: [715, 690, 1, [110, 64], ["guests"]],
  lab: [1470, 575, 4, [104, 66], ["Saruman", "ramuh", "alexander", "bahamut", "siren", "leviathan", "garuda", "golem", "phoenix", "odin", "titan", "carbuncle", "eden", "fenrir", "dots", "dotgibson"]],
  range: [1200, 920, 4, [108, 62], ["ragnarok", "grendel", "", "fimbulwinter", "gjallarhorn", "fafnir", "targets", "gandalf"]],
};
const text = (parent, words, x, y, cls) => {
  const t = el("text", { x, y, class: cls }, parent);
  t.textContent = words;
  return t;
};
const node = (id) => $(`n-${id}`);

function stand(svg, id, x, y) {
  spot[id] = [x, y];
  const g = el("g", { class: "node", id: `n-${id}`, tabindex: 0, role: "button", transform: `translate(${x} ${y})` }, svg);
  g.addEventListener("click", () => show(id));
  g.addEventListener("keydown", (e) => {
    if (e.key !== "Enter" && e.key !== " ") return;
    e.preventDefault();
    show(id);
  });
  return g;
}
function building(parent, id, transform) {
  const [, colour, draw] = LANDMARKS[id];
  const g = el("g", { class: "bld", transform, style: { "--m": colour } }, parent);
  const k = kit(g);
  k.g = g;
  draw(k);
}
function landmark(svg, id, x, y) {
  const h = LANDMARKS[id][0] * BIG;
  const g = stand(svg, id, x, y - h);
  el("rect", { class: "hit", x: -50, y: -8, width: 100, height: h + 52, rx: 6 }, g);
  building(g, id, `translate(0 ${h}) scale(${BIG})`);
  return g;
}
// A building's name, at its foot, with room under it for a word when there is
// something to say. Every name is drawn after every building, so none is hidden.
const tag = (svg, id, x, y, side = "") => {
  const g = el("g", { class: "tag-of", id: `t-${id}`, "aria-hidden": "true" }, svg);
  text(g, map.buildings[id].label, x, y, `nm ${side}`);
  text(g, "", x, y + 21, `word ${side}`);
};
const cable = (parent, id, d) => {
  el("path", { class: "link", d }, parent);
  el("path", { class: "link live still", "data-to": id, d }, parent);
};

// The great wall: an ellipse of short stretches with a watchtower every so
// often. The back half is drawn before the city and the front half after it.
function wall(parent, front) {
  const n = 120;
  const turn = (q) => (q * 2 * Math.PI) / n;
  const g = el("g", { class: "bld", style: { "--m": LANDMARKS.morpheus[1] } }, parent);
  const k = kit(g);
  const at = (q, o) => [CENTRE[0] + (RX + o) * Math.cos(turn(q)), CENTRE[1] + (RY + o * 0.56) * Math.sin(turn(q))];
  const tall = (q) => 32 + 5 * Math.sin(turn(q) * 7);
  const lift = (p, z) => [p[0], p[1] - z];
  const stretches = [...Array(n).keys()].filter((q) => Math.sin(turn(q + 0.5)) > 0 === front);
  stretches.sort((a, b) => at(a + 0.5, 0)[1] - at(b + 0.5, 0)[1]);
  for (const q of stretches) {
    const [a, b, c, d] = [at(q, 8), at(q + 1, 8), at(q, -14), at(q + 1, -14)];
    const [h1, h2] = [tall(q), tall(q + 1)];
    const [f1, f2] = front ? [a, b] : [c, d];
    const side = Math.cos(turn(q + 0.5)) * (front ? 1 : -1) > 0 ? "f2" : "f1";
    k.raw(side, `M${J([f1, f2, lift(f2, h2), lift(f1, h1)])}Z`);
    k.raw("f3", `M${J([lift(a, h1), lift(b, h2), lift(d, h2), lift(c, h1)])}Z`);
    for (const [u, v] of front ? [[c, d], [a, b]] : [[a, b], [c, d]]) k.raw("teeth", `M${J([lift(u, h1 + 3), lift(v, h2 + 3)])}`);
    if (q % 8 !== 4 || q === 84 || q === 92) continue; // the gate stands between those two
    const t = at(q + 0.5, -3);
    const tower = kit(el("g", { transform: `translate(${t[0]} ${t[1] + 4})` }, g));
    tower.box(0, 0, 0, 30, 30, 48, 26, 26, 16).box(0, 0, 48, 31, 31, 5);
    for (const [e, f] of [[-12, -12], [12, -12], [-12, 12], [12, 12]]) tower.box(e, f, 53, 6, 6, 6);
  }
}

function draw() {
  const svg = $("svg");
  svg.setAttribute("viewBox", "0 0 1960 1240");
  const [cx, cy] = CENTRE;
  const ground = el("g", {}, svg);
  for (let k = 0; k < 90; k++) {
    const [x, y] = [(k * 397) % 1960, 8 + ((k * 211) % 1225)];
    if (((x - cx) / RX) ** 2 + ((y - cy) / RY) ** 2 > 1.12) el("circle", { class: "star", cx: x, cy: y, r: k % 7 ? 1.1 : 2 }, ground);
  }
  el("ellipse", { class: "land", cx, cy, rx: RX, ry: RY }, ground);

  // The back of the wall and the gate go down first.
  const gate = [cx, cy - RY + 14];
  const m = stand(svg, "morpheus", gate[0], gate[1] - 60);
  wall(el("g", { transform: `translate(${-gate[0]} ${60 - gate[1]})` }, m), false);
  building(m, "morpheus", "translate(0 60) scale(1.15)");
  el("rect", { class: "hit", x: -52, y: -62, width: 104, height: 210, rx: 6 }, m);
  const lens = el("g", { transform: "translate(0 6) scale(1.1)" }, m);
  el("circle", { class: "lens", r: 23 }, lens);
  el("circle", { class: "lens2", r: 18 }, lens);
  const eye = el("g", { class: "gaze", id: "eye" }, lens);
  el("circle", { class: "iris", r: 9 }, eye);
  el("circle", { class: "pupil", r: 4 }, eye);

  const net = landmark(svg, "internet", cx + 330, cy - RY + 2);
  svg.insertBefore(net, m);

  const cables = el("g", {}, svg);
  for (const q of [0.2, 0.44, 0.68, 0.88]) el("ellipse", { class: "ring", cx, cy, rx: RX * q, ry: RY * q }, cables);
  cable(cables, "internet", `M${cx + 320} 50L${cx} 90`);
  cable(cables, "morpheus", `M${CENTRE}V100`);

  const streets = el("g", {}, svg);
  const all = [["neo", cx, cy - 12]];
  for (const z in CITY) {
    const [x, y, across, [c, e], plots] = CITY[z];
    const who = plots.filter(Boolean);
    const deep = Math.ceil(plots.length / across);
    const at = (a, b) => [x + (a - b) * c - ((across - deep) * c) / 2, y + (a + b) * e - ((across + deep) * e) / 2];
    const k = [at(0, 0), at(across, 0), at(across, deep), at(0, deep)];
    const near = [...k].sort((a, b) => Math.hypot(a[0] - cx, (a[1] - cy) * 1.8) - Math.hypot(b[0] - cx, (b[1] - cy) * 1.8))[0];
    // A district's cable is lit while anything in it is known to be on.
    cable(cables, who.join(" "), `M${CENTRE}L${near}`);
    el("path", { class: "plat2", d: `M${k[3]}L${k[2]}L${k[1]}v14L${k[2][0]} ${k[2][1] + 14}L${k[3][0]} ${k[3][1] + 14}Z` }, streets);
    el("path", { class: "plat", d: `M${k.join("L")}Z` }, streets);
    let grid = "";
    for (let a = 1; a < across; a++) grid += `M${at(a, 0)}L${at(a, deep)}`;
    for (let b = 1; b < deep; b++) grid += `M${at(0, b)}L${at(across, b)}`;
    if (grid) el("path", { class: "street", d: grid }, streets);
    el("path", { d: `M${k[3]}L${k[2]}`, stroke: ZONES[z][2], "stroke-width": 5, fill: "none" }, streets);
    // The network's name, painted on the ground along its front edge.
    const sign = el("g", { class: "zone", transform: `matrix(.868 ${((0.868 * e) / c).toFixed(3)} 0 1 ${k[3][0] + 6} ${k[3][1] + 38})` }, streets);
    const t = text(sign, ZONES[z][0], 0, 0, "");
    el("tspan", { class: "sub", dx: 8 }, t).textContent = ZONES[z][1];
    plots.forEach((id, q) => id && all.push([id, ...at((q % across) + 0.5, Math.floor(q / across) + 0.5)]));
  }
  all.sort((a, b) => a[2] - b[2]);
  for (const [id, x, y] of all) landmark(svg, id, x, y);

  const front = el("g", { class: "node", id: "wallfront", "aria-hidden": "true" }, svg);
  wall(front, true);
  front.addEventListener("click", () => show("morpheus"));
  for (const [id, x, y] of all) tag(svg, id, x, y + 42);
  tag(svg, "morpheus", gate[0], gate[1] + 66);
  tag(svg, "internet", cx + 382, cy - RY - 40, "left");

  // Strangers who walk up to the wall and get turned away. Decoration.
  const strangers = el("g", { id: "strangers", class: "still" }, svg);
  [[60, 120, 150, 235], [1905, 120, 1800, 240], [50, 1110, 200, 960], [1915, 1110, 1765, 960]].forEach(([x, y, u, v], q) =>
    el("circle", { r: 6, cx: x, cy: y, style: { "--dx": `${u - x}px`, "--dy": `${v - y}px`, "animation-delay": `${q * 2.3}s` } }, strangers));
}

// ---------- painting ----------
const clock = (t) => new Date(t).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" });
const put = (id, words) => {
  if ($(id).textContent !== words) $(id).textContent = words; // or a screen reader hears it again
};
const levelOf = (b) => b.level || b.state;

function paint() {
  if (!map) return;
  const before = now;
  now = read(map, { answers, contact, hosts: guide.hosts, now: Date.now() });
  if (room.playing()) {
    if (before) note(before);
    return rerun();
  }
  delete document.body.dataset.watch;
  document.body.dataset.mood = now.mood;
  put("head", now.headline);

  const c = now.count;
  const counts = ["on", "asleep", "off", "silent", "cut", "unknown", "unwatched"].filter((w) => c[w]).map((w) => `${c[w]} ${WORDS[w]}`).join(", ");
  const n = now.alerts.length;
  const seen = lastGood ? `Last good look at ${clock(lastGood)}.` : "It has not had one good look yet.";
  put("sub", now.mood === "asking" ? "" : now.mood === "lost" || c.unknown === Object.keys(map.buildings).length - c.unwatched
    ? [seen, now.note].filter(Boolean).join(" ")
    : [`${counts}.`, n ? `${n} ${n === 1 ? "alert" : "alerts"} firing.` : "", `Checked at ${clock(lastGood)}.`, now.note].filter(Boolean).join(" "));

  for (const id in now.buildings) {
    const b = now.buildings[id];
    const g = node(id);
    g.setAttribute("class", `node ${b.state} ${b.level} ${open === id ? "sel" : ""}`);
    g.setAttribute("aria-label", `${map.buildings[id].label}: ${b.text}`);
    const t = $(`t-${id}`);
    t.setAttribute("class", `tag-of ${b.state} ${b.level}`);
    t.querySelector(".word").textContent = b.tag;
  }
  const lit = (id) => now.buildings[id].state === "on";
  $("wallfront").setAttribute("class", `node ${now.buildings.morpheus.state}`);
  $("strangers").classList.toggle("still", !lit("morpheus"));
  document.querySelectorAll("[data-to]").forEach((l) => l.classList.toggle("still", !l.dataset.to.split(" ").some(lit)));

  if (before) note(before);
  panel();
}

// While a recording plays, the map shows the run and says nothing about the
// live lab, except in the line at the top when something there needs a look.
function rerun() {
  document.body.dataset.watch = "";
  document.body.dataset.mood = "replay";
  put("head", room.title());
  const live = {
    trouble: ` In the live lab: ${now.headline}`,
    blind: " The live lab's monitoring isn't answering.",
    lost: " This page has lost contact with the live lab.",
  }[now.mood] || "";
  put("sub", room.line() + live);
  const who = room.inPlay();
  for (const id in map.buildings) {
    const cls = who.includes(id) ? "inplay" : "";
    node(id).setAttribute("class", `node ${cls}`);
    node(id).setAttribute("aria-label", map.buildings[id].label);
    $(`t-${id}`).setAttribute("class", `tag-of ${cls}`);
    $(`t-${id}`).querySelector(".word").textContent = "";
  }
  $("wallfront").setAttribute("class", "node");
  $("strangers").classList.add("still");
  document.querySelectorAll("[data-to]").forEach((l) => l.classList.add("still"));
}

// ---------- the log: only what this page has seen change ----------
function log(words, tone = "") {
  const li = document.createElement("li");
  li.className = tone;
  li.textContent = `${clock(Date.now())}  ${words}`;
  $("log").append(li);
  while ($("log").children.length > 3) $("log").firstChild.remove();
}
let watching = false;
function note(before) {
  if (!watching) {
    if (now.mood === "asking" || now.mood === "lost") return;
    watching = true;
    return;
  }
  const label = (id) => map.buildings[id].label;
  const changed = Object.keys(now.buildings).filter((id) => before.buildings[id].state !== now.buildings[id].state);
  for (const [state, tone] of [["silent", "bad"], ["off", "bad"], ["cut", "warn"], ["unknown", "warn"], ["asleep", ""], ["on", "good"]]) {
    const who = changed.filter((id) => now.buildings[id].state === state);
    if (who.length) log(`${who.length > 5 ? `${who.length} buildings` : listed(who.map(label))}: now ${WORDS[state]}`, tone);
  }
}

// ---------- the panel ----------
const make = (tag, words, cls) => {
  const e = document.createElement(tag);
  if (words) e.textContent = words;
  if (cls) e.className = cls;
  return e;
};
const button = (words, cls, act) => {
  const b = make("button", words, cls);
  b.type = "button";
  b.addEventListener("click", act);
  return b;
};
const upper = (s) => s[0].toUpperCase() + s.slice(1);

// An alert, with the first step and the runbook its own rule states.
function alertRow(m) {
  const g = guide.alerts[m.alertname] || {};
  const where = guide.hosts[m.instance] || (m.instance || "").replace(/:\d+$/, "");
  const step = (g.first_step || "")
    .replace(/\{\{\s*\$labels\.(\w+)\s*\}\}/g, (_, k) => (k === "instance" ? where : m[k]) || "?")
    .replace(/\{\{[^}]*\}\}/g, "").replace(/\s+/g, " ").trim();
  const li = make("li");
  li.append(make("b", m.alertname), " ", make("span", m.severity, `tag ${m.severity === "critical" ? "t-bad" : "t-warn"}`));
  if (step) li.append(make("p", `Do first: ${step}`));
  if (/^https:\/\/github\.com\//.test(g.runbook || "")) {
    const a = make("a", g.runbook_title || "Runbook");
    Object.assign(a, { href: g.runbook, target: "_blank", rel: "noopener noreferrer" });
    const p = make("p");
    p.append(a);
    li.append(p);
  }
  return li;
}
function list(rows) {
  const ul = make("ul");
  ul.append(...rows);
  return ul;
}
const goTo = (id) => button(map.buildings[id].label, "go", () => show(id));
function row(ids) {
  const d = make("div", "", "row");
  d.append(...ids.map(goTo));
  return d;
}

function aboutBuilding(id) {
  const b = map.buildings[id];
  const s = now.buildings[id];
  const out = [make("p", upper(s.text), `tag t-${levelOf(s)}`), make("p", b.what), make("p", s.why)];
  if (s.state === "silent" && b.first_step) out.push(make("h3", "Try this first"), make("p", b.first_step));
  if (s.alerts.length) out.push(make("h3", "Firing here"), list(s.alerts.map(alertRow)));
  if (s.members) out.push(make("h3", "In this building"), list(s.members.map((m) => {
    const li = make("li", `${m.name}: `);
    li.append(make("span", m.word, `tag t-${m.word}`));
    return li;
  })));
  const needs = chain(map.buildings, id);
  out.push(make("h3", "Depends on"), needs.length ? row(needs) : make("p", "Nothing else on this map."));
  const kids = dependents(map.buildings, id);
  out.push(make("h3", "If it stops"));
  if (id === "prometheus") out.push(make("p", "Everything keeps running, but this map can't tell you so."));
  else if (id === "trinity") out.push(make("p", "This page goes with it, because trinity serves it."));
  else if (!kids.length) out.push(make("p", "Nothing else on this map goes with it."));
  if (kids.length > 12) out.push(make("p", `It takes ${kids.length} other buildings with it.`));
  else if (kids.length) out.push(make("p", "It takes these with it:"), row(kids));
  out.push(make("h3", "Why it looks like that"), make("p", `It is drawn as ${b.drawn_as}: ${b.because}.`));
  if (id === "morpheus") out.push(make("p", "The dots that walk up and get turned away are only decoration."));
  return [b.label, out];
}
function aboutAlerts() {
  const out = [];
  if (now.mood === "lost" || now.mood === "asking" || !answers.alerts || Date.now() - answers.alerts.at >= STALE_MS)
    out.push(make("p", "The alerts can't be read right now, so this list may be missing some."));
  else if (!now.alerts.length) out.push(make("p", "No warning and no critical alert is firing."));
  for (const id in now.buildings) {
    const rows = now.buildings[id].alerts;
    if (rows.length) out.push(make("h3", map.buildings[id].label), list(rows.map(alertRow)));
  }
  if (now.elsewhere.length) out.push(make("h3", "Not tied to one building"), list(now.elsewhere.map(alertRow)));
  return ["What is firing", out];
}
function aboutWords() {
  const dl = make("dl");
  for (const [state, means] of [
    ["on", "Its name stands alone when it is fine. A check in the last minute and a half says so. For a virtual machine it only means switched on, unless its panel says more."],
    ["asleep", "Off on purpose. It starts when it is needed."],
    ["off", "Switched off, and it should not be."],
    ["silent", "It should answer and it does not."],
    ["cut", "Nothing can be heard from it, because something it depends on is not answering."],
    ["unwatched", "Drawn in grey. Nothing in the lab checks on it, so the map never says."],
    ["unknown", "The monitoring has no fresh answer about it. It may be fine and may not."],
  ]) dl.append(make("dt", upper(WORDS[state]), `t-${state}`), make("dd", means));
  return ["What the words mean", [dl]];
}

let drawn = "";
function panel(focus = false) {
  const side = $("side");
  $("b-alerts").setAttribute("aria-pressed", open === "@alerts");
  $("b-key").setAttribute("aria-pressed", open === "@key");
  $("b-watch").setAttribute("aria-pressed", open === "@watch");
  if (open === "@watch") {
    drawn = "";
    return; // watch.js writes that one
  }
  if (!open || !now) {
    side.hidden = true;
    drawn = "";
    return;
  }
  // Rebuilt only when what it says has changed: a rebuild every 30 seconds
  // would lose the reader's place and the keyboard's.
  const about = open[0] === "@" ? null : now.buildings[open];
  const key = JSON.stringify([open, about || (open === "@alerts" ? [now.alerts, now.mood] : 0), Object.keys(guide.alerts).length]);
  if (key === drawn) return;
  const same = drawn && JSON.parse(drawn)[0] === open;
  const had = same && side.contains(document.activeElement) ? document.activeElement.textContent : null;
  const top = same ? side.scrollTop : 0;
  drawn = key;
  const [title, body] = open === "@alerts" ? aboutAlerts() : open === "@key" ? aboutWords() : aboutBuilding(open);
  const head = make("div", "", "top");
  const h = make("h2", title);
  h.tabIndex = -1;
  head.append(h, button("Close", "x", close));
  side.replaceChildren(head, ...body);
  side.hidden = false;
  side.scrollTop = top;
  if (had) ([...side.querySelectorAll("button, a")].find((b) => b.textContent === had) || h).focus({ preventScroll: true });
  if (focus) {
    h.focus({ preventScroll: true });
    if (small.matches) side.scrollIntoView({ behavior: calm.matches ? "auto" : "smooth", block: "start" });
  }
}
function select() {
  for (const g of document.querySelectorAll(".node.sel")) g.classList.remove("sel");
  if (open && open[0] !== "@") node(open).classList.add("sel");
}
function show(what) {
  if (!now || (room.playing() && what[0] !== "@")) return; // a stray click doesn't end a replay
  open = what;
  room.stop();
  select();
  panel(true);
  if (what[0] !== "@") gaze(...spot[what]);
}
function close() {
  const was = open;
  open = null;
  room.stop();
  select();
  panel();
  const back = was === "@alerts" ? $("b-alerts") : was === "@key" ? $("b-key") : was === "@watch" ? $("b-watch") : was && node(was);
  if (back) back.focus({ preventScroll: !small.matches });
}

// The recordings came with the page, so they are fetched when first wanted.
let runs = null;
async function watch() {
  if (!now) return;
  open = "@watch";
  select();
  panel();
  try {
    runs = runs || (await get("replays.json")).runs;
  } catch (_) {
    // pick() says so, and the next press tries again.
  }
  if (open === "@watch") room.pick(runs || [], !runs);
}

// morpheus watches the pointer, and wanders when nothing moves.
let moved = 0;
function gaze(x, y) {
  const [a, b] = spot.morpheus;
  const d = Math.hypot(x - a, y - b) || 1;
  const k = Math.min(1, d / 60);
  $("eye").style.transform = `translate(${(((x - a) / d) * 10 * k).toFixed(1)}px, ${(((y - b) / d) * 4.5 * k).toFixed(1)}px)`;
}

async function start() {
  for (;;) {
    try {
      map = await get("map.json");
      break;
    } catch (_) {
      put("head", "This page could not load its own map. Trying again.");
      await new Promise((r) => setTimeout(r, 5000));
    }
  }
  draw();
  room = watchRoom({
    spot, make, button, calm, small, svg: $("svg"), side: $("side"),
    label: (id) => map.buildings[id].label, dress: paint, leave: close,
  });
  if (small.matches) $("map").scrollLeft = ($("map").scrollWidth - $("map").clientWidth) / 2;
  try {
    const g = await get("alert-guide.json");
    if (g && typeof g.alerts === "object" && typeof g.hosts === "object") guide = g;
  } catch (_) {
    // Alerts keep their names and lose their first steps, nothing else.
  }
  $("b-alerts").addEventListener("click", () => (open === "@alerts" ? close() : show("@alerts")));
  $("b-key").addEventListener("click", () => (open === "@key" ? close() : show("@key")));
  $("b-watch").addEventListener("click", () => (open === "@watch" ? close() : watch()));
  addEventListener("keydown", (e) => e.key === "Escape" && open && close());
  $("svg").addEventListener("pointermove", (e) => {
    if (e.pointerType === "touch" || e.timeStamp - moved < 60) return;
    moved = e.timeStamp;
    const p = new DOMPoint(e.clientX, e.clientY).matrixTransform($("svg").getScreenCTM().inverse());
    gaze(p.x, p.y);
  });
  setInterval(() => {
    if (calm.matches || open || performance.now() - moved < 4000) return;
    const all = Object.values(spot);
    gaze(...all[Math.floor(Math.random() * all.length)]);
  }, 3200);
  // Judged again every five seconds, so an answer goes stale on time even
  // while a poll hangs, and at once when a sleeping tab wakes up.
  setInterval(paint, 5000);
  setInterval(poll, POLL_MS);
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) return;
    paint();
    poll();
  });
  // Pick up a new version of the page, but never trade a page that can still
  // say it has lost contact for a browser error.
  setInterval(() => !open && now && !["lost", "asking"].includes(now.mood) && location.reload(), RELOAD_MS);
  paint();
  poll();
}
start();
