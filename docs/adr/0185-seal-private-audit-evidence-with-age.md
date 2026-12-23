# ADR-0185: Seal a private audit finding's evidence with age, for audit-sync to open

**Status:** Accepted · 2026-12 · amends
[ADR-0166](0166-open-pending-private-findings-from-lemmiwinks.md)

> [!NOTE]
> **When it seals, and what the audit may edit, are amended. The text below is
> left as written, per ADR-0001.** Since
> [ADR-0231](0231-let-the-weekly-audit-prune-one-area-in-place-of-a-ledger.md),
> the patch is taken and the committed tree restored before the seal step, and
> the audit may edit one area a week as well as the docs. The evidence
> directory is still kept out of the patch, and the recipient out of reach.

## Context

A private finding is one whose evidence this public repository must not show
([ADR-0165](0165-track-private-audit-findings-in-lemmiwinks.md)). The weekly
audit writes its ledger row as `private`, with a one-line summary, and
`audit-private-sync` in Gerrrt/audit-sync opens its Lemmiwinks issue
([ADR-0166](0166-open-pending-private-findings-from-lemmiwinks.md),
[ADR-0168](0168-hold-the-ledger-token-in-a-repository-nothing-else-writes.md)).
The evidence itself, the paths, lines and quotes that made it a finding, was
recorded nowhere. The issue said "detail to be added by Garrett", and ADR-0166
deferred handing the detail over "encrypted to a key only Lemmiwinks holds".
Lemmiwinks#419 and #420 were filled in by hand; the next one would arrive
empty, and the finding would have to be found again. This was improvement #1
on the audit list of 2026-12-03.

## Decision

**The audit writes each private finding's evidence to `.audit-private/<id>.md`;
a step with no model in it encrypts it with age to a recipient committed at
`.github/audit-evidence-recipient`, and deletes the plain text; the sealed
file travels in the run's `audit-patch` artifact; and `audit-private-sync`
decrypts it with `AUDIT_EVIDENCE_AGE_KEY` and makes it the body of the issue
it opens.**

- **The key is the owner's.** He generates it on a workstation with
  `age-keygen`, sets the private half as the audit-sync secret, and commits
  only the public recipient here. No session or run ever holds the private
  key, and audit-sync is the repository ADR-0168 already trusts with tokens
  because nothing else writes to it. "A key only Lemmiwinks holds" became a
  key only audit-sync holds, for ADR-0168's reason: Lemmiwinks has a write
  deploy key, so its secrets are only as safe as that key.
- **The key is post-quantum.** He made it with `age-keygen -pq`: a hybrid
  ML-KEM-768 and X25519 recipient (`age1pq1…`, about 1,950 characters), so
  evidence sealed today stays sealed against a later quantum computer. It
  needs age 1.3 or later wherever it is used, and the runners' apt has 1.1,
  so both workflows build age v1.3.1 with `go install`, which the module
  proxy and checksum database verify, as `ci.yml` builds its own.
- **The audit can write only there.** Its Edit rules allow
  `.audit-private/*.md` and nothing else outside the docs, and deny
  `.github/**`, so it cannot change the recipient.
- **`scripts/seal-audit-evidence.sh`** refuses a file that is not named by a
  10-hex id with a `private` row in the ledger, encrypts the rest, and deletes
  every plain-text file and the directory, refused or not. It runs before the
  patch is made, and always, so a failed step leaves nothing behind; the
  directory is also in `.git/info/exclude`. A refused file fails the job, and
  then nothing is uploaded and no PR opens. With no recipient on file the
  evidence is dropped with a warning, which is the behaviour before this ADR.
- **audit-sync accepts evidence only from the audit itself:** an artifact of
  a `weekly-audit.yml` run on `main` of Gerrrt/HomeLab, from a schedule or a
  manual dispatch. A pull request's run can upload an artifact by the same
  name and encrypt anything to a public key, so the run is checked, not the
  name. Without such evidence the issue gets today's placeholder.
- **The artifact is kept 30 days, not 7.** A row reaches `main`, where the
  sync reads it, only when the audit's pull request merges, and that waits on
  review.

## Consequences

- **A private finding's issue arrives with its evidence.** Only the
  holder of the audit-sync secret, and readers of Lemmiwinks, can read it.
- **The plain text still exists on the runner while the job runs,** in the
  file and in the transcript, as everything the audit reads does. The
  transcript stays on the runner and is scanned by gitleaks before anything
  is published (ADR-0174); the file is gone before anything is packaged.
- **The sealed files are public,** in a public repository's artifact: an age
  file's size and the ledger id it is named by, and nothing else.
- **age is not authenticated encryption from a known sender.** Anyone can
  encrypt to the public key. The check on the run that uploaded the artifact
  is what makes the sender the audit.
- **An issue that already exists is not rewritten.** The sync adds evidence
  only to the issue it opens; Lemmiwinks#419 and #420 keep their hand-written
  detail.
- **Proved here:** `seal-audit-evidence.sh --self-test` seals a private row's
  file and opens it with a throwaway key, refuses a non-private id and a bad
  name, removes every plain-text file and nested directory, and drops the
  evidence when there is no recipient. The first real proof is the first
  private finding after the recipient is committed.
