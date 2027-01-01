// The kingdom map's page (ADR-0235): ask the fixed questions, hand the answers
// to state.js, and paint what it says. The map is drawn once; after that only
// classes and words change. Text goes in as text, never as HTML: a label or an
// annotation from the lab is data.

import { read, chain, dependents, listed, WORDS, STALE_MS } from "./state.js";
import { drawMap, gaze, spot } from "./draw.js";
import { watchRoom } from "./watch.js";

const POLL_MS = 30_000;
const FETCH_MS = 20_000;
const RELOAD_MS = 6 * 3600 * 1000;

// Everything this page can ask. Each name is a handle in the Caddyfile, and
// scripts/check_wall_proxy.sh fails if the two lists ever differ.
const QUESTIONS = ["alerts", "hosts", "snmp", "internet", "guests", "may_be_off", "guest_report", "services"];
const AM = ["alerts"];

const $ = (id) => document.getElementById(id);
const node = (id) => $(`n-${id}`);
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
  drawMap($("svg"), map, show);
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
