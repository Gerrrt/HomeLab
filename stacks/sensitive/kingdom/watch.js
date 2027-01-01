// The watch room (ADR-0237): plays a finished attack run back on the kingdom
// map. It reads replays.json, which came with the page, and asks the lab
// nothing. While it plays, the map shows the run and not the live lab, and the
// page says so; kingdom.js keeps asking underneath and any live trouble is
// still named at the top.

import { verdict, tally, score, cast } from "./replay.js";
import { el } from "./landmarks.js";
import { screens, reading } from "./screens.js";

const REPO = "https://github.com/Gerrrt/HomeLab/";
const HOME = [0, 0, 1960, 1240];
const DRAW_MS = 700;

const day = (d) => new Date(`${d}T12:00:00`).toLocaleDateString([], { month: "long", day: "numeric", year: "numeric" });
const frame = () => new Promise((r) => requestAnimationFrame(r));
const STOPPED = Symbol("stopped");

// p: what kingdom.js lends it. spot, the top of each building; label(id);
// make and button, its own builders; svg, side; calm and small, its media
// queries; head(title, line); dress(), repaint the map; leave(), close it.
export function watchRoom(p) {
  let run = null; // the run on screen
  let play = null; // this playing of it: { i, paused, over, go }, `go` the move asked for
  let ui = null;
  let view = HOME;
  const lines = screens(p);

  const fx = el("g", { id: "fx", "aria-hidden": "true" }, p.svg);
  const beam = el("path", { class: "beam", pathLength: 1 }, fx);
  const ray = el("path", { class: "ray", pathLength: 1 }, fx);
  const trace = el("path", { class: "trace" }, fx);
  const ring = el("ellipse", { class: "aim", rx: 58, ry: 25 }, fx);
  const word = el("text", { class: "say" }, fx);
  const clear = () => [beam, ray, trace, ring, word].forEach((e) => e.setAttribute("visibility", "hidden"));
  clear();

  // ---------- time that stops when it is paused or left ----------
  async function pass(ms, mine, each = () => {}) {
    let spent = 0;
    let last = performance.now();
    while (spent < ms) {
      await frame();
      if (play !== mine) throw STOPPED;
      if (mine.go !== null) return each(1); // on to another move: finish this one at once
      const t = performance.now();
      if (!mine.paused) spent += Math.min(t - last, 100); // a tab that slept does not skip ahead
      last = t;
      each(Math.min(1, spent / ms));
    }
  }

  // ---------- the camera ----------
  let shot = 0;
  async function look(to) {
    const mine = ++shot;
    const from = view;
    const t0 = performance.now();
    for (let k = p.calm.matches ? 1 : 0; ; ) {
      const e = 1 - (1 - k) ** 3;
      view = from.map((n, i) => n + (to[i] - n) * e);
      p.svg.setAttribute("viewBox", view.map((n) => n.toFixed(1)).join(" "));
      if (k >= 1) return;
      await frame();
      if (mine !== shot) return;
      k = Math.min(1, (performance.now() - t0) / 900);
    }
  }
  function around(ids) {
    const x = ids.map((i) => p.spot[i][0]);
    const y = ids.map((i) => p.spot[i][1]);
    const [a, b] = [Math.min(...x) - 130, Math.min(...y) - 80];
    return [a, b, Math.max(...x) + 130 - a, Math.max(...y) + 210 - b];
  }

  // ---------- lines on the map ----------
  function arc(path, from, to, bow) {
    const [[x, y], [u, v]] = [p.spot[from], p.spot[to]];
    path.setAttribute("d", `M${x} ${y}Q${(x + u) / 2 - (v - y) * bow} ${(y + v) / 2 + (u - x) * bow} ${u} ${v}`);
    path.setAttribute("visibility", "visible");
  }
  async function shoot(path, from, to, bow, mine, reach = 1) {
    arc(path, from, to, bow);
    const at = (k) => path.setAttribute("stroke-dasharray", `${k * reach} 2`);
    at(p.calm.matches ? 1 : 0);
    if (!p.calm.matches) await pass(DRAW_MS, mine, at);
  }
  function say(words, id, tone) {
    const [x, y] = p.spot[id];
    word.textContent = words;
    word.setAttribute("x", Math.max(view[0] + 130, Math.min(view[0] + view[2] - 130, x)));
    word.setAttribute("y", y - 22);
    word.setAttribute("class", `say ${tone}`);
    word.setAttribute("visibility", "visible");
  }

  // ---------- the panel ----------
  const link = (words, path) => {
    const a = p.make("a", words);
    Object.assign(a, { href: REPO + path, target: "_blank", rel: "noopener noreferrer" });
    return a;
  };
  const para = (...kids) => {
    const e = p.make("p");
    e.append(...kids);
    return e;
  };
  function fill(title, body, back) {
    const top = p.make("div", "", "top");
    const h = p.make("h2", title);
    h.tabIndex = -1;
    top.append(h, back);
    p.side.replaceChildren(top, ...body);
    p.side.hidden = false;
    p.side.scrollTop = 0;
    h.focus({ preventScroll: true });
  }

  function pick(runs, failed) {
    stop();
    const body = [para("Real attacks from past exercises, played back on the map. Caught means odin raised an alert.")];
    if (failed) body.push(para("The recordings could not be loaded. Close this and try again."));
    for (const r of runs) {
      const card = p.make("section", "", "run");
      card.append(p.make("h3", `${r.title}, ${day(r.date)}`), para(r.about), para(`${score(r)}.`), p.button(`Play ${r.title.toLowerCase()}`, "go", () => start(r)));
      body.push(card);
    }
    fill("Watch room", body, p.button("Close", "x", p.leave));
    if (p.small.matches) p.side.scrollIntoView({ block: "start" });
  }

  function room() {
    ui = { status: p.make("p", "", "status"), steps: [] };
    ui.status.setAttribute("role", "status");
    ui.count = p.make("p", "", "tally");
    ui.pause = p.button("Pause", "go", () => {
      if (play.over) return start(run);
      play.paused = !play.paused;
      ui.pause.textContent = play.paused ? "Carry on" : "Pause";
    });
    const row = p.make("div", "", "row");
    const to = (by) => () => {
      play.go = Math.max(0, play.i + by);
      play.paused = false;
      ui.pause.textContent = "Pause";
    };
    ui.back = p.button("Back", "go", to(-1));
    ui.next = p.button("Next", "go", to(1));
    row.append(ui.back, ui.pause, ui.next);
    ui.end = p.make("div");
    const ol = p.make("ol", "", "steps");
    for (const s of run.steps) {
      const li = p.make("li");
      li.title = s.name;
      const out = p.make("b");
      li.append(p.make("span", s.name), out, p.make("small", `on ${p.label(s.to)}, ${s.technique}`));
      ui.steps.push({ li, out });
      ol.append(li);
    }
    fill(run.title, [ui.status, ui.count, row, ui.end, ol], p.button("Back to the map", "x", p.leave));
    count(0);
  }
  function count(n) {
    const t = tally(run, n);
    const left = run.steps.length - n;
    ui.count.textContent = [`${t.caught} caught`, `${t.missed} missed`, t.notRun ? `${t.notRun} not run` : "", left ? `${left} to go` : ""].filter(Boolean).join(", ");
  }

  // ---------- playing ----------
  async function start(r) {
    run = r;
    const mine = (play = { i: 0, paused: false, over: false, go: null });
    clear();
    room();
    lines.open(run);
    p.dress();
    look(around(cast(run)));
    if (p.small.matches) scrollTo(0, 0);
    try {
      for (let i = 0; i < run.steps.length; i = mine.go ?? i + 1) {
        const s = run.steps[i];
        mine.i = i;
        mine.go = null;
        for (const u of ui.steps.slice(i)) { // after going back
          u.out.textContent = u.out.className = u.li.className = "";
          u.li.title = u.li.firstChild.textContent;
        }
        count(i);
        ui.back.disabled = i === 0;
        const v = verdict(s);
        const { li, out } = ui.steps[i];
        clear();
        li.className = "now";
        if (!p.small.matches) li.scrollIntoView({ block: "nearest" });
        p.dress();
        ui.status.textContent = s.why || s.name;
        const ms = lines.move(s);
        await shoot(beam, s.from, s.to, 0.2, mine);
        ring.setAttribute("cx", p.spot[s.to][0]);
        ring.setAttribute("cy", p.spot[s.to][1]);
        ring.setAttribute("visibility", "visible");
        if (p.calm.matches) lines.all();
        await pass(ms, mine, p.calm.matches ? undefined : (k) => lines.show(k * ms));

        const caught = v.word.startsWith("caught");
        ray.setAttribute("class", `ray ${v.tone}`);
        if (v.word !== "not run") await shoot(ray, s.to, "odin", -0.2, mine, caught ? 1 : 0.4);
        if (s.witness) arc(trace, s.to, s.witness.who, 0.2);
        say({ missed: "no alert", "not run": "did not run" }[v.word] || v.text, v.word === "not run" ? s.to : "odin", v.tone);
        out.textContent = v.text;
        out.className = v.tone;
        li.title = `${s.name}: ${v.text}`;
        li.className = "";
        ui.status.textContent = [
          caught ? `odin raised an alert${v.seconds === null ? "" : ` after ${v.seconds} ${v.seconds === 1 ? "second" : "seconds"}`}.`
            : v.word === "missed" ? "odin raised no alert." : "This move did not run.",
          caught && v.quiet.length ? `${v.quiet.length} more ${v.quiet.length === 1 ? "rule" : "rules"} should have too, and did not.` : "",
          s.witness ? `${p.label(s.witness.who)} recorded ${s.witness.saw}.` : "",
        ].filter(Boolean).join(" ");
        count(i + 1);
        lines.result(v.word, v.alerts);
        await pass(reading(ui.status.textContent), mine);
      }
      clear();
      mine.over = true;
      // someone scrolling a screen from the keyboard would be left nowhere
      if (document.activeElement?.closest("#screens")) ui.pause.focus();
      lines.close(); // the panel comes back, with every move and its result
      p.dress();
      ui.status.hidden = true; // the headline has the score
      ui.pause.textContent = "Play it again";
      ui.back.hidden = ui.next.hidden = true;
      if (run.gap) ui.end.append(p.make("h3", "The gap to fix"), para(run.gap.text), para(link(`Issue ${run.gap.issue}`, `issues/${run.gap.issue}`)));
      ui.end.append(para(link("Read the full record", `blob/main/${run.record}`)));
      p.side.scrollTop = 0;
    } catch (e) {
      if (e !== STOPPED) throw e;
    }
  }
  function stop() {
    if (!play) return;
    play = null;
    run = null;
    clear();
    lines.close();
    look(HOME);
    p.dress();
  }

  return {
    pick,
    stop,
    playing: () => Boolean(play),
    // Who is in the move on screen, or in the whole run once it is over.
    inPlay: () => (play.over ? cast(run) : ["odin", run.steps[play.i].from, run.steps[play.i].to, ...(run.steps[play.i].witness ? [run.steps[play.i].witness.who] : [])]),
    title: () => (play.over ? `${score(run)}.` : `Move ${play.i + 1} of ${run.steps.length}: ${run.steps[play.i].name}`),
    line: () => `A recording from ${day(run.date)}. Nothing is being attacked now.`,
  };
}
