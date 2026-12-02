# ADR-0168: Hold the ledger token in a repository nothing else writes

**Status:** Accepted · 2026-12 · amends the "where it runs" clause of
[ADR-0166](0166-open-pending-private-findings-from-lemmiwinks.md)

## Context

ADR-0166 put `audit-private-sync.yml`, and with it `HOMELAB_LEDGER_TOKEN`, in
Gerrrt/Lemmiwinks. That token can push branches to this repository and could
merge a green pull request. ADR-0166 argued it was safe because the job that
uses it has no model in it and parses its inputs strictly.

That argument covers the job's inputs, not the repository it lives in. Two
facts of GitHub make the difference:

- **Every workflow in a repository can read that repository's Actions
  secrets**, on any branch, not only the one that was written to use them.
- **A deploy key with write access can push workflow files.** This was tested
  on 2026-12-02 against a throwaway repository: the push of a new
  `.github/workflows/` file was accepted. The scope checks that stop a token
  without `workflow` scope do not apply to deploy keys.

Lemmiwinks takes pushes from more than its owner: the wiki's Git sync writes
to it with a deploy key (ADR-0011's mirror). So a secret held there is only as
safe as that key and every place it is stored.

## Decision

**The workflow and `HOMELAB_LEDGER_TOKEN` live in Gerrrt/audit-sync, a private
repository with no deploy keys, no sync and no collaborators, whose only
writer is its owner.**

- **Unchanged.** `audit-private-sync.yml` reads, checks and writes exactly what
  ADR-0166 describes.
- **Opening the issue.** It can no longer use the repository's own token, so
  it uses `LEMMIWINKS_ISSUES_TOKEN`. That is a fine-grained token for Lemmiwinks
  only, with Issues read and write, so it can open and label issues there and
  cannot touch code or workflows. A missing token fails the run, and the run
  names the pending ids.
- **What Lemmiwinks keeps.** The workflow file and the secret are removed from
  Lemmiwinks. The issues stay there, because that is where the detail belongs
  (ADR-0165).
- **The rule for audit-sync.** It gets no deploy key, no sync and no
  collaborator. Its README says so, because the decision rests on it.

## Consequences

- **The token is exposed only through the owner's account**, the same as every
  other secret the owner holds. Before this change it was also reachable
  through the wiki's sync key and every copy of it.
- **One more repository and one more token to rotate.** Both are listed with
  the others in
  [schedule-maintenance](../runbooks/schedule-maintenance.md#the-workflows-github-runs-and-the-audits-token).
- **The same reasoning applies to any other secret held in a synced
  repository.** That is reviewed where those secrets live, not here.
