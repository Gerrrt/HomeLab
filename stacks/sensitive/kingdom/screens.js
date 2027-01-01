// The watch room's three screens (ADR-0243): what the attacker ran, what fenrir
// recorded on the network, and what odin raised. Every line comes from
// replays.json. watch.js owns the clock, so a pause stops these too.

const clock = (t) => t.slice(11, 23);

// p: what kingdom.js lends the watch room; make and label are used here.
export function screens(p) {
  let box = null;
  let panes = {};
  let rows = []; // this move's lines: { pane, e, at, grow, text }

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

  // Lay out a move's lines against its reading time: the commands over the
  // first two thirds, the network from a quarter of the way in.
  function move(step) {
    rows = [];
    if (!box) return;
    const { ran = [], note, wire = [] } = step.screen || {};
    const all = ran.reduce((n, r) => n + r.line.length, 0);
    let done = 0;
    for (const r of ran) {
      const text = p.make("span");
      rows.push({ pane: "ran", e: line("cmd", p.make("b", `${p.label(r.on)}> `), text), at: (0.66 * done) / all, grow: (0.66 * r.line.length) / all, text, line: r.line });
      done += r.line.length;
    }
    if (note) rows.push({ pane: "ran", e: line("aside", note), at: 0 });
    wire.forEach((w, i) =>
      rows.push({ pane: "wire", e: line("rec", p.make("time", clock(w.at)), p.make("b", `${p.label(w.from)} > ${p.label(w.to)}`), p.make("span", w.what)), at: 0.25 + (0.7 * i) / wire.length }));
    if (!wire.length) rows.push({ pane: "wire", e: line("aside", "Nothing from this move crossed the network."), at: 0.25 });
  }

  // k: how much of the move's reading time has gone, 0 to 1.
  function show(k) {
    for (const r of rows) {
      if (k < r.at) continue;
      if (!r.e.isConnected) put(r.pane, r.e);
      if (!r.text) continue;
      const n = Math.ceil(r.line.length * Math.min(1, (k - r.at) / r.grow));
      if (n === r.text.textContent.length) continue;
      add(r.pane, () => (r.text.textContent = r.line.slice(0, n)));
    }
  }

  // `alerts` are the ones that count for this move (replay.js).
  function result(n, word, alerts) {
    if (!box) return;
    if (!alerts.length) put("soc", line(word === "missed" ? "bad" : "aside", `move ${n}: ${word === "missed" ? "no alert" : word}`));
    for (const a of alerts) {
      const wait = (Date.parse(a.written) - Date.parse(a.event)) / 1000;
      put("soc", line("good", `${clock(a.written || a.event)} ${p.label(a.host)} ${a.rule}${wait >= 0 ? ` +${wait.toFixed(1)} s` : ""}`));
    }
  }

  return { open, close, move, show, result };
}
