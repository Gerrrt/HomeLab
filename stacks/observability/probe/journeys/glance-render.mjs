// Every Glance page, rendered, with no card in error and none empty (ADR-0098).
//
// check_glance_templates.sh runs the templates against recorded answers in
// CI. This reads the real pages against the real answers: a key that
// expired, an API that changed shape, a sheet someone renamed. Glance shows
// any of those as a card with its error header, or as a card with nothing in
// it, and nothing else notices.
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
// Each page's content load is timed against BUDGET_MS, 2 s: that request is
// where Glance runs every widget's upstream fetch, so a slow Sheets, Yahoo or
// ESPN answer shows as one named page over budget. A slow page still has its
// cards checked, and every problem is reported together.
//
// It logs in to nothing and needs no credentials.
const GLANCE = "https://start.matrix.elysium";
const DRAWN_IN_BROWSER = ["clock", "calendar"];
const BUDGET_MS = 2000;

export default async ({ page }) => {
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
      if (ms > budget) out.push(`took ${(ms / 1000).toFixed(1)} s, over the ${budget / 1000} s budget`);
      if (!res.ok) return [...out, `answered ${res.status}`];
      const doc = new DOMParser().parseFromString(html, "text/html");
      for (const w of doc.querySelectorAll(".widget")) {
        if (w.querySelector(".widget")) continue;
        const title = w.querySelector(".widget-header h2")?.textContent.trim() || w.className;
        if (w.querySelector(".widget-error-header")) {
          out.push(`${title} is in error`);
          continue;
        }
        if (drawn.some((t) => w.classList.contains(`widget-type-${t}`))) continue;
        const body = w.querySelector(".widget-content");
        if (body && !body.textContent.trim() && !body.querySelector("img, svg, canvas, iframe, input")) {
          out.push(`${title} is empty`);
        }
      }
      return out;
    }, [slug, DRAWN_IN_BROWSER, BUDGET_MS]);
    problems.push(...found.map((f) => `${slug}: ${f}`));
  }
  if (problems.length) throw new Error(problems.join("; "));
};
