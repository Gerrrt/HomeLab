# ADR-0174: Scan the weekly audit's transcript and outputs for secrets before it publishes anything

**Status:** Accepted · 2026-12

## Context

The weekly audit runs Claude Code in a public repository's Actions job, then
publishes what it produced: a patch and `pr-body.md` as an artifact and a pull
request, and `pr-body.md` again in the job summary. Claude also files issues
as it goes.

The job's defences so far keep secrets away from Claude: the environment
scrub, the sandbox, and deny rules on `/proc`, `/sys` and the runner's
`_temp` directory (`security.md`, *The weekly audit cannot read its own
token*). None of them checks what comes out. A secret that reached Claude
anyway, through a file in the checkout, a command's output, or Lemmiwinks
during focus 5, could be copied into the pull request or the summary, and
nothing would notice. CI's secret scan reads only the repository, and only
after the pull request exists. The 2026-11-30 audit handoff put a transcript
secret scan in Q1 for this reason.

## Decision

**After Claude finishes and before anything is uploaded, gitleaks scans the
decoded transcript, the patch and `pr-body.md`. A finding fails the job.**

- **The transcript is scanned, not only the outputs.** It holds every result
  Claude saw. A secret in it means one reached the model, so everything it
  wrote is suspect, including issues the scan cannot recall.
  `scripts/prepare-audit-scan.sh` decodes the transcript's JSON to plain text
  first, so an escaped newline or quote cannot split a token, and empties
  SOPS ciphertext, which is public here and trips the entropy rules. Only
  the exact SOPS shape, `ENC[AES256_GCM,data:…,iv:…,tag:…,type:…]`, is
  emptied, so a token wrapped in some other `ENC[…]` is still scanned.
- **The same scanner and rules as CI, plus one**: the gitleaks image
  `compose.yaml` pins, no network, the runner's user and a read-only
  repository. `.gitleaks-audit.toml` extends `.gitleaks.toml` with a
  content-only SNMP community rule, because the base rule only reads
  `*.yaml` paths and none of the scanned files is one. No new action is
  used, so `actions.lock` is unchanged.
- **The tools-and-denials report is scanned too.** It goes to the summary
  even when the audit fails, and a denied command's first words can hold a
  token, so the step scans its own report and withholds it on a finding.
- **The scan proves it can see before it is trusted.** A step plants one
  token in the shape of a GitHub personal access token, built at run time,
  and fails the job unless gitleaks reports exactly that leak.
- **A finding stops publication.** The artifact upload, the summary's copy of
  `pr-body.md` and Open PR all come after the scan, so none of them happens.
  The log shows only each finding's file, line and rule, read from
  gitleaks's JSON report. Its `-v` output is not used: `--redact` masks the
  finding but prints the rest of its line, where a second secret could sit.

A dry run on 2026-12-04 scanned every tracked text file in the repository as
one transcript, with ciphertext emptied, and found nothing, so the rules
raise no false positives on what the audit reads today.

## Consequences

- An audit that saw a secret opens no pull request, and its summary tells
  the owner to rotate the credential and check the run's issues.
- Issues and comments filed during the run are already public when the scan
  runs. Holding them back would mean the job files them instead of Claude,
  which is a larger change. That can be its own decision if this ever
  catches something.
- A false positive blocks one week's pull request until the rule or the text
  is fixed. Failing closed is the intent.
