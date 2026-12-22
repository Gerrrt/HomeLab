// The office wall, rendered as heimdall's kiosk renders it (ADR-0119).
//
// WallKioskSilent says the kiosk stopped asking; DisplayDown, that the Pi is
// gone. Neither sees a page that loads and is wrong: a script error that
// leaves a panel blank, a source that stopped answering, a clock that froze.
// This loads the page at the kiosk's 1920x1080 and fails on:
//
//   - any console error or uncaught exception;
//   - any source the status bar names as stale, dead or unanswered, once the
//     first round of answers is in. The bar names only the sources that are
//     behind, so a healthy wall reads "all sources live";
//   - a clock that is not the current minute, which proves the script is
//     running, not only that the HTML arrived.
//
// It logs in to nothing and needs no credentials. It takes no screenshot:
// the wall shows the household's calendar.
const WALL = "https://wall.matrix.elysium/";

const clock = (d) => `${d.getHours() % 12 || 12}:${String(d.getMinutes()).padStart(2, "0")}`;

export default async ({ page }) => {
  const errors = [];
  page.on("console", (m) => {
    if (m.type() === "error") errors.push(m.text());
  });
  page.on("pageerror", (e) => errors.push(String(e)));
  await page.setViewportSize({ width: 1920, height: 1080 });
  await page.goto(WALL);

  // The page draws once before any answer, so the status bar starts by naming
  // every source "no answer yet". Wait for it to clear, up to 40 s: the wall
  // gives a request 20 s, and the first round asks every source at once. Past
  // that, whatever it still names is what is behind.
  const behind = () =>
    page.$$eval("#status .src.stale, #status .src.dead", (els) => els.map((e) => e.textContent.trim()));
  try {
    await page.waitForFunction(
      () => document.querySelector("#status .src") && !document.querySelector("#status .src.stale, #status .src.dead"),
      null,
      { timeout: 40_000 },
    );
  } catch (err) {
    // Only a timeout is the wall's answer; a closed page or browser keeps its
    // own message.
    if (err?.name !== "TimeoutError") throw err;
    // A script error before the bar is drawn leaves no `.src` at all, so the
    // console errors are the reason and come first.
    if (errors.length) throw new Error(`console errors: ${errors.slice(0, 3).join(" | ")}`, { cause: err });
    const names = await behind();
    throw new Error(
      names.length
        ? `the status bar names sources behind: ${names.join("; ")}`
        : "the status bar never named a source, and no console error says why",
      { cause: err },
    );
  }

  // The page and this process share the container's time zone, and the
  // minute can turn between the two reads.
  const shown = (await page.textContent("#hm")).trim();
  const now = new Date();
  const allowed = [clock(now), clock(new Date(now.getTime() - 60_000))];
  if (!allowed.includes(shown)) throw new Error(`the clock reads ${shown}, not ${allowed[0]}`);

  if (errors.length) throw new Error(`console errors: ${errors.slice(0, 3).join(" | ")}`);
};
