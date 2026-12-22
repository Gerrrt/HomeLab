// Every Glance page, rendered, with no card in error and none empty (ADR-0098).
//
// check_glance_templates.sh runs the templates against recorded answers in
// CI. This reads the real pages against the real answers: a key that
// expired, an API that changed shape, a sheet someone renamed. Glance shows
// any of those as a card with its error header, or as a card with nothing in
// it, and nothing else notices.
//
// A card fails in one of two ways. One that has never fetched since Glance
// started shows Glance's error box in place of its content. One that fetched
// before and fails now keeps its old content and shows only a red notice in
// its header. That is how an expired key or a renamed sheet first looks, and
// it is a problem too. Glance logs neither: its fetch errors and timeouts go
// nowhere but the card. So each FAIL line carries Glance's own reason, which
// is the only record of why a card failed.
//
// The pages are read from Glance's own navigation, so a page added to
// glance.yml is checked without touching this file. Each page's widgets are
// fetched as Glance's own front end fetches them, from
// /api/pages/<slug>/content/, inside the page so the browser's trust of the
// tier CA applies. A widget that holds other widgets (a group, a split
// column) is judged by the ones inside it.
//
// Two widget types arrive empty from the server and are drawn by Glance's
// own script in the browser: the clock and the calendar (checked against the
// pinned Glance). They are judged on their error header only, never as empty.
//
// Each page's content load is timed against BUDGET_MS, 2 s, or the page's own
// figure in SLOW_PAGES: that request is where Glance runs every widget's
// upstream fetch, so a slow Sheets, Yahoo or ESPN answer shows as one named
// page over budget. A slow page still has its cards checked, and every problem
// is reported together.
//
// SPORTS gets 6 s. Its "My teams" template asks ESPN about each team one after
// another (two calls for a soccer club), because a Glance template cannot make
// a list's requests in parallel. Its cache is 5
// minutes and a round is 15, so nearly every round loads it cold: 2 to 5.3 s
// in most slow rounds of 2026-12-03, and 6.6 s in one. Two rounds running over
// 6 s is slower than that day ever was.
//
// SEVERAL ROUNDS IN A ROW. One slow answer from Google or Yahoo, after hours
// with no reader, is not an outage. So a problem fails the journey only when
// it is seen in consecutive rounds: the same page over budget or the same card
// empty in two, the same card failing (in error or showing old data) in three.
//
// A failing card needs three because Glance re-fetches it on a page load only
// when its retry is due, and retries back off: 1, 4, 9, 16, then 25 minutes
// after the last failure (scheduleEarlyUpdate in Glance's widget.go, read at
// v0.8.8). A round inside that wait reads the same failed fetch again, so two
// sightings can be one failure. Three span at least two probe intervals, 30
// minutes, which is longer than the longest wait, so at least two fetches
// failed. A page over budget has no such gap: every sighting was timed.
//
// A problem short of its count is still logged, with Glance's reason, as "not
// yet a failure", because that line is the only record of it. The runner
// imports this module once and keeps it, so `streaks` lives from round to
// round. A fresh process (a restart, or `--once`) starts with nothing seen, so
// its first round cannot fail on a page or a card, nor its second on a failing
// card.
//
// It logs in to nothing and needs no credentials.
const GLANCE = "https://start.matrix.elysium";
const DRAWN_IN_BROWSER = ["clock", "calendar"];
const BUDGET_MS = 2000;
const SLOW_PAGES = { sports: 6000 };
const ROUNDS = 2;
const ROUNDS_FAILING_CARD = 3;
const REASON_CHARS = 160;

// How many rounds in a row each problem has been seen, by its key: the page,
// and the card and kind of trouble, without the text that changes from round
// to round (a time, an error message).
let streaks = new Map();

// Glance passes Go's error through as it is: `Get "<url>": <cause>`. The URL
// goes first and can be long, and a Sheets URL carries the sheet's id, which
// is kept in SOPS. So every URL, quoted or not, is cut to its host, and a
// reason still too long keeps its end, where the cause is. Applied here in
// Node, not inside the page, so runner.mjs --self-test can exercise it.
export function reason(text, chars = REASON_CHARS) {
  const t = (text || "")
    .replace(/\s+/g, " ")
    .replace(/(https?:\/\/[^/\s"]+)[^\s"]*/g, "$1/…")
    .trim();
  if (!t) return "";
  return `: ${t.length > chars ? `…${t.slice(-chars)}` : t}`;
}

export function budgetFor(slug) {
  return Object.hasOwn(SLOW_PAGES, slug) ? SLOW_PAGES[slug] : BUDGET_MS;
}

// One round's problems against the rounds before it: the new streaks, the
// problems that now fail the journey, and those that do not yet.
export function judge(problems, before) {
  const after = new Map();
  const failing = [];
  const pending = [];
  for (const p of problems) {
    const need = p.key.endsWith("|failing") ? ROUNDS_FAILING_CARD : ROUNDS;
    const n = (before.get(p.key) ?? 0) + 1;
    after.set(p.key, n);
    if (n >= need) failing.push(p.text);
    else pending.push(`${p.text} (round ${n} of ${need})`);
  }
  return { streaks: after, failing, pending };
}

export default async ({ page }) => {
  // Take the last round's streaks and clear them before the first await. A
  // round that throws partway (Glance's navigation missing, the runner's
  // timeout) then leaves nothing behind, so sightings with an aborted
  // round between them are not counted as consecutive.
  const before = streaks;
  streaks = new Map();
  await page.goto(`${GLANCE}/`);
  const slugs = await page.$$eval("a.nav-item", (links) => [
    ...new Set(links.map((a) => new URL(a.href).pathname.replace(/^\/|\/$/g, "")).filter(Boolean)),
  ]);
  if (!slugs.length) throw new Error("Glance's navigation lists no pages");

  const problems = [];
  for (const slug of slugs) {
    const found = await page.evaluate(async ([s, drawn, budget]) => {
      const started = performance.now();
      const res = await fetch(`/api/pages/${s}/content/`, { cache: "no-store" });
      const html = await res.text();
      const ms = performance.now() - started;
      const out = [];
      if (ms > budget) out.push({ key: "budget", text: `took ${(ms / 1000).toFixed(1)} s, over the ${budget / 1000} s budget` });
      if (!res.ok) return [...out, { key: "status", text: `answered ${res.status}` }];
      const doc = new DOMParser().parseFromString(html, "text/html");
      for (const w of doc.querySelectorAll(".widget")) {
        if (w.querySelector(".widget")) continue;
        const title = w.querySelector(".widget-header h2")?.textContent.trim() || w.className;
        // The raw reason comes back to Node, which cuts it with reason().
        if (w.querySelector(".widget-error-header")) {
          out.push({ key: `${title}|failing`, text: `${title} is in error`, raw: w.querySelector(".widget-content p.break-all")?.textContent });
          continue;
        }
        const stale = w.querySelector(".widget-header .notice-icon-major");
        if (stale) {
          out.push({ key: `${title}|failing`, text: `${title} shows old data`, raw: stale.getAttribute("title") });
          continue;
        }
        if (drawn.some((t) => w.classList.contains(`widget-type-${t}`))) continue;
        const body = w.querySelector(".widget-content");
        if (body && !body.textContent.trim() && !body.querySelector("img, svg, canvas, iframe, input")) {
          out.push({ key: `${title}|empty`, text: `${title} is empty` });
        }
      }
      return out;
    }, [slug, DRAWN_IN_BROWSER, budgetFor(slug)]);
    problems.push(...found.map((f) => ({ key: `${slug}|${f.key}`, text: `${slug}: ${f.text}${reason(f.raw)}` })));
  }
  const verdict = judge(problems, before);
  streaks = verdict.streaks;
  if (verdict.pending.length) console.log(`glance-render: not yet a failure: ${verdict.pending.join("; ")}`);
  if (verdict.failing.length) throw new Error(verdict.failing.join("; "));
};
