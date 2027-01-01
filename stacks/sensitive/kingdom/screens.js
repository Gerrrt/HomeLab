// The watch room's three screens (ADR-0243): what the attacker ran, what fenrir
// recorded on the network, and what odin raised. Every line comes from
// replays.json. watch.js owns the clock, so a pause stops these too.

const clock = (t) => t.slice(11, 23);

// How long things take, in ms. Nobody reads faster than about 17 letters a second.
export const reading = (words) => 1200 + words.length * 60;
const TYPE = 28; // each letter of a command
const TYPE_MAX = 2600; // and the most one command takes to type
const WIRE = 1300; // from one network record to the next

// A command cut into [kind, text] pieces, to color it. Joined, they are the line.
const KINDS = [
  ["str", /^"[^"]*"/],
  ["redir", /^\d?>(&\d|\s*\S+)/],
  ["flag", /^(--?[A-Za-z][\w-]*|\/[A-Za-z]\w*)(?=\s|$)/],
  ["place", /^(%\w+%|[A-Za-z]:\\|\\\\|HK\w+\\|\w+:\/\/)\S*/],
  ["", /^\S+/],
];
export function paint(line) {
  const out = [];
  for (let rest = line; rest; ) {
    const gap = /^\s+/.exec(rest)?.[0];
    const [kind, text] = gap ? ["", gap] : KINDS.map(([k, re]) => [k, re.exec(rest)?.[0]]).find(([, t]) => t);
    out.push([out.length ? kind : "prog", text]);
    rest = rest.slice(text.length);
  }
  return out;
}

// p: what kingdom.js lends the watch room; make and label are used here.
export function screens(p) {
  let box = null;
  let panes = {};
  let rows = []; // this move's lines: { pane, e, at, typed }

  // Change a pane and keep its newest line in view, unless someone has
  // scrolled back to read.
  function add(pane, change) {
    const out = panes[pane];
    const following = out.scrollHeight - out.scrollTop - out.clientHeight < 24;
    change(out);
    if (following) out.scrollTop = out.scrollHeight;
  }
  const put = (pane, e) => add(pane, (out) => out.append(e));
  const line = (kind, ...kids) => {
    const e = p.make("p", "", kind);
    e.append(...kids);
    return e;
  };

  function close() {
    box?.remove();
    box = null;
    rows = [];
    delete document.body.dataset.screens;
  }

  function open(run) {
    close();
    if (!run.steps.some((s) => s.screen)) return;
    box = p.make("section");
    box.id = "screens";
    box.setAttribute("aria-label", "The run, line by line");
    for (const [pane, title] of [["ran", `${p.label(run.attacker)}: what it ran`], ["wire", "fenrir: what crossed the wire"], ["soc", "odin: what it raised"]]) {
      const s = p.make("div", "", `screen ${pane}`);
      const out = p.make("div", "", "out");
      out.tabIndex = 0; // so the keyboard can scroll back
      out.setAttribute("role", "group");
      out.setAttribute("aria-label", title);
      s.append(p.make("h3", title), out);
      panes[pane] = out;
      box.append(s);
    }
    document.getElementById("app").append(box);
    document.body.dataset.screens = "";
  }

  // One command as a block: which it is, what it does, then the line itself. The
  // whole line is there from the start and only hidden, so nothing jumps as it types.
  function command(r, i, of) {
    const code = p.make("code");
    code.append(p.make("b", `${p.label(r.on)}> `));
    // A long path may wrap after any of its slashes, rather than inside a name.
    const pieces = paint(r.line).flatMap(([kind, text]) => text.split(/(?<=\\)(?!\\)/).map((part) => [kind, part]));
    const bits = pieces.map(([kind, text]) => {
      const shown = p.make("span");
      const rest = p.make("span", text, "rest");
      const bit = p.make("span", "", kind);
      bit.append(shown, rest);
      code.append(bit, ...(text.endsWith("\\") ? [p.make("wbr")] : []));
      return { shown, rest, text };
    });
    const e = p.make("div", "", "cmd");
    e.append(p.make("small", `Command ${i + 1} of ${of}`), p.make("p", r.means), code);
    let was = -1;
    return { e, typed: (n) => {
      if (n === was) return;
      was = n;
      for (const { shown, rest, text } of bits) {
        const k = Math.max(0, Math.min(text.length, n));
        shown.textContent = text.slice(0, k);
        rest.textContent = text.slice(k);
        n -= text.length;
      }
    } };
  }

  // Start a move on clean screens, and say how long it needs, in ms: each
  // command is typed and then left alone long enough to read before the next.
  function move(step) {
    rows = [];
    const why = reading(step.why || step.name);
    if (!box) return why;
    for (const out of Object.values(panes)) out.replaceChildren();
    const { ran = [], note, wire = [] } = step.screen || {};
    let t = Math.min(3000, why / 2); // a moment to read the move itself
    const first = t;
    if (note) {
      rows.push({ pane: "ran", e: line("note", note), at: t });
      t += reading(note);
    }
    ran.forEach((r, i) => {
      const grow = Math.min(TYPE_MAX, r.line.length * TYPE);
      const { e, typed } = command(r, i, ran.length);
      // what it does comes first, and the typing starts once that is half read
      const wait = reading(r.means) / 2;
      rows.push({ pane: "ran", e, at: t, typed: (ms) => typed(Math.ceil(r.line.length * Math.max(0, Math.min(1, (ms - wait) / grow)))) });
      // a long command types faster than it reads, so it stays for the rest
      t += wait + grow + Math.max(wait, reading(r.line) - grow) + 900;
    });
    const gap = Math.max(WIRE, (t - first) / (wire.length + 1));
    wire.forEach((w, i) =>
      rows.push({ pane: "wire", e: line("rec", p.make("time", clock(w.at)), p.make("b", `${p.label(w.from)} > ${p.label(w.to)}`), p.make("span", w.what)), at: first + gap * (i + 0.5) }));
    if (!wire.length) rows.push({ pane: "wire", e: line("aside", "Nothing from this move crossed the network."), at: first });
    put("soc", line("aside", "Watching."));
    return Math.max(why, t, first + gap * (wire.length + 1));
  }

  // ms: how much of the move's time has gone.
  function show(ms) {
    let now = null;
    for (const r of rows) {
      if (ms < r.at) continue;
      r.typed?.(ms - r.at);
      if (!r.e.isConnected) put(r.pane, r.e);
      if (r.typed) now = r.e;
    }
    for (const r of rows) if (r.typed) r.e.classList.toggle("now", r.e === now);
  }

  // `alerts` are the ones that count for this move (replay.js).
  function result(word, alerts) {
    if (!box) return;
    panes.soc.replaceChildren();
    if (!alerts.length) put("soc", line(word === "missed" ? "bad" : "aside", word === "missed" ? "No alert." : "This move did not run."));
    for (const a of alerts) {
      const wait = (Date.parse(a.written) - Date.parse(a.event)) / 1000;
      put("soc", line("good", `${clock(a.written || a.event)} ${p.label(a.host)}: ${a.rule}${wait >= 0 ? `, ${wait.toFixed(1)} s after it happened` : ""}`));
    }
  }

  // For someone who asked for less motion: the whole move at once, from its start.
  function all() {
    show(Infinity);
    for (const out of Object.values(panes)) out.scrollTop = 0;
  }

  return { open, close, move, show, all, result };
}
