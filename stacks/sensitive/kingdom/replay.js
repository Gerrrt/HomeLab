// What a finished attack run says (ADR-0237): which moves odin caught, how
// fast, and the score. No page, no clock and no network in here, like state.js,
// so scripts/test_kingdom.mjs can try it on made-up runs.
//
// The rule behind it: a move is "caught" only when the run holds an alert from
// the machine that was attacked, raised while the move ran, by a rule that was
// meant to notice it. A run cannot simply claim it.

// An alert slower than this counts as caught late.
export const LATE_S = 30;

const time = (t) => (t ? Date.parse(t) : NaN);

function counts(step, a) {
  if (!a || !a.rule || a.host !== step.to || Number.isNaN(time(a.event))) return false;
  if (step.expect.length && !step.expect.includes(a.rule)) return false;
  return !(time(a.event) < time(step.start)) && !(time(a.event) > time(step.end));
}

// { word, text, tone, seconds, quiet, alerts }: `seconds` from the event to odin
// writing its alert, null when the run does not say; `quiet` the rules that
// should have noticed too and did not; `alerts` the ones that count.
export function verdict(step) {
  if (step.not_run) return { word: "not run", text: "not run", tone: "unk", seconds: null, quiet: [], alerts: [] };
  const alerts = step.alerts.filter((a) => counts(step, a));
  if (!alerts.length) return { word: "missed", text: "missed", tone: "bad", seconds: null, quiet: step.expect, alerts };
  const waits = alerts.map((a) => (time(a.written) - time(a.event)) / 1000).filter((s) => s >= 0);
  const wait = waits.length ? Math.min(...waits) : null;
  const late = wait > LATE_S;
  // Whole seconds, never 0, and never rounded back under the line it crossed.
  const seconds = wait === null ? null : Math.max(1, late ? Math.ceil(wait) : Math.round(wait));
  const word = late ? "caught late" : "caught";
  return {
    word,
    text: seconds === null ? word : `${word}, ${seconds} s`,
    tone: late ? "warn" : "good",
    seconds,
    quiet: step.expect.filter((r) => !alerts.some((a) => a.rule === r)),
    alerts,
  };
}

// The score of the first `n` moves. A move that never ran is not in `of`.
export function tally(run, n = run.steps.length) {
  const all = run.steps.slice(0, n).map(verdict);
  const of = (w) => all.filter((v) => v.word === w).length;
  const late = of("caught late");
  return { caught: of("caught") + late, late, missed: of("missed"), notRun: of("not run"), of: all.length - of("not run") };
}

export function score(run) {
  const t = tally(run);
  const extra = [t.late ? `${t.late} of them late` : "", t.notRun ? `${t.notRun} did not run` : ""].filter(Boolean).join(", ");
  return `odin caught ${t.caught} of ${t.of} moves${extra ? `, ${extra}` : ""}`;
}

// Everyone a run involves: the attacker, its targets, odin, and any witness.
export const cast = (run) =>
  [...new Set([run.attacker, "odin", ...run.steps.flatMap((s) => [s.from, s.to, ...(s.witness ? [s.witness.who] : [])])])];
