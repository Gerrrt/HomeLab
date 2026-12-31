// What every building on the kingdom map is doing, worked out from the answers
// kingdom.js collected (ADR-0235). No page, no clock and no network in here:
// the same answers always give the same map, which is what lets
// scripts/test_kingdom.mjs try every kind of outage without causing one.
//
// The rule behind all of it: a building is "on" only when a recent answer says
// so. A late answer, a missing answer and a broken monitoring stack each have
// a word of their own, and none of those words is "on".

// How old an answer may be before it stops counting. The page asks every
// 30 seconds, so this is three missed rounds.
export const STALE_MS = 90_000;
// The two hypervisors report on their guests every ten minutes. A report older
// than this has missed two rounds, and what it says about a guest is history.
export const GUEST_REPORT_MAX_S = 25 * 60;

export const WORDS = {
  on: "on",
  asleep: "asleep",
  off: "off",
  silent: "not answering",
  cut: "cut off",
  unwatched: "not watched",
  unknown: "unknown",
};

const RANK = { critical: 0, warning: 1 };
const lower = (s) => String(s).toLowerCase();
const plural = (n, one, many = one + "s") => `${n} ${n === 1 ? one : many}`;
export const listed = (names) =>
  names.length < 2 ? names.join("") : `${names.slice(0, -1).join(", ")} and ${names.at(-1)}`;

// The buildings between this one and the edge of the kingdom, nearest first.
export function chain(buildings, id) {
  const up = [];
  for (let p = buildings[id].depends_on; p && !up.includes(p); p = buildings[p].depends_on) up.push(p);
  return up;
}
export const dependents = (buildings, id) => Object.keys(buildings).filter((b) => chain(buildings, b).includes(id));

// Prometheus's firing alerts, and the ones only Alertmanager holds (the Loki
// ruler's, the security rules among them), as the wall page counts them. An
// `info` alert is recorded and never notifies, so it is not counted here.
function firing(rows, fresh) {
  const prom = fresh("alerts") ? rows("alerts").map((r) => r.metric) : [];
  const known = new Set(prom.map((m) => m.alertname));
  const more = fresh("am:alerts")
    ? rows("am:alerts").map((a) => a.labels || {}).filter((m) => m.alertname && !known.has(m.alertname))
    : [];
  return prom.concat(more).filter((m) => m.severity in RANK).sort((a, b) => RANK[a.severity] - RANK[b.severity]);
}

// map: map.json. answers: { NAME: { at, rows } } of each question's last good
// answer. contact: when trinity last answered at all, even with an error.
// hosts: alert-guide.json's address book. now: the time, in ms.
export function read(map, { answers, contact, hosts = {}, now }) {
  const B = map.buildings;
  const ids = Object.keys(B);
  const fresh = (name) => Boolean(answers[name]) && now - answers[name].at < STALE_MS;
  const rows = (name) => (answers[name] && answers[name].rows) || [];
  const value = (name, key, want) => {
    const row = rows(name).find((r) => lower(r.metric[key]) === lower(want));
    return row ? Number(row.value[1]) : null;
  };

  const asked = Object.keys(answers).length > 0;
  const lost = !contact || now - contact >= STALE_MS;
  const blind = lost || !["alerts", "hosts", "snmp", "guests"].some(fresh);
  const out = {};

  // ---------- one building at a time, from its own answer ----------
  function own(b) {
    const s = b.source;
    if (s.kind === "none") return { state: "unwatched", why: "Nothing in the lab checks on this, so the map can't say." };
    if (blind) return { state: "unknown", why: "There is no fresh answer about anything, so this may be fine and may not." };
    if (s.kind === "guest") return null; // needs its hypervisor's state first
    const q = { host: "hosts", snmp: "snmp", internet: "internet" }[s.kind];
    if (!fresh(q)) return { state: "unknown", why: "The question about this one isn't getting an answer right now." };
    const v = s.kind === "internet" ? (rows(q)[0] ? Number(rows(q)[0].value[1]) : null)
      : value(q, s.kind === "snmp" ? "device" : "instance", s.name);
    if (v === 1) return { state: "on", why: "It answered its last check." };
    return { state: "silent", why: v === null ? "Nothing has been heard from it for at least five minutes." : "It did not answer its last check." };
  }

  function guest(b) {
    const parent = b.depends_on;
    const p = out[parent];
    if (p.state === "silent" || p.state === "cut") return { state: "silent" }; // turned into "cut" below
    if (p.state !== "on" || !fresh("guests") || !fresh("guest_report"))
      return { state: "unknown", why: "The report on virtual machines isn't getting through right now." };
    const age = value("guest_report", "host", parent);
    if (age === null || age > GUEST_REPORT_MAX_S)
      return {
        state: "unknown",
        why: `${B[parent].label} ${age === null ? "has no report on its machines" : `last reported on its machines ${Math.round(age / 60)} minutes ago`}, so this is too old to trust.`,
      };
    const here = (name) => rows(name).filter((r) => r.metric.host === parent && b.source.names.includes(r.metric.guest));
    const seen = here("guests");
    if (!seen.length) return { state: "unknown", why: `${B[parent].label} does not list a machine by this name.` };
    const on = seen.filter((r) => Number(r.value[1]) === 1).map((r) => r.metric.guest);
    const off = seen.map((r) => r.metric.guest).filter((g) => !on.includes(g));
    // Only a fresh answer may excuse a machine for being off.
    const excused = fresh("may_be_off") ? here("may_be_off").map((r) => r.metric.guest) : [];
    const wrong = off.filter((g) => !excused.includes(g));
    const members = seen.length > 1 || b.source.names.length > 1
      ? seen.map((r) => ({ name: r.metric.guest, word: on.includes(r.metric.guest) ? "on" : wrong.includes(r.metric.guest) ? "off" : "asleep" }))
      : null;
    const when = `${B[parent].label} reports this every ten minutes, so it can be up to that late.`;
    if (wrong.length)
      return !fresh("may_be_off")
        ? { state: "unknown", why: "It is off, but the list of machines that may be off isn't getting through.", members }
        : { state: "off", why: `${members ? listed(wrong) + (wrong.length === 1 ? " is" : " are") : "It is"} switched off and not marked as one that may be. ${when}`, members };
    if (!on.length) return { state: "asleep", why: `Switched off on purpose. It starts when it is needed. ${when}`, members };
    const sick = fresh("services")
      ? rows("services").filter((r) => r.metric.host === parent && on.includes(r.metric.guest) && Number(r.value[1]) !== 1).map((r) => r.metric.service)
      : [];
    const checked = rows("services").some((r) => r.metric.host === parent && on.includes(r.metric.guest));
    return {
      state: "on",
      word: seen.length > 1 && off.length ? `${on.length} of ${seen.length} on` : null,
      why: `${members ? "Switched on." : "It is switched on."} ${!fresh("services") || !checked ? "That is all the map knows: nothing here checks that what runs inside is working." : sick.length ? `But ${listed(sick)} inside it is not healthy.` : "What runs inside says it is healthy."} ${when}`,
      sick,
      members,
    };
  }

  // Parents before children, so a guest can look at its hypervisor.
  for (const id of [...ids].sort((a, b) => chain(B, a).length - chain(B, b).length)) {
    const b = B[id];
    const s = own(b) || guest(b);
    // Silent behind something else that is silent: the one nearest the edge is
    // the cause, and this one is only cut off.
    const cause = s.state === "silent" ? chain(B, id).filter((p) => out[p].state === "silent").at(-1) : null;
    out[id] = cause
      ? { state: "cut", cause, why: `Nothing can be heard from it, because ${B[cause].label} is not answering. Fix that first.` }
      : s;
    out[id].alerts = [];
  }

  // ---------- which building each alert belongs to ----------
  const owner = {};
  for (const id of ids) {
    const s = B[id].source;
    for (const n of [id, ...(s.name ? [s.name] : []), ...(s.names || []), ...(B[id].also || [])]) owner[lower(n)] = id;
  }
  const elsewhere = [];
  const alerts = blind ? [] : firing(rows, fresh);
  for (const m of alerts) {
    const inst = m.instance || "";
    const bare = inst.replace(/:\d+$/, "");
    const at = [m.guest, m.device, m.host, hosts[inst], hosts[bare], bare, m.name].find((n) => n && lower(n) in owner);
    if (at) out[owner[lower(at)]].alerts.push(m);
    else elsewhere.push(m);
  }

  // ---------- the words for each building ----------
  // `text` is the whole of it, for the panel and a screen reader. `tag` is what
  // stands on the map, where a healthy building and one nobody watches need no
  // word, and one in trouble needs only the trouble, not its count of alerts.
  for (const id of ids) {
    const o = out[id];
    const n = o.alerts.length;
    const sick = (o.sick || []).length > 0;
    o.level = o.alerts.some((m) => m.severity === "critical") ? "bad" : n || sick ? "warn" : "";
    const more = [sick ? "service down" : "", n ? plural(n, "alert") : ""];
    o.text = [o.word || WORDS[o.state], ...more].filter(Boolean).join(", ");
    o.tag = ["on", "unwatched"].includes(o.state) ? [o.word, ...more].filter(Boolean).join(", ") : WORDS[o.state];
  }

  // Machines the hypervisors list that no building stands for: the map is
  // behind the lab, and says so rather than leaving them out quietly.
  const strangers = blind || !fresh("guests") ? []
    : rows("guests").map((r) => r.metric.guest).filter((g) => !(lower(g) in owner)).sort();

  return { buildings: out, alerts, elsewhere, strangers, ...headline() };

  // ---------- the sentence at the top ----------
  function headline() {
    const label = (id) => B[id].label;
    const of = (state) => ids.filter((id) => out[id].state === state);
    const count = Object.fromEntries(Object.keys(WORDS).map((w) => [w, of(w).length]));
    const say = (mood, text, note = "") => ({ mood, headline: text, note, count });
    if (!asked && !contact) return say("asking", "Asking the lab how it is.");
    if (lost) return say("lost", "This page has lost contact with trinity, so nothing on it is current.");
    if (blind) return say("blind", "The monitoring isn't answering, so nothing here can be trusted.", B.prometheus.first_step);

    const notes = [];
    if (!fresh("alerts")) notes.push("The alerts can't be read right now.");
    else if (!fresh("am:alerts")) notes.push("The security alerts can't be read right now.");
    if (strangers.length) notes.push(`Not drawn on this map: ${listed(strangers)}.`);
    const note = notes.join(" ");

    const down = [...of("silent"), ...of("off")];
    if (down.length === 1) {
      const [id] = down;
      const cut = of("cut").length;
      return say("trouble", out[id].state === "off" ? `${label(id)} is off, and it should be on.`
        : cut ? `${label(id)} is not answering, and it cut off ${plural(cut, "other building")}.`
          : `${label(id)} is not answering.`, note);
    }
    if (down.length) return say("trouble", down.length <= 4 ? `${listed(down.map(label))} need a look.` : `${down.length} buildings need a look, ${label(down[0])} first.`, note);

    const critical = alerts.filter((m) => m.severity === "critical");
    if (critical.length) {
      const where = ids.filter((id) => out[id].alerts.some((m) => m.severity === "critical")).map(label);
      return say("trouble", `${plural(critical.length, "critical alert")} firing${where.length ? ` on ${listed(where)}` : ""}.`, note);
    }
    // Watchdog always fires. Without it nothing is checking the rules, so a
    // quiet list of alerts means nothing.
    if (fresh("alerts") && !rows("alerts").some((r) => r.metric.alertname === "Watchdog"))
      return say("blind", "The monitoring has stopped checking for trouble, so quiet means nothing.", note);
    if (count.unknown) return say("unsure", `${plural(count.unknown, "building")} can't be read right now. Nothing else is down.`, note);
    if (!fresh("alerts")) return say("unsure", "Everything watched is answering, but the alerts can't be read.", note);
    const sick = ids.filter((id) => (out[id].sick || []).length);
    if (sick.length) return say("unsure", `Something inside ${listed(sick.map(label))} is not healthy.`, note);
    if (alerts.length) return say("unsure", `Nothing is down, but ${plural(alerts.length, "warning")} ${alerts.length === 1 ? "is" : "are"} firing.`, note);
    return say("quiet", "All quiet. Everything watched is on, or asleep on purpose.", note);
  }
}
