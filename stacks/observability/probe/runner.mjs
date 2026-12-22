// The login-journey runner (ADR-0163).
//
// A blackbox probe proves a household site answers. It does not prove anyone
// can use it: Immich can serve its login page with its database gone, and
// Paperless can answer while every login fails. A journey does what a person
// does, in a real browser: open the site, log in, and wait for the page a
// logged-in person sees.
//
// Every PROBE_INTERVAL_SECONDS this runs each file in journeys/ in name order,
// each in a fresh browser context, under PROBE_JOURNEY_TIMEOUT_SECONDS. A
// journey is a module whose default export is `async ({ page, env }) => {}`:
// it returns when the journey worked and throws when it did not. The runner,
// not the journey, times it and writes three series per journey to
// homelab-journeys.prom in the textfile collector:
//
//   homelab_journey_success{journey}              1 worked, 0 did not
//   homelab_journey_duration_seconds{journey}     how long it took
//   homelab_journey_last_run_timestamp_seconds{journey}
//
// TRUST. The household sites are served on the tier CA's ACME leaves.
// Chromium reads trust from an NSS database, not from a PEM or SSL_CERT_FILE,
// so at start this builds one under $HOME (a tmpfs) and adds the mounted
// tier-ca.pem to it with certutil. Certificate errors are NOT ignored: a leaf
// that fails to verify fails the journey, which is part of what it proves.
//
// CREDENTIALS come from PROBE_CREDENTIALS_FILE, a JSON object that
// render-config.sh writes from SOPS (probe/.rendered/credentials.json, mounted
// read-only). A journey whose credentials are not all there is skipped and
// has no series, so a half-configured probe reports only what it can check,
// and a journey whose credentials are removed drops out of the file.
//
// node runner.mjs --once        one round, then exit (scripts/test_probe_trust.sh)
// node runner.mjs --self-test   fixtures for the textfile and glance-render's
//                              verdicts, no browser

import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync, renameSync, chmodSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const HERE = fileURLToPath(new URL(".", import.meta.url));
const INTERVAL = Number(process.env.PROBE_INTERVAL_SECONDS ?? 900);
const TIMEOUT = Number(process.env.PROBE_JOURNEY_TIMEOUT_SECONDS ?? 60);
const TEXTFILE_DIR = process.env.PROBE_TEXTFILE_DIR ?? "/textfile";
const CA_FILE = process.env.PROBE_CA_FILE ?? "/etc/probe/tier-ca.pem";
const CREDENTIALS = process.env.PROBE_CREDENTIALS_FILE ?? "/etc/probe/rendered/credentials.json";
const OUTPUT = "homelab-journeys.prom";
const JOURNEY_RE = /^[a-z0-9][a-z0-9-]*\.mjs$/;

// Which environment variables each journey needs. A journey whose variables
// are not all set is skipped.
export const NEEDS = {
  immich: ["PROBE_IMMICH_USER", "PROBE_IMMICH_PASSWORD"],
  paperless: ["PROBE_PAPERLESS_USER", "PROBE_PAPERLESS_PASSWORD"],
  "home-assistant": ["PROBE_HA_USER", "PROBE_HA_PASSWORD"],
  // Render checks that log in to nothing: the office wall and every Glance
  // page, read as a person would see them.
  "wall-render": [],
  "glance-render": [],
};

// One line for a failure: Playwright's first line, then the call log's
// "waiting for" and "navigating to" lines, which name the locator or URL a
// step was stuck on. Nothing else from the call log: its other lines can echo
// what a step typed, and a password must never reach the log.
export function failureLine(err) {
  const lines = String(err?.message ?? err).split("\n");
  const where = lines
    .slice(1)
    .map((l) => l.trim().replace(/^- /, ""))
    .filter((l) => /^(waiting for|navigating to) /.test(l) && !/fill\(|type\(|press\(/.test(l))
    .slice(0, 2);
  return [lines[0].trim(), ...where].join("; ");
}

// A step gets three quarters of the journey's time, at least 5 s.
export function stepTimeoutMs(journeySeconds) {
  return Math.max(5, Math.floor(journeySeconds * 0.75)) * 1000;
}

export function renderProm(results) {
  const series = [
    ["homelab_journey_success", "1 when the journey last worked, 0 when it did not (ADR-0163).", (r) => (r.ok ? 1 : 0)],
    ["homelab_journey_duration_seconds", "How long the journey's last run took.", (r) => r.seconds.toFixed(3)],
    ["homelab_journey_last_run_timestamp_seconds", "When the journey last ran.", (r) => r.at],
  ];
  const lines = [];
  for (const [name, help, value] of series) {
    lines.push(`# HELP ${name} ${help}`, `# TYPE ${name} gauge`);
    for (const r of [...results].sort((a, b) => a.journey.localeCompare(b.journey))) {
      lines.push(`${name}{journey="${r.journey}"} ${value(r)}`);
    }
  }
  return lines.join("\n") + "\n";
}

function writeAtomically(dir, text) {
  // Same directory, a name that does not end in .prom, then 0644 and rename:
  // the collector never reads half a file, and a 0600 file it cannot read
  // would make the series silently vanish (run-scheduled.sh says why).
  const tmp = join(dir, `.${OUTPUT}.tmp`);
  writeFileSync(tmp, text);
  chmodSync(tmp, 0o644);
  renameSync(tmp, join(dir, OUTPUT));
}

function trustTierCa() {
  const db = join(process.env.HOME ?? "/tmp/home", ".pki", "nssdb");
  mkdirSync(db, { recursive: true });
  execFileSync("certutil", ["-N", "-d", `sql:${db}`, "--empty-password"]);
  execFileSync("certutil", ["-A", "-d", `sql:${db}`, "-n", "homelab-tier-ca", "-t", "C,,", "-i", CA_FILE]);
}

// Re-read every round, so a render that adds an account needs no restart.
export function credentials(path = CREDENTIALS) {
  return existsSync(path) ? JSON.parse(readFileSync(path, "utf8")) : {};
}

export function missing(journey, creds) {
  return (NEEDS[journey] ?? []).filter((v) => !creds[v]);
}

async function runOnce(chromium) {
  const dir = join(HERE, "journeys");
  const files = readdirSync(dir).filter((f) => JOURNEY_RE.test(f)).sort();
  const results = [];
  const creds = credentials();
  let browser = null;
  try {
    for (const file of files) {
      const journey = file.slice(0, -".mjs".length);
      const absent = missing(journey, creds);
      if (absent.length) {
        console.log(`skip ${journey}: ${absent.join(", ")} not in the credentials file`);
        continue;
      }
      const started = performance.now();
      let ok = false;
      let context = null;
      let timer;
      try {
        // A browser lost mid-round (killed, crashed) is launched again, so
        // the journeys after it still run instead of all failing on it.
        if (!browser?.isConnected()) browser = await chromium.launch();
        const run = (await import(pathToFileURL(join(dir, file)).href)).default;
        context = await browser.newContext();
        const page = await context.newPage();
        // Each step's own limit is shorter than the journey's, so a stuck step
        // fails with Playwright's message, which names the locator or URL it
        // waited for, and not with the bare "timed out after 60s" of the race.
        page.setDefaultTimeout(stepTimeoutMs(TIMEOUT));
        await Promise.race([
          run({ page, env: creds }),
          new Promise((_, reject) => {
            timer = setTimeout(() => reject(new Error(`timed out after ${TIMEOUT}s`)), TIMEOUT * 1000);
          }),
        ]);
        ok = true;
      } catch (err) {
        console.log(`FAIL ${journey}: ${failureLine(err)}`);
      } finally {
        clearTimeout(timer); // or --once waits out the full timeout
        // A context the browser already lost must not abort the round: the
        // journeys after it would not run and nothing would be written.
        await context?.close().catch((err) => console.log(`runner: closing ${journey}: ${err?.message ?? err}`));
      }
      const seconds = (performance.now() - started) / 1000;
      if (ok) console.log(`PASS ${journey} in ${seconds.toFixed(1)}s`);
      results.push({ journey, ok, seconds, at: Math.floor(Date.now() / 1000) });
    }
  } finally {
    await browser?.close().catch(() => {});
    // Written even when every journey was skipped, or the round ended early:
    // a journey whose credentials were removed must drop out, not keep
    // publishing its last result.
    writeAtomically(TEXTFILE_DIR, renderProm(results));
  }
}

async function main() {
  const { chromium } = await import("playwright");
  trustTierCa();
  if (process.argv.includes("--once")) {
    await runOnce(chromium);
    return;
  }
  for (;;) {
    try {
      await runOnce(chromium);
    } catch (err) {
      console.log(`runner: ${err?.message ?? err}`);
    }
    await new Promise((r) => setTimeout(r, INTERVAL * 1000));
  }
}

// The browser in the base image and the library in package.json must be the
// same Playwright release, or the library will not drive the browser. Each is
// bumped by its own Dependabot entry, so a bump of one alone fails here.
function playwrightVersions() {
  const image = /playwright:v([0-9.]+)-/.exec(readFileSync(join(HERE, "Dockerfile"), "utf8"))?.[1];
  const library = JSON.parse(readFileSync(join(HERE, "package.json"), "utf8")).dependencies?.playwright;
  return { image, library };
}

// The rounds glance-render fails on, given the problem keys each round saw.
function failedRounds(judge, rounds) {
  let streaks = new Map();
  return rounds
    .map((keys) => {
      const v = judge(keys.map((key) => ({ key, text: key })), streaks);
      streaks = v.streaks;
      return v.failing.length ? 1 : 0;
    })
    .join("");
}

async function selfTest() {
  // Imported here, not at the top: a round loads each journey itself, and the
  // probe must start with whatever journeys directory is mounted.
  const { judge, budgetFor, reason } = await import(pathToFileURL(join(HERE, "journeys", "glance-render.mjs")).href);
  const card = "markets|529|failing";
  const slow = "sports|budget";
  const text = renderProm([
    { journey: "paperless", ok: false, seconds: 60, at: 200 },
    { journey: "immich", ok: true, seconds: 3.2, at: 100 },
  ]);
  const cases = [
    ["success: worked is 1, failed is 0", text.includes('homelab_journey_success{journey="immich"} 1') && text.includes('homelab_journey_success{journey="paperless"} 0'), true],
    ["duration in seconds, three decimals", text.includes('homelab_journey_duration_seconds{journey="immich"} 3.200'), true],
    ["last run is the timestamp", text.includes('homelab_journey_last_run_timestamp_seconds{journey="paperless"} 200'), true],
    ["journeys sorted, so the file is stable", text.indexOf('journey="immich"') < text.indexOf('journey="paperless"'), true],
    ["one HELP and one TYPE per metric", (text.match(/^# TYPE /gm) || []).length, 3],
    ["the label is journey, never job", /\bjob=/.test(text), false],
    ["a journey file name is lower-case and .mjs", ["immich.mjs", "home-assistant.mjs"].every((f) => JOURNEY_RE.test(f)) && !JOURNEY_RE.test("x.js"), true],
    ["a journey with no credentials file is skipped", missing("immich", credentials("/nonexistent")).length, 2],
    ["a journey with half its credentials is skipped", missing("immich", { PROBE_IMMICH_USER: "a" }).join(), "PROBE_IMMICH_PASSWORD"],
    ["a journey with all its credentials runs", missing("immich", { PROBE_IMMICH_USER: "a", PROBE_IMMICH_PASSWORD: "b" }).length, 0],
    ["no journeys run: the file is rewritten with no samples", /^homelab_/m.test(renderProm([])), false],
    ["the image's Playwright is the library's", playwrightVersions().image === playwrightVersions().library, true],
    ["glance-render: a failing card fails in its third round, not its second", failedRounds(judge, [[card], [card], [card], [card]]), "0011"],
    ["glance-render: a clean round starts a card's count again", failedRounds(judge, [[card], [card], [], [card], [card]]), "00000"],
    ["glance-render: a slow page fails in its second round", failedRounds(judge, [[slow], [slow], [], [slow]]), "0100"],
    ["glance-render: an empty card fails in its second round", failedRounds(judge, [["a|b|empty"], ["a|b|empty"]]), "01"],
    ["glance-render: two different problems are not a streak", failedRounds(judge, [[slow], ["markets|budget"]]), "00"],
    [
      "glance-render: a quoted Sheets URL keeps its host and loses its id and key",
      reason('Get "https://sheets.googleapis.com/v4/spreadsheets/SHEETID123/values/A1?key=KEY456": context deadline exceeded'),
      ': Get "https://sheets.googleapis.com/…": context deadline exceeded',
    ],
    [
      "glance-render: an unquoted URL is cut to its host too",
      reason("fetch https://sheets.googleapis.com/v4/spreadsheets/SHEETID123?key=KEY456 failed"),
      ": fetch https://sheets.googleapis.com/… failed",
    ],
    [
      "glance-render: a long reason keeps its end, and the id is gone before the cut",
      /SHEETID123|KEY456/.test(reason(`Get "https://sheets.googleapis.com/v4/spreadsheets/SHEETID123/values/A1?key=KEY456": ${"x".repeat(150)}`)),
      false,
    ],
    ["glance-render: a long reason is cut to 160 characters and an ellipsis", reason("y".repeat(400)).length, 2 + 1 + 160],
    ["glance-render: no reason, no colon", reason(undefined), ""],
    ["glance-render: sports has its own budget, other pages 2 s", [budgetFor("sports"), budgetFor("markets"), budgetFor("constructor")].join(), "6000,2000,2000"],
    ["a step's limit is shorter than the journey's, so its own error names the step", stepTimeoutMs(60), 45000],
    ["a short journey still gives a step 5 s", stepTimeoutMs(4), 5000],
    [
      "a timeout names the locator from Playwright's call log",
      failureLine(new Error("locator.fill: Timeout 45000ms exceeded.\nCall log:\n  - waiting for getByLabel(/username/i)\n")),
      "locator.fill: Timeout 45000ms exceeded.; waiting for getByLabel(/username/i)",
    ],
    [
      "a failure never logs what a step typed",
      failureLine(new Error('locator.fill: Error\nCall log:\n  - waiting for #password\n  - fill("hunter2")\n  - waiting for fill("x")')).includes("hunter2"),
      false,
    ],
    ["a plain error is its first line", failureLine(new Error("timed out after 60s")), "timed out after 60s"],
    ["every journey has its credentials declared", readdirSync(join(HERE, "journeys")).filter((f) => JOURNEY_RE.test(f)).every((f) => f.slice(0, -4) in NEEDS), true],
  ];
  let failed = 0;
  for (const [name, got, want] of cases) {
    if (got === want) console.log(`  PASS ${name}`);
    else {
      failed++;
      console.log(`  FAIL ${name} (got ${JSON.stringify(got)}, want ${JSON.stringify(want)})`);
    }
  }
  return failed ? 1 : 0;
}

if (process.argv.includes("--self-test")) process.exit(await selfTest());
else if (import.meta.url === pathToFileURL(process.argv[1]).href) await main();
