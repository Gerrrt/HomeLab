// The Elysian Wall (ADR-0119, ADR-0244). Every number here is the answer to a fixed
// question: /api/q/NAME for Prometheus, /api/ha/NAME for one Home Assistant
// entity's state, /api/am/NAME for Alertmanager's alert list (ADR-0202), each
// written out in the sensitive tier's Caddyfile. The
// page chooses WHICH question, never the query or the entity, and holds no
// token.
//
// Every value is written with textContent, never innerHTML: label values come
// from Prometheus, and anything that can push a series could otherwise put
// markup on the wall.
"use strict";

(() => {
  const POLL_MS = 30_000;
  // A source with no good answer for this long is shown as stale, and three
  // times this as dead, so a frozen number is never mistaken for a live one.
  const STALE_MS = 150_000;
  // A request with no answer by then is given up, so one hung fetch cannot
  // hold the whole poll, and the answer it would have replaced ages instead.
  const FETCH_MS = 20_000;
  // Reload the page now and then, so a change merged to main reaches the wall
  // without anyone touching the Pi.
  const RELOAD_MS = 6 * 60 * 60 * 1000;

  // The kingdom map's questions, the same as its own page asks: who answers,
  // which guests run, which may be off, and what they say of themselves.
  const KINGDOM = ["hosts", "snmp", "internet", "guests", "may_be_off", "guest_report", "services"];
  // "backups" and "patches" are two lines shown while nothing needs anyone
  // (labLines). "controls" is the controls catalogue, the promises panel.
  // "speedtest" and "speedtest_at" are speedtest-tracker's last result and
  // when it landed.
  const QUESTIONS = ["alerts", ...KINGDOM, "speedtest", "speedtest_at",
    "ups", "pi_temp", "backups", "patches", "alert_since", "controls"];
  // Home Assistant entities, by the names the Caddyfile gives them.
  const DOORS = [
    ["front_door", "Front"], ["garage_door", "Garage"],
    ["garden_door", "Garden"], ["patio_door", "Patio"],
  ];
  const WINDOWS = [["window_left", "Left"], ["window_right", "Right"]];
  // "forecast" is sensor.wall_weather: today's high and low, the next rain and
  // the next sunrise or sunset (home-assistant/packages/wall_weather.yaml).
  // "thermostat" is climate.thermostat itself; "litter" is sensor.wall_litter
  // (home-assistant/packages/wall_house.yaml); "house_empty" is presence.yaml's
  // input_boolean.house_empty, on once every tracked phone has left.
  const HOUSE = ["weather", "forecast", "alarm", "house_empty", "thermostat", "litter",
    ...DOORS.map((d) => d[0]), ...WINDOWS.map((w) => w[0])];
  // "today" is sensor.wall_today: the calendars' events for the next seven
  // days, gathered by home-assistant/packages/wall_calendar.yaml.
  // The context card's sources (wall_commute, wall_shabbat, wall_todo,
  // wall_trash, wall_deliveries, wall_media), each unavailable until it is
  // set up.
  const CARDS = ["commute", "shabbat", "todo", "trash", "deliveries", "media"];
  const HA = [...HOUSE, "today", ...CARDS];
  // Alertmanager's lists, by the names the Caddyfile gives them (ADR-0202).
  // "alerts" is every active alert that is not silenced or inhibited, with
  // its annotations: the only way the wall sees the Loki ruler's alerts,
  // which never reach Prometheus's ALERTS.
  const AM = ["alerts"];
  const states = {};    // HA name -> the entity's state object
  const answers = {};   // name -> data.result of the last good answer
  const lastOk = {};    // name -> Date.now() of the last good answer
  let contact = 0;      // when trinity last answered at all, even with an error

  const $ = (id) => document.getElementById(id);
  const el = (tag, cls, text) => {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  };
  const num = (r) => Number(r && r.value && r.value[1]);

  // Keep the rows of a list that fit in its box, and say how many did not, so
  // no panel ever ends on half a row. `rowClass` marks what counts as a row;
  // `already` is how many were left out before rendering. A day heading
  // ("Tomorrow") with nothing under it goes too.
  function fitList(box, rowClass, already = 0) {
    let hidden = already;
    // Two pixels of slack: a glyph's descender can overhang its line box by a
    // pixel or so, and counting that as overflow drops a row that fits.
    const over = () => box.scrollHeight > box.clientHeight + 2;
    const isRow = (e) => e.classList.contains(rowClass);
    // A row is dropped even when it is the only thing left: one alert whose
    // name wraps past the box is counted as "+1 more", not clipped. What is
    // never dropped is a lone line that is not a row ("Nothing else today",
    // or the "+N more" itself), since an empty panel says less than it does.
    const canDrop = () => box.lastElementChild && (box.children.length > 1 || isRow(box.lastElementChild));
    const dropLast = () => {
      if (isRow(box.lastElementChild)) hidden += 1;
      box.lastElementChild.remove();
    };
    const dropHeading = () => {
      while (box.lastElementChild && box.lastElementChild.classList.contains("day")) box.lastElementChild.remove();
    };
    while (over() && canDrop()) dropLast();
    dropHeading();
    if (!hidden) return;
    const more = el("div", "more", "");
    for (;;) {
      more.textContent = `+${hidden} more`;
      box.append(more);
      if (!over() || box.children.length === 1) return;
      more.remove();
      dropLast();
      dropHeading();
    }
  }


  // ---------- layout: scale the 1920x1080 stage to the window ----------
  // The stage also moves a few pixels every ten minutes, around a small
  // loop, so no edge or label sits on the same pixels for days. The set is an
  // LED-backlit LCD, which does not burn in as OLED or plasma does, but a
  // layout held still for days can leave a faint image behind for a while;
  // this costs nothing and is too small and too slow to notice. The stage's
  // own padding (36 px and more) keeps every card on screen at any offset.
  const stage = $("stage");
  const SHIFT_MS = 10 * 60 * 1000;
  const SHIFTS = [[0, 0], [2, 1], [4, 2], [3, 4], [1, 3], [-1, 4], [-3, 2], [-4, 0],
    [-3, -2], [-1, -4], [1, -3], [3, -4], [4, -2], [2, -1]];
  let shift = 0;
  function fit() {
    const vp = $("viewport");
    const s = Math.min(vp.clientWidth / 1920, vp.clientHeight / 1080);
    const [dx, dy] = SHIFTS[shift % SHIFTS.length];
    stage.style.transform = `translate(${(dx - 960) * s}px, ${(dy - 540) * s}px) scale(${s})`;
  }
  addEventListener("resize", fit);
  fit();
  setInterval(() => {
    shift += 1;
    fit();
  }, SHIFT_MS);

  // ---------- clock: minutes only, so nothing ticks every second ----------
  const days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
  const months = ["January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December"];
  function tick() {
    const d = new Date();
    const h = d.getHours();
    $("hm").textContent = `${h % 12 || 12}:${String(d.getMinutes()).padStart(2, "0")}`;
    $("ampm").textContent = h < 12 ? "AM" : "PM";
    $("day").textContent = days[d.getDay()];
    $("date").textContent = `${months[d.getMonth()]} ${d.getDate()}`;
  }
  tick();
  setInterval(tick, 10_000);

  // ---------- fetching ----------
  async function ask(name) {
    try {
      const res = await fetch(`/api/q/${name}`, { cache: "no-store", signal: AbortSignal.timeout(FETCH_MS) });
      contact = Date.now();
      if (!res.ok) return;
      const body = await res.json();
      if (body.status !== "success") return;
      answers[name] = body.data.result;
      // The catalogue always has controls, so an empty answer means its
      // series are gone: that is no answer, and the status bar ages it.
      if (name === "controls" && !body.data.result.length) return;
      lastOk[name] = Date.now();
    } catch (_) {
      // Network or parse failure: keep the last answer, and let the status
      // bar say how old it is.
    }
  }

  // One entity's state from Home Assistant. Kept under its own key in lastOk
  // ("ha:NAME") so the status bar can age the house apart from the lab.
  async function askHa(name) {
    try {
      const res = await fetch(`/api/ha/${name}`, { cache: "no-store", signal: AbortSignal.timeout(FETCH_MS) });
      contact = Date.now();
      if (!res.ok) return;
      const body = await res.json();
      if (typeof body.state !== "string") return;
      states[name] = body;
      lastOk[`ha:${name}`] = Date.now();
    } catch (_) {
      // Keep the last state; the status bar shows its age.
    }
  }

  // One list from Alertmanager, kept under "am:NAME" for the status bar.
  async function askAm(name) {
    try {
      const res = await fetch(`/api/am/${name}`, { cache: "no-store", signal: AbortSignal.timeout(FETCH_MS) });
      contact = Date.now();
      if (!res.ok) return;
      const body = await res.json();
      if (!Array.isArray(body)) return;
      answers[`am:${name}`] = body;
      lastOk[`am:${name}`] = Date.now();
    } catch (_) {
      // Keep the last list; the status bar shows its age.
    }
  }

  // Everything firing: Prometheus's ALERTS, and the alerts only Alertmanager
  // holds, the Loki ruler's (the security rules among them). Those come in
  // the shape ALERTS has, their labels as the metric, with when each started
  // under "__since" for sinceOf. An alert Prometheus also reports is taken
  // from Prometheus alone, so nothing is counted twice. Alertmanager's list
  // leaves out what is silenced or inhibited, as the Caddyfile's question
  // asks, but ALERTS knows nothing of silences: a silenced alert from a
  // Prometheus rule is still counted here, and can still take over.
  // Severity `none` from Alertmanager is left out: that is the two alerts that
  // always fire, LokiRulerWatchdog and its own copy of Watchdog. The first is
  // not a fault (LokiRulerSilent says when it stops), and the second outlives
  // a Prometheus that has stopped, so it must not pass for the live one.
  function firing() {
    const prom = answers.alerts || [];
    if (!fresh("am:alerts")) return prom;
    const known = new Set(prom.map((a) => a.metric.alertname));
    const more = (answers["am:alerts"] || [])
      .filter((a) => a && a.labels && a.labels.alertname && a.labels.severity !== "none"
        && !known.has(a.labels.alertname))
      .map((a) => ({ metric: { ...a.labels, __since: Date.parse(a.startsAt) } }));
    return prom.concat(more);
  }

  // ---------- the alert guide: where, and what to do first ----------
  // alert-guide.json is written from the alert rules by `make docs`
  // (scripts/alert_guide.py) and served beside this page. ALERTS carries an
  // alert's labels and not its annotations, so this file is how the wall
  // knows what each alert means in plain words (alert-words.yaml), its first
  // step and its runbook, for the Loki ruler's alerts too, and what each
  // promise claims. It is fetched with the page and again at each
  // six-hourly reload; without it the rows show what they always did.
  let guide = { alerts: {}, hosts: {}, jobs: {}, controls: {} };
  async function loadGuide() {
    try {
      const res = await fetch("alert-guide.json", { cache: "no-cache", signal: AbortSignal.timeout(FETCH_MS) });
      if (!res.ok) return;
      const body = await res.json();
      if (body && typeof body.alerts === "object" && typeof body.hosts === "object") guide = { jobs: {}, controls: {}, ...body };
    } catch (_) {
      // Keep the empty guide: the rows lose their step, nothing else.
    }
  }
  // Where an alert is, as a host's name. A label that names a host wins; an
  // address is turned into its name from the target files; a bare
  // `host:port` loses its port. The job is the last resort.
  function whereOf(m) {
    const named = m.host || m.device || m.guest;
    if (named) return named;
    const inst = m.instance || "";
    if (inst) return guide.hosts[inst] || guide.hosts[inst.replace(/:\d+$/, "")] || inst.replace(/:\d+$/, "");
    return m.name || m.job || "";
  }
  // The rule's first step, with its {{ $labels.x }} filled from the alert.
  // The instance is a scrape address, and a step means the host behind it
  // ("On smaug: ..."), so it gets the host's name. Anything else in braces
  // (a $value) cannot be known here, so it goes.
  function stepOf(m) {
    const g = guide.alerts[m.alertname];
    if (!g || !g.first_step) return "";
    return g.first_step
      .replace(/\{\{\s*\$labels\.(\w+)\s*\}\}/g, (_, k) => (k === "instance" ? whereOf(m) : m[k]) || "?")
      .replace(/\{\{[^}]*\}\}/g, "")
      .replace(/\s+/g, " ")
      .trim();
  }
  // What an alert means, in plain words, with its {labels} filled in; its own
  // name when the guide has no line for it, so nothing is ever left out.
  function saysOf(m) {
    const g = guide.alerts[m.alertname];
    if (!g || !g.says) return `${m.alertname} is firing`;
    return g.says.replace(/\{(\w+)\}/g, (_, k) => (k === "instance" ? whereOf(m) : m[k]) || "?");
  }
  // Why an alert ends by itself, or "" for the many that want a person.
  const clearsOf = (m) => (m.severity !== "critical" && (guide.alerts[m.alertname] || {}).clears) || "";

  const fresh = (name) => lastOk[name] !== undefined && Date.now() - lastOk[name] < STALE_MS;
  const haFresh = (name) => fresh(`ha:${name}`) && states[name]
    && states[name].state !== "unavailable" && states[name].state !== "unknown";

  // ---------- alerts and the verdict ----------
  const SEVERITY_RANK = { critical: 0, warning: 1, info: 2 };
  const byRank = (a, b) => (SEVERITY_RANK[a.metric.severity] ?? 3) - (SEVERITY_RANK[b.metric.severity] ?? 3);
  const aged = (list) => {
    const since = list.map((a) => sinceOf(a.metric)).filter(Number.isFinite);
    return since.length ? `for ${ago(Math.max(0, (Date.now() - Math.min(...since)) / 1000))}` : "";
  };

  // What fires, split into what wants a person and what ends by itself.
  // Only warning and critical count, as those are what Alertmanager delivers.
  // An info rule is recorded, never notified, and some fire for good
  // (HostBatteryTempNotMeasured), so they would hold the wall amber forever.
  // Null while the alerts cannot be trusted: no fresh answer, or Watchdog
  // silent, which means nothing is checking the rules.
  function sorted() {
    const all = fresh("alerts") ? firing() : [];
    if (!all.some((a) => a.metric.alertname === "Watchdog")) return null;
    const faults = all.filter((a) => a.metric.alertname !== "Watchdog" && a.metric.severity !== "info").sort(byRank);
    return {
      needs: faults.filter((a) => !clearsOf(a.metric)),
      waits: faults.filter((a) => clearsOf(a.metric)),
      info: all.filter((a) => a.metric.severity === "info").length,
    };
  }

  function renderAlerts() {
    const body = $("alerts-body");
    const verdict = $("verdict");
    body.replaceChildren();
    $("waiting").replaceChildren();
    const say = (state, text) => {
      verdict.dataset.state = state;
      verdict.textContent = text;
    };
    const broken = (title, why) => {
      const b = el("div", "broken", title);
      b.append(el("small", null, why));
      body.append(b);
    };

    if (!fresh("alerts")) {
      say("broken", "No answer");
      broken("The monitoring isn't answering",
        "The wall has no recent answer from Prometheus, so nothing here about the lab can be trusted.");
      return;
    }
    const now = sorted();
    if (!now) {
      say("broken", "Alerts have stopped");
      broken("Nothing is checking for trouble", "Prometheus answers, but Watchdog is silent: its rules are not running, so quiet means nothing.");
      return;
    }

    // Grouped by host, worst host first: several alerts on one host usually
    // share a cause (triage-a-warning.md, Before anything else), so one host
    // is one thing to do.
    const groups = new Map();
    for (const a of now.needs) {
      const w = whereOf(a.metric) || "the lab";
      if (!groups.has(w)) groups.set(w, []);
      groups.get(w).push(a);
    }
    const ranked = [...groups.entries()].sort((x, y) => byRank(x[1][0], y[1][0]) || y[1].length - x[1].length);

    // The header's one line, read from the doorway: how many things want a
    // person, not how many rules fired.
    const critical = now.needs.some((a) => a.metric.severity === "critical");
    if (ranked.length) say(critical ? "critical" : "warning", ranked.length === 1 ? "1 thing needs you" : `${ranked.length} things need you`);
    else say("ok", now.waits.length ? "Nothing needs you" : "All quiet");

    if (!ranked.length) {
      const q = el("div", "quiet", now.waits.length ? "Nothing, for now" : "Nothing. All quiet.");
      for (const line of labLines()) q.append(line);
      if (now.info) q.append(el("small", null, `${now.info} noted for the record, nothing to do`));
      body.append(q);
    }
    for (const [where, list] of ranked) {
      const m = list[0].metric;
      const row = el("div", `al ${m.severity || ""}`);
      row.append(el("b", null, `${where}: ${saysOf(m)}`));
      // Under it: what else is wrong there, or what the job that failed is
      // for, and for how long.
      // Two disks filling on one host read the same, so what reads the same
      // is counted, never folded away without a word.
      const same = new Map();
      for (const a of list) same.set(saysOf(a.metric), (same.get(saysOf(a.metric)) || 0) + 1);
      const first = same.get(saysOf(m));
      const others = [...same].filter(([t]) => t !== saysOf(m)).map(([t, n]) => (n > 1 ? `${t} (${n} of these)` : t));
      const job = guide.jobs[m.homelab_job];
      const why = others.length ? `Also: ${others.join("; ")}` : job ? `Its work: ${job}` : "";
      const line = [first > 1 ? `${first} of these` : "", aged(list), why].filter(Boolean).join(" · ");
      if (line) row.append(el("small", "why", line));
      // The title has just named the host, so the step needn't again.
      const step = stepOf(m).replace(`On ${where}: `, "");
      if (step) row.append(el("small", "do", `Do: ${step}`));
      body.append(row);
    }
    renderWaiting(now.waits);
    fitAlerts();
  }
  // Last of all in a round, once every panel in the column has its height.
  const fitAlerts = () => fitList($("alerts-body"), "al");

  // What asks nothing of anyone: the alerts that end by themselves, and what
  // the map has seen stop too lately for its alert to have fired.
  function renderWaiting(waits) {
    const box = $("waiting");
    if (waits.length) {
      const row = el("div", "al wait");
      row.append(el("b", null, `Clearing on ${waits.length === 1 ? "its" : "their"} own: ${waits.length}`));
      const where = [...new Set(waits.map((a) => whereOf(a.metric)).filter(Boolean))].join(", ");
      const why = [...new Set(waits.map((a) => clearsOf(a.metric)))].join(" ");
      row.append(el("small", null, [where, why].filter(Boolean).join(" · ")));
      box.append(row);
    }
    const seen = justSeen();
    if (seen.length) {
      const row = el("div", "al wait");
      row.append(el("b", null, seen.length > 2 ? `${seen.length} machines just went quiet` : `${seen.join(" and ")} just went quiet`));
      row.append(el("small", null, "An alert follows if it lasts."));
      box.append(row);
    }
  }

  // ---------- incident takeover: a critical alert fills the middle ----------
  // A critical alert is the one thing on the wall that wants a person now,
  // so it covers every card but the header and the status bar: the clock and
  // each source's age stay in view. It names the oldest critical, since
  // several at once usually share a cause and the first to fire is nearest it
  // (triage-a-critical-alert.md), and says how long it has been active.
  //
  // Nothing takes over when the alerts answer is stale or Watchdog is silent:
  // the verdict already says so, and an old critical is not a current one.
  // The age is from ALERTS_FOR_STATE ("alert_since"), matched on every
  // label the two series share; an alert with no `for:` has none.
  function sinceOf(m) {
    if (Number.isFinite(m.__since)) return m.__since;
    if (!fresh("alert_since")) return NaN;
    const same = (s) => Object.keys(m).every((k) => k.startsWith("__") || k === "alertstate" || s.metric[k] === m[k]);
    const hit = (answers.alert_since || []).find(same);
    return hit ? num(hit) * 1000 : NaN;
  }
  function renderTakeover() {
    const box = $("takeover");
    const all = fresh("alerts") ? firing() : [];
    const watchdog = all.some((a) => a.metric.alertname === "Watchdog");
    const crit = watchdog ? all.filter((a) => a.metric.severity === "critical") : [];
    box.replaceChildren();
    box.hidden = crit.length === 0;
    stage.classList.toggle("incident", crit.length > 0);
    if (!crit.length) return;

    const key = (a) => {
      const t = sinceOf(a.metric);
      return Number.isFinite(t) ? t : Infinity;
    };
    // "Oldest" only when every critical has an age; otherwise the order is
    // Prometheus's and claims nothing.
    const allAged = crit.every((a) => Number.isFinite(key(a)));
    const first = allAged ? crit.slice().sort((a, b) => key(a) - key(b))[0] : crit[0];
    const m = first.metric;
    const where = whereOf(m);

    const which = allAged ? "oldest" : "one";
    box.append(el("div", "lbl", crit.length > 1 ? `Critical · ${which} of ${crit.length}` : "Critical"));
    box.append(el("div", "to-name", `${where ? `${where}: ` : ""}${saysOf(m)}`));
    box.append(el("div", "to-where", m.alertname));
    const facts = el("div", "to-facts");
    const t = sinceOf(m);
    if (Number.isFinite(t)) {
      const at = new Date(t);
      const h = at.getHours();
      const clock = `${h % 12 || 12}:${String(at.getMinutes()).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
      facts.append(el("div", null, `active ${ago(Math.max(0, (Date.now() - t) / 1000))}, since ${clock}`));
    }
    box.append(facts);
    // What to do first, and where the rest is: the guide's, so the wall
    // carries no link it cannot open. The phone's notification has the link.
    const step = stepOf(m);
    if (step) box.insertBefore(el("div", "to-do", `Do: ${step}`), facts);
    const g = guide.alerts[m.alertname];
    facts.append(el("div", null, g && g.runbook_title
      ? `Runbook: ${g.runbook_title}`
      : "Its runbook is linked from the notification and in Alertmanager."));
  }

  // ---------- lab depth: backups and patches, while nothing needs anyone ----------
  // An age in words, short: "40 min", "5 h", "12 d".
  const ago = (s) => (s < 5400 ? `${Math.max(1, Math.round(s / 60))} min`
    : s < 172800 ? `${Math.round(s / 3600)} h` : `${Math.round(s / 86400)} d`);
  function labLines() {
    const lines = [];
    const part = (line, text, warn) => {
      if (line.childElementCount) line.append(el("span", "sep", " · "));
      line.append(el("span", warn ? "warn" : null, text));
    };
    if (fresh("backups")) {
      // One entry per job: its last success, allowance and last exit.
      const jobs = new Map();
      for (const r of answers.backups || []) {
        const j = jobs.get(r.metric.homelab_job) || {};
        j[r.metric.__name__] = Number(r.value[1]);
        j.now = Number(r.value[0]);
        jobs.set(r.metric.homelab_job, j);
      }
      // The worst of a kind. A job that has never succeeded comes first:
      // run-scheduled.sh writes a success time of 0 after a first run that
      // failed, and install-timers.sh declares an allowance before any run.
      // Then a failed last run, then how much of its allowance each has used:
      // a fortnightly backup at six days is fresher than a nightly one at two.
      const worst = (test) => {
        let w = null;
        for (const [name, j] of jobs) {
          if (!test(name)) continue;
          const last = j.homelab_job_last_success_timestamp_seconds || 0;
          const never = last <= 0;
          const age = never ? Infinity : j.now - last;
          const share = never ? Infinity : j.homelab_job_max_age_seconds ? age / j.homelab_job_max_age_seconds : 0;
          const failed = (j.homelab_job_last_exit_code || 0) !== 0;
          const rank = never ? 2 : failed ? 1 : 0;
          if (!w || rank > w.rank || (rank === w.rank && share > w.share)) w = { age, share, failed, never, rank };
        }
        return w;
      };
      const line = el("small");
      for (const [label, test] of [
        ["Backups", (n) => n.startsWith("backup-")],
        ["tested", (n) => n.startsWith("verify-backups")],
        ["off-site", (n) => n === "offsite-copy"],
      ]) {
        const w = worst(test);
        if (!w) continue;
        const text = w.never ? `${label}: none yet` : w.failed ? `${label} failed` : `${label} ${ago(w.age)}`;
        part(line, text, w.never || w.failed || w.share > 1);
      }
      if (line.childElementCount) lines.push(line);
    }
    if (fresh("patches")) {
      // A fresh answer can still be empty, or carry one family and not the
      // other. "None" is said only of a family some host reports; one no host
      // reports is left out, and with neither the line goes.
      let updates = 0;
      const updating = new Set();
      const reboot = [];
      const seen = new Set();
      for (const r of answers.patches || []) {
        seen.add(r.metric.__name__);
        const v = num(r);
        if (!(v > 0)) continue;
        if (r.metric.__name__ === "homelab_reboot_required") reboot.push(r.metric.instance);
        else { updates += v; updating.add(r.metric.instance); }
      }
      const line = el("small");
      if (seen.has("homelab_apt_security_upgrades_pending")) {
        part(line, updates ? `${updates} security update${updates === 1 ? "" : "s"} on ${updating.size} host${updating.size === 1 ? "" : "s"}`
          : "No security updates", updates > 0);
      }
      if (seen.has("homelab_reboot_required")) {
        part(line, reboot.length ? `reboot ${reboot.sort().join(", ")}` : "no reboots", reboot.length > 0);
      }
      if (line.childElementCount) lines.push(line);
    }
    return lines;
  }

  // ---------- promises: the controls catalogue in plain words ----------
  // One bar per control that Prometheus can prove: a timer job, a scheduled
  // workflow or a person's proof (controls/controls.yaml). A control proven by
  // a required check has no series, since every merge proves it, and so no
  // bar. homelab_control_window_used_ratio is the share of its window a
  // control has used, +Inf for evidence that never reported.
  function controlRows() {
    const by = new Map();
    for (const r of answers.controls || []) {
      const id = String(r.metric.control || "");
      if (!id) continue;
      const c = by.get(id) || { id, proven: false, used: NaN, last: 0 };
      if (r.metric.__name__ === "homelab_control_proven") c.proven = num(r) === 1;
      else if (r.metric.__name__ === "homelab_control_window_used_ratio") c.used = num(r);
      else c.last = num(r);
      by.set(id, c);
    }
    return [...by.values()].sort((a, b) => a.id.localeCompare(b.id));
  }
  // Kept, close to running out (past 90% of its window), or broken. A ratio
  // that is missing or not a number counts as broken, never as kept.
  const keptOf = (c) => (!c.proven || !(c.used <= 1) ? "broken" : c.used > 0.9 ? "near" : "kept");
  const dated = (t) => {
    const d = new Date(t * 1000);
    return `${months[d.getMonth()].slice(0, 3)} ${d.getDate()}`;
  };
  function renderPromises() {
    const box = $("promises");
    const rows = fresh("controls") ? controlRows() : [];
    box.replaceChildren();
    if (!rows.length) {
      $("h-promises").textContent = "Promises";
      box.append(el("p", null, "Can't be read right now."));
      return;
    }
    const broken = rows.filter((c) => keptOf(c) === "broken");
    const near = rows.filter((c) => keptOf(c) === "near");
    $("h-promises").textContent = `Promises: ${rows.length - broken.length} of ${rows.length} kept`;
    const bars = el("div", "bars");
    bars.setAttribute("aria-hidden", "true");
    for (const c of rows) bars.append(el("i", { broken: "broken-promise", near: "near", kept: "" }[keptOf(c)]));
    box.append(bars);
    const first = broken[0] || near[0];
    if (!first) return;
    // The first one in full; any others are counted, and their bars show.
    const about = guide.controls[first.id] || { claim: first.id, by: [] };
    const p = el("p");
    p.append(el("b", null, about.claim));
    const by = about.by.length === 1 ? ` by ${about.by[0]}` : "";
    const when = !(first.last > 0) ? "Not proven yet."
      : broken.length ? `Last proven ${dated(first.last)}${by}.` : `Due to be proven again${by}.`;
    const more = (broken.length || near.length) - 1;
    p.append(` ${when}${more > 0 ? ` And ${more} more.` : ""}`);
    box.append(p);
  }

  // ---------- the kingdom map (ADR-0235, ADR-0244) ----------
  // Drawn by the kingdom page's own files, served here under kingdom/, and
  // judged by its own rules (state.js). They are loaded by hand, and tried
  // again until they come, so a wall without them still shows everything else.
  let kingdom = null;
  async function loadKingdom() {
    try {
      const [draw, state, res] = await Promise.all([
        import("./kingdom/draw.js"), import("./kingdom/state.js"),
        fetch("kingdom/map.json", { cache: "no-cache", signal: AbortSignal.timeout(FETCH_MS) }),
      ]);
      if (!res.ok) throw new Error(`map.json: ${res.status}`);
      const map = await res.json();
      const svg = $("kingdom");
      svg.replaceChildren();
      draw.drawMap(svg, map);
      svg.setAttribute("viewBox", "0 20 1960 1220");
      // A ring at the foot of each building, for the ones in trouble.
      for (const id in map.buildings) {
        const g = $(`n-${id}`);
        const hit = g.querySelector(".hit");
        const ring = document.createElementNS("http://www.w3.org/2000/svg", "ellipse");
        ring.setAttribute("class", "mark");
        ring.setAttribute("cy", String(id === "morpheus" ? 84 : hit.height.baseVal.value - 58));
        ring.setAttribute("rx", "88");
        ring.setAttribute("ry", "46");
        g.prepend(ring);
      }
      kingdom = { map, gaze: draw.gaze, spot: draw.spot, read: state.read };
      $("map-note").hidden = true;
      render();
    } catch (_) {
      $("map-note").textContent = "The map couldn't load. Trying again.";
      $("map-note").hidden = false;
      setTimeout(loadKingdom, POLL_MS);
    }
  }
  function readKingdom() {
    const asked = {};
    for (const n of ["alerts", ...KINGDOM]) if (lastOk[n]) asked[n] = { at: lastOk[n], rows: answers[n] };
    if (lastOk["am:alerts"]) asked["am:alerts"] = { at: lastOk["am:alerts"], rows: answers["am:alerts"] };
    return kingdom.read(kingdom.map, { answers: asked, contact, hosts: guide.hosts, now: Date.now() });
  }
  const stopped = (b) => b.state === "silent" || b.state === "off";
  // Buildings that have stopped with no alert about them yet.
  function justSeen() {
    if (!kingdom) return [];
    const { buildings } = readKingdom();
    return Object.keys(buildings).filter((id) => stopped(buildings[id]) && !buildings[id].alerts.length)
      .map((id) => kingdom.map.buildings[id].label);
  }
  // Written only where it changed: the drawing is big, and the Pi repaints
  // whatever is touched.
  const setClass = (e, cls) => {
    if (e.getAttribute("class") !== cls) e.setAttribute("class", cls);
  };
  function renderMap() {
    if (!kingdom) return;
    const now = readKingdom();
    document.body.dataset.mood = now.mood;
    let first = null;
    for (const id in now.buildings) {
      const b = now.buildings[id];
      const wants = b.alerts.filter((m) => !clearsOf(m));
      const sick = (b.sick || []).length > 0;
      const named = stopped(b) || wants.length > 0 || sick;
      const level = wants.some((m) => m.severity === "critical") ? "bad" : named ? "warn" : "";
      if (named && (!first || level === "bad")) first = id;
      const cls = `${b.state} ${level} ${named ? "named" : ""}`;
      setClass($(`n-${id}`), `node ${cls}`);
      setClass($(`t-${id}`), `tag-of ${cls}`);
      const word = $(`t-${id}`).querySelector(".word");
      const text = stopped(b) ? b.tag : sick && !wants.length ? "service down" : "";
      if (word.textContent !== text) word.textContent = text;
    }
    const lit = (id) => now.buildings[id].state === "on";
    setClass($("wallfront"), `node ${now.buildings.morpheus.state}`);
    clearSigns();
    for (const l of document.querySelectorAll("[data-to]")) l.classList.toggle("still", !l.dataset.to.split(" ").some(lit));
    document.querySelector(".map").classList.toggle("worried", first !== null);
    // morpheus looks at the worst of it.
    if (first && first !== "morpheus") kingdom.gaze(...kingdom.spot[first]);
    else $("eye").style.transform = "";
    strangers = now.strangers;
  }
  // A district's sign steps aside for a name that would be written over it.
  function clearSigns() {
    const names = [...document.querySelectorAll(".tag-of.named .nm")].map((e) => e.getBoundingClientRect());
    for (const sign of document.querySelectorAll(".zone")) {
      const z = sign.getBoundingClientRect();
      sign.classList.toggle("hid", names.some((n) => n.left < z.right && n.right > z.left && n.top < z.bottom && n.bottom > z.top));
    }
  }
  let strangers = []; // machines the lab lists and the map does not draw

  // ---------- internet and power, for the row at the foot ----------
  // The last speed test. Amber below the bars internet.rules.yaml alerts on
  // (400 down, 100 up, in Mbit/s), and when the newest test is older than 90
  // minutes, SpeedtestStale's mark: the tracker runs every 30.
  const mbps = (bits) => (bits >= 100e6 ? Math.round(bits / 1e6) : (bits / 1e6).toFixed(1));
  const SLOW = { download: 400e6, upload: 100e6 };
  const TEST_STALE_S = 90 * 60;
  function internetItem() {
    if (fresh("internet") && num((answers.internet || [])[0]) === 0) return homeItem("Internet", "down", "alert");
    const st = fresh("speedtest") ? answers.speedtest || [] : [];
    const metric = (n) => st.find((r) => r.metric.__name__ === `speedtest_tracker_${n}`);
    if (st.some((r) => r.metric.status && r.metric.status !== "completed")) return homeItem("Internet", "last test failed", "warn");
    const [down, up] = [metric("download_bits"), metric("upload_bits")];
    if (!down || !up) return homeItem("Internet", "—", "unknown");
    const at = fresh("speedtest_at") ? num((answers.speedtest_at || [])[0]) : NaN;
    const old = !(Date.now() / 1000 - at <= TEST_STALE_S);
    const slow = num(down) < SLOW.download || num(up) < SLOW.upload;
    const speed = `${mbps(num(down))} down · ${mbps(num(up))} up`;
    return homeItem("Internet", old ? `${speed} · old test` : speed, old || slow ? "warn" : "", old || slow ? 0 : 1, `${mbps(num(down))} down`);
  }
  function powerItem() {
    const ups = new Map(fresh("ups") ? (answers.ups || []).map((r) => [r.metric.__name__, num(r)]) : []);
    if (!ups.has("upsSecondsOnBattery")) return homeItem("UPS", "—", "unknown");
    if (!(ups.get("upsSecondsOnBattery") > 0)) return homeItem("UPS", "mains", "", 2);
    const left = ups.has("upsEstimatedMinutesRemaining") ? ` · ${Math.round(ups.get("upsEstimatedMinutesRemaining"))} min left` : "";
    return homeItem("UPS", `ON BATTERY${left}`, "alert", 0, "BATTERY");
  }

  // ---------- status bar: only the sources that have fallen behind ----------
  // Each group is a set of answers; a group whose oldest answer is past
  // STALE_MS is named, amber, with its age, and red past three times that or
  // when it never answered. With every group live, one quiet line says so.
  function age(ms) {
    const s = Math.round(ms / 1000);
    return s < 90 ? `${s}s` : `${Math.round(s / 60)} min`;
  }
  function renderStatus() {
    const bar = $("status");
    bar.replaceChildren();
    const groups = [
      ["alerts", ["alerts", "alert_since"]],
      ["alertmanager", AM.map((n) => `am:${n}`)],
      ["map", KINGDOM],
      ["internet", ["speedtest", "speedtest_at"]],
      ["power", ["ups"]],
      ["house", HOUSE.map((n) => `ha:${n}`)],
      ["calendar", ["ha:today"]],
      ["cards", CARDS.map((n) => `ha:${n}`)],
      ["lab", ["backups", "patches", "controls"]],
    ];
    // Sources that say the same thing share one entry, so a dead Prometheus
    // is one line of names and not a row too long for the screen.
    const late = new Map();
    const note = (cls, text, label) => {
      const at = late.get(text) || { cls, labels: [] };
      at.labels.push(label);
      late.set(text, at);
    };
    for (const [label, names] of groups) {
      const oldest = Math.min(...names.map((n) => lastOk[n] ?? 0));
      // HA answers for a calendar it cannot read, with the state
      // "unavailable" (an expired Google sign-in, most often). That answer is
      // fresh and still says nothing, so it shows as dead.
      if (label === "calendar" && oldest && states.today && states.today.state === "unavailable") note("dead", "unavailable", label);
      else if (!oldest) note("dead", "no answer yet", label);
      else {
        const ms = Date.now() - oldest;
        if (ms >= STALE_MS) note(ms >= 3 * STALE_MS ? "dead" : "stale", `${age(ms)} old`, label);
      }
    }
    for (const [text, { cls, labels }] of late) bar.append(el("span", `src ${cls}`, `${labels.join(", ")} · ${text}`));
    if (!late.size) bar.append(el("span", "src", "all sources live"));
    if (strangers.length) bar.append(el("span", null, `not on the map: ${strangers.join(", ")}`));
    const t = (answers.pi_temp || [])[0];
    bar.append(el("span", "push", `heimdall · ${fresh("pi_temp") && t ? `${num(t).toFixed(0)}°C` : "—"}`));
  }

  // ---------- weather (header) ----------
  const CONDITIONS = {
    "clear-night": "Clear", cloudy: "Cloudy", exceptional: "Severe weather", fog: "Fog",
    hail: "Hail", lightning: "Lightning", "lightning-rainy": "Thunderstorms",
    partlycloudy: "Partly cloudy", pouring: "Heavy rain", rainy: "Rain",
    snowy: "Snow", "snowy-rainy": "Sleet", sunny: "Sunny", windy: "Windy",
    "windy-variant": "Windy",
  };
  function renderWeather() {
    const w = states.weather;
    if (!haFresh("weather")) {
      $("wx-temp").textContent = "—";
      $("wx-cond").textContent = "—";
      $("wx-sub").textContent = "";
      $("wx-sub2").textContent = "";
      return;
    }
    const a = w.attributes || {};
    const unit = a.temperature_unit || "°";
    $("wx-temp").textContent = a.temperature !== undefined ? `${Math.round(a.temperature)}${unit.startsWith("°") ? "°" : unit}` : "—";
    $("wx-cond").textContent = CONDITIONS[w.state] || w.state;

    // Line one: the day ahead, from sensor.wall_weather when it answers, the
    // present's humidity when it does not. Line two: the next sun event and
    // the wind.
    const f = haFresh("forecast") ? states.forecast.attributes || {} : null;
    const line1 = [];
    const line2 = [];
    const deg = (v) => `${Math.round(Number(v))}°`;
    if (f && f.high != null && f.low != null) line1.push(`H ${deg(f.high)} · L ${deg(f.low)}`);
    else if (a.humidity !== undefined) line1.push(`${Math.round(a.humidity)}% humidity`);
    if (f && f.rain_at) {
      const at = new Date(f.rain_at);
      line1.push(at <= new Date() ? "rain now" : `rain by ${hm(at)}`);
    }
    if (f) {
      // Whichever comes first, so the line always says what is next. The
      // sensor is up to fifteen minutes old, so a time already past is
      // dropped rather than shown as next.
      const now = new Date();
      const sun = [["sunrise", f.next_rising], ["sunset", f.next_setting]]
        .filter(([, t]) => t)
        .map(([k, t]) => [k, new Date(t)])
        .filter(([, t]) => t > now)
        .sort((x, y) => x[1] - y[1]);
      if (sun.length) line2.push(`${sun[0][0]} ${hm(sun[0][1])}`);
    }
    if (a.wind_speed !== undefined) line2.push(`wind ${Math.round(a.wind_speed)} ${a.wind_speed_unit || ""}`.trim());
    $("wx-sub").textContent = line1.join(" · ");
    $("wx-sub2").textContent = line2.join(" · ");
  }

  // ---------- home row ----------
  // Quiet when all is shut: each item says so in neutral text. An open door
  // or window turns its item amber; a triggered alarm turns it red.
  const ALARM = {
    disarmed: ["Disarmed", ""], armed_home: ["Home", ""], armed_away: ["Away", ""],
    armed_night: ["Night", ""], arming: ["Arming", "warn"], pending: ["Entry delay", "alert"],
    triggered: ["TRIGGERED", "alert"],
  };
  // `drop` marks an item the row may leave out when it runs out of width:
  // the higher, the sooner it goes. Unmarked items always stay. `compact` is
  // a shorter value an item that always stays may fall back to.
  function homeItem(label, value, cls, drop, compact) {
    const span = el("span", `item ${cls || ""}`, label);
    span.append(el("b", null, value));
    if (drop) span.dataset.drop = String(drop);
    if (compact) span.dataset.compact = compact;
    return span;
  }
  // A crowded row first shortens its quiet items, then loses the ones it may,
  // whole, never half a word. If the warnings are still too wide, each says how
  // many instead of which ("6 open"), so no warning is ever clipped.
  function fitRow(row) {
    const over = () => row.scrollWidth > row.clientWidth + 2;
    const quiet = (e) => !e.classList.contains("warn") && !e.classList.contains("alert");
    const shorten = (items) => {
      for (const item of items) {
        if (!over()) return;
        item.querySelector("b").textContent = item.dataset.compact;
      }
    };
    const all = (q) => [...row.querySelectorAll(q)];
    shorten(all("[data-compact]").filter(quiet));
    for (const item of all("[data-drop]").sort((a, b) => b.dataset.drop - a.dataset.drop)) {
      if (!over()) return;
      item.remove();
    }
    shorten(all("[data-compact]").filter((e) => !quiet(e)));
  }
  function openOf(list) {
    let unknown = false;
    const open = [];
    for (const [name, label] of list) {
      if (!haFresh(name)) { unknown = true; continue; }
      if (states[name].state === "on") open.push(label);
    }
    return { open, unknown };
  }
  function renderHome() {
    const row = $("home");
    row.replaceChildren();
    row.append(internetItem(), powerItem());

    if (haFresh("alarm")) {
      const [text, cls] = ALARM[states.alarm.state] || [states.alarm.state, "warn"];
      row.append(homeItem("Alarm", text, cls));
    } else {
      row.append(homeItem("Alarm", "—", "unknown"));
    }

    // Only while presence.yaml has marked the house empty. Off, or
    // unreadable, it says nothing: the alarm's mode is the item that must
    // never be missing, and it is already there.
    if (haFresh("house_empty") && states.house_empty.state === "on") {
      row.append(homeItem("House", "empty"));
    }

    // Doors and windows share one item: all shut is one fact, and the row
    // needs the room. What is open is named, a window as "Left window".
    const doors = openOf(DOORS);
    const wins = openOf(WINDOWS);
    const open = [...doors.open, ...wins.open.map((w) => `${w} window`)];
    if (open.length) row.append(homeItem("Open", open.join(", "), "warn", 0, `${open.length} doors & windows`));
    else if (doors.unknown || wins.unknown) row.append(homeItem("Doors", "—", "unknown"));
    else row.append(homeItem("Doors", "closed"));

    // The hallway thermostat. Its own alerts are thermostat.yaml's; this is
    // the reading, then what it is set to: "68° · 45% · heat to 70", or a
    // range in heat_cool, and "away" while presence.yaml holds it there. A
    // crowded row falls back to the reading and the target alone.
    if (haFresh("thermostat")) {
      const t = states.thermostat.attributes || {};
      const mode = states.thermostat.state;
      const deg = (v) => `${Math.round(Number(v))}°`;
      const bits = [];
      if (t.current_temperature != null) bits.push(deg(t.current_temperature));
      if (t.current_humidity != null) bits.push(`${Math.round(t.current_humidity)}%`);
      let target = "";
      if (mode === "heat_cool" && t.target_temp_low != null && t.target_temp_high != null) {
        target = `${deg(t.target_temp_low)}–${deg(t.target_temp_high)}`;
      } else if ((mode === "heat" || mode === "cool") && t.temperature != null) {
        target = deg(t.temperature);
      }
      const doing = t.hvac_action === "heating" ? "heating to" : t.hvac_action === "cooling" ? "cooling to"
        : mode === "heat" ? "heat to" : mode === "cool" ? "cool to" : "set";
      if (mode === "off") bits.push("off");
      else if (target) bits.push(`${doing} ${target}`);
      if (t.preset_mode === "away") bits.push("away");
      const compact = [bits[0], target && mode !== "off" ? `→ ${target}` : ""].filter(Boolean).join(" ");
      row.append(homeItem("Inside", bits.length ? bits.join(" · ") : "—", bits.length ? "" : "unknown",
        0, bits.length > 1 ? compact : undefined));
    } else {
      row.append(homeItem("Inside", "—", "unknown"));
    }

    // The Litter-Robot, always: "ok", what it wants in amber, or "—" when it
    // cannot be read, so an outage never looks like all is well.
    if (!haFresh("litter")) {
      row.append(homeItem("Litter-Robot", "—", "unknown"));
    } else if (states.litter.state === "attention") {
      const needs = (states.litter.attributes || {}).needs || [];
      row.append(homeItem("Litter-Robot", needs.length ? needs.join(", ") : "needs a look", "warn", 0,
        needs.length > 1 ? `${needs.length} things` : undefined));
    } else {
      row.append(homeItem("Litter-Robot", "ok"));
    }
    fitRow(row);
  }

  // ---------- today: the calendar ----------
  // Events come as HA wrote them: an all-day event's start is a date
  // ("2026-11-18"), which Date would read as UTC midnight, so it is split by
  // hand into local midnight. Anything else is an ISO time with its offset.
  const localDay = (s) => { const [y, m, d] = s.split("-").map(Number); return new Date(y, m - 1, d); };
  const evStart = (e) => (e.all_day ? localDay(e.start) : new Date(e.start));
  const evEnd = (e) => (e.all_day ? localDay(e.end) : new Date(e.end));
  const hm = (d) => {
    const h = d.getHours();
    return `${h % 12 || 12}:${String(d.getMinutes()).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
  };
  const shortDays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
  const midnight = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
  // Whole days from today's midnight to the event's start: 0 today (or
  // earlier, for something still going), 1 tomorrow, and so on.
  const dayOf = (e, now) => Math.max(0, Math.round((midnight(evStart(e)) - midnight(now)) / 86_400_000));

  function eventRow(e, now, later, places) {
    const start = evStart(e);
    const going = start <= now;
    const cls = `ev${going && !e.all_day ? " now" : ""}${later ? " later" : ""}`;
    const row = el("div", cls);
    const t = e.all_day ? "All day" : going ? "Now" : hm(start);
    row.append(el("span", "t", t), el("span", "what", String(e.title || "Busy")));
    if (e.location && places) row.append(el("span", "where", String(e.location)));
    return row;
  }

  // The sensor is up to five minutes old, so drop what has ended since.
  function upcoming(now) {
    if (!haFresh("today")) return null;
    return ((states.today.attributes || {}).events || [])
      .filter((e) => evEnd(e) > now)
      .sort((a, b) => evStart(a) - evStart(b));
  }

  // Today and tomorrow in full; then the rest of the week, one dim line per
  // event under its day, for as long as the box has room. fitList takes the
  // overflow from the far end, so the week shortens before today does.
  function renderToday(places = true) {
    const box = $("today");
    box.replaceChildren();
    const now = new Date();
    const evs = upcoming(now);
    if (!evs) {
      box.append(el("div", "none", "—"));
      return;
    }
    const byDay = new Map();
    for (const e of evs) {
      const d = dayOf(e, now);
      if (!byDay.has(d)) byDay.set(d, []);
      byDay.get(d).push(e);
    }

    const todays = byDay.get(0) || [];
    if (todays.length) for (const e of todays) box.append(eventRow(e, now, false, places));
    else box.append(el("div", "none", "Nothing else today"));
    for (const d of [...byDay.keys()].filter((k) => k > 0).sort((a, b) => a - b)) {
      const date = new Date(now.getFullYear(), now.getMonth(), now.getDate() + d);
      box.append(el("div", "day", d === 1 ? "Tomorrow" : `${shortDays[date.getDay()]} ${date.getDate()}`));
      for (const e of byDay.get(d)) box.append(eventRow(e, now, d > 1, places));
    }

    fitList(box, "ev");
    // Too little room for even one event: the places go, and it fits again.
    if (places && evs.length && !box.querySelector(".ev")) renderToday(false);
  }

  // ---------- the countdown to the next timed event, on the heading ----------
  // Only today's: amber inside fifteen minutes.
  function renderNext() {
    const now = new Date();
    const next = (upcoming(now) || []).find((e) => !e.all_day && evStart(e) > now);
    const h = $("h-today");
    h.textContent = "Today";
    if (!next || dayOf(next, now) !== 0) return;
    const mins = Math.max(0, Math.round((evStart(next) - now) / 60_000));
    h.append(" · ", el("span", mins <= 15 ? "soon" : null, `next in ${until(evStart(next))}`));
  }

  // ---------- context: one card, whichever matters now ----------
  // In order of precedence. The first whose `when` is true gets the card; the
  // others that are also true are named beside its title, so nothing that
  // matters is hidden without a word. The last entry always applies, so the
  // card is never empty. Each card's source is a wall_*.yaml package in Home
  // Assistant, and a card stays hidden while its source is unavailable.
  const MIN = 60_000;
  const attrs = (name) => (haFresh(name) && states[name].attributes) || {};
  const until = (t) => {
    const m = Math.round((t - Date.now()) / MIN);
    return m < 60 ? `${m} min` : `${Math.floor(m / 60)} h ${m % 60} min`;
  };
  const dayAt = (t) => {
    const d = dayOf({ all_day: false, start: t.toISOString() }, new Date());
    return d === 0 ? hm(t) : d === 1 ? `tomorrow ${hm(t)}` : `${shortDays[t.getDay()]} ${hm(t)}`;
  };
  function hero(box, text, cls) { box.append(el("div", `ctx-hero ${cls || ""}`, text)); }
  // One line under the hero, however many parts a card gives it.
  function sub(box, text) {
    if (!text) return;
    const line = box.querySelector(".ctx-sub");
    if (line) line.append(` · ${text}`);
    else box.append(el("div", "ctx-sub", text));
  }

  // Commute: from an hour before it is time to leave until the event starts.
  function commuteLive() {
    if (!haFresh("commute") || states.commute.state === "none") return false;
    const a = attrs("commute");
    if (!a.leave_by || !a.start) return false;
    const now = Date.now();
    return now >= new Date(a.leave_by) - 60 * MIN && now < new Date(a.start);
  }
  function renderCommute(box) {
    const a = attrs("commute");
    const leave = new Date(a.leave_by);
    const late = leave <= Date.now();
    hero(box, late ? "Leave now" : `Leave in ${until(leave)}`,
      late ? "alert" : leave - Date.now() <= 10 * MIN ? "warn" : "");
    sub(box, `${String(a.title || "Next event")} · ${hm(new Date(a.start))}`);
    sub(box, [`${states.commute.state} min drive`, a.route ? `via ${a.route}` : ""].filter(Boolean).join(" · "));
  }

  // Shabbat or Yom Tov: from six hours before candle lighting to havdalah.
  function shabbatLive() {
    if (!haFresh("shabbat")) return false;
    const candles = new Date(states.shabbat.state);
    const havdalah = new Date(attrs("shabbat").havdalah);
    const now = Date.now();
    return !isNaN(candles) && !isNaN(havdalah) && now < havdalah && candles - now <= 6 * 60 * MIN;
  }
  function renderShabbat(box) {
    const a = attrs("shabbat");
    const candles = new Date(states.shabbat.state);
    const havdalah = new Date(a.havdalah);
    if (candles > Date.now()) {
      hero(box, `Candles ${hm(candles)}`, candles - Date.now() <= 60 * MIN ? "warn" : "");
      sub(box, `Havdalah ${dayAt(havdalah)}`);
    } else {
      hero(box, a.holiday ? "Chag sameach" : "Shabbat shalom");
      sub(box, `Havdalah ${dayAt(havdalah)}`);
    }
    sub(box, [a.parsha, a.hebrew_date].filter(Boolean).map(String).join(" · "));
  }

  // Trash: from 16:00 the evening before pickup until noon on the day.
  function trashLive() {
    if (!haFresh("trash")) return false;
    const day = localDay(states.trash.state);
    const now = new Date();
    const d = Math.round((day - midnight(now)) / 86_400_000);
    return (d === 1 && now.getHours() >= 16) || (d === 0 && now.getHours() < 12);
  }
  function renderTrash(box) {
    const today = Math.round((localDay(states.trash.state) - midnight(new Date())) / 86_400_000) === 0;
    hero(box, today ? "Pickup today" : "Bins out tonight");
    sub(box, attrs("trash").recycling ? "Trash and recycling" : "Trash only, no recycling");
  }

  // Deliveries: while a package wants someone to go and get it.
  function deliveriesLive() {
    return haFresh("deliveries") && Number(states.deliveries.state) > 0;
  }
  function renderDeliveries(box) {
    const a = attrs("deliveries");
    const lines = [
      ["Delivered", "delivered_today"], ["Ready for pickup", "ready_for_pickup"], ["Not delivered", "undelivered"],
    ].map(([label, key]) => {
      const names = Array.isArray(a[key]) ? a[key].map(String) : [];
      return [label, names, Math.max(Number(a[`${key}_count`]) || 0, names.length)];
    }).filter(([, , n]) => n > 0);
    if (!lines.length) return;
    const [first, , count] = lines[0];
    hero(box, `${count} ${first.toLowerCase()}`, first === "Not delivered" ? "warn" : "");
    for (const [label, names, n] of lines) {
      const rest = n - names.length;
      sub(box, `${label} · ${names.join(", ")}${rest > 0 ? ` +${rest} more` : ""}`);
    }
    if (Number(a.in_transit) > 0) sub(box, `${a.in_transit} on the way`);
  }

  // The to-do list, the default when it has anything on it.
  function todoLive() { return haFresh("todo") && Number(states.todo.state) > 0; }
  function renderTodo(box) {
    const items = attrs("todo").items || [];
    hero(box, String((items[0] || {}).title || "Something to do"));
    const more = (Number(states.todo.state) || 0) - 1;
    if (more > 0) sub(box, `and ${more} more`);
  }

  // Now playing: while any player labelled wall_media is.
  function mediaLive() { return haFresh("media") && states.media.state === "playing" && attrs("media").title; }
  function renderMedia(box) {
    const a = attrs("media");
    hero(box, String(a.title));
    sub(box, a.artist ? String(a.artist) : "");
    sub(box, a.app ? String(a.app) : "");
  }

  const CONTEXT = [
    { title: "Commute", short: "commute", when: commuteLive, render: renderCommute },
    { title: () => (attrs("shabbat").holiday ? String(attrs("shabbat").holiday) : "Shabbat"),
      short: "shabbat", when: shabbatLive, render: renderShabbat },
    { title: "Trash", short: "trash", when: trashLive, render: renderTrash },
    { title: "Packages", short: "packages", when: deliveriesLive, render: renderDeliveries },
    { title: "To-do", short: "to-do", when: todoLive, render: renderTodo },
    { title: "Now playing", short: "playing", when: mediaLive, render: renderMedia },
    { title: "Word of the day", short: "word", when: () => true, render: renderWord },
  ];

  // A static list, so nothing is fetched: one word a day, by day of the year.
  // Hebrew without niqqud, the transliteration, the meaning.
  const WORDS = [
    ["סבלנות", "savlanut", "patience"], ["שלום", "shalom", "peace; hello"],
    ["תודה", "todah", "thank you"], ["בוקר", "boker", "morning"],
    ["ערב", "erev", "evening"], ["לילה", "laylah", "night"],
    ["משפחה", "mishpachah", "family"], ["חבר", "chaver", "friend"],
    ["בית", "bayit", "home, house"], ["אהבה", "ahavah", "love"],
    ["שמחה", "simchah", "joy"], ["תקווה", "tikvah", "hope"],
    ["אמונה", "emunah", "faith"], ["חכמה", "chochmah", "wisdom"],
    ["אומץ", "ometz", "courage"], ["כבוד", "kavod", "respect, honour"],
    ["צדקה", "tzedakah", "charity, justice"], ["חסד", "chesed", "kindness"],
    ["אמת", "emet", "truth"], ["ברכה", "brachah", "blessing"],
    ["שבת", "Shabbat", "Sabbath, rest"], ["מנוחה", "menuchah", "rest"],
    ["עבודה", "avodah", "work"], ["מחשב", "machshev", "computer"],
    ["רשת", "reshet", "network"], ["שרת", "sharat", "server"],
    ["סיסמה", "sisma", "password"], ["מפתח", "mafteach", "key"],
    ["ענן", "anan", "cloud"], ["גשם", "geshem", "rain"],
    ["שמש", "shemesh", "sun"], ["ירח", "yareach", "moon"],
    ["כוכב", "kochav", "star"], ["ים", "yam", "sea"],
    ["הר", "har", "mountain"], ["עץ", "etz", "tree"],
    ["כלב", "kelev", "dog"], ["חתול", "chatul", "cat"],
    ["ספר", "sefer", "book"], ["מים", "mayim", "water"],
    ["לחם", "lechem", "bread"], ["קפה", "kafeh", "coffee"],
    ["זמן", "zman", "time"], ["שעה", "sha'ah", "hour"],
    ["יום", "yom", "day"], ["שבוע", "shavua", "week"],
    ["חודש", "chodesh", "month"], ["שנה", "shanah", "year"],
    ["לאט", "le'at", "slowly"], ["בסדר", "beseder", "okay, in order"],
    ["סבבה", "sababa", "great, cool"], ["תיקון", "tikkun", "repair"],
    ["דרך", "derech", "way, path"], ["שאלה", "she'elah", "question"],
    ["תשובה", "teshuvah", "answer; return"], ["התחלה", "hatchalah", "beginning"],
    ["כוח", "koach", "strength"], ["ביחד", "beyachad", "together"],
  ];
  function renderWord(box) {
    const now = new Date();
    const dayOfYear = Math.round((midnight(now) - new Date(now.getFullYear(), 0, 1)) / 86_400_000);
    const [he, tr, en] = WORDS[dayOfYear % WORDS.length];
    const w = el("div", "ctx-hero word", he);
    w.lang = "he";
    w.dir = "rtl";
    box.append(w);
    sub(box, `${tr} · ${en}`);
  }

  function renderContext() {
    const box = $("context");
    box.replaceChildren();
    const live = CONTEXT.filter((c) => c.when());
    const top = live[0];
    const title = typeof top.title === "function" ? top.title() : top.title;
    const rest = live.slice(1, -1).map((c) => c.short);
    $("h-context").textContent = rest.length ? `${title} · also ${rest.join(", ")}` : title;
    top.render(box);
  }

  function render() {
    renderWeather();
    renderHome();
    renderMap();
    renderContext();
    // The column from the bottom up: the alerts and the calendar fit
    // themselves to what the promises leave.
    renderPromises();
    $("today").replaceChildren();
    renderAlerts();
    renderToday();
    renderNext();
    renderTakeover();
    renderStatus();
  }

  async function poll() {
    await Promise.all([...QUESTIONS.map(ask), ...HA.map(askHa), ...AM.map(askAm)]);
    render();
  }

  render();
  loadGuide().then(render);
  loadKingdom();
  poll();
  setInterval(poll, POLL_MS);
  // Between polls, staleness is judged again on its own clock: an alerts
  // answer that has aged past STALE_MS takes the takeover down and turns the
  // verdict to "No answer" even if a poll is still waiting.
  setInterval(() => {
    renderMap();
    renderAlerts();
    renderToday();
    renderTakeover();
    renderStatus();
  }, 5_000);
  setTimeout(() => location.reload(), RELOAD_MS);
})();
