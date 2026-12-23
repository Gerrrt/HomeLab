# CLAUDE.md

Working rules for an AI session in this repository. The README is the tour;
this is what a session gets wrong without being told.

## Before you push

- Run `make validate`, the local validation suite. It is not all of CI: CI
  also runs the hardened boots, the close-keyword check
  and the re-fetch of vendored files, and runs lint with `--require-all`, where a local run counts an unavailable
  tool as a skip. A skipped check has not passed, so say which were skipped.
  When the change is docs only, run `python3 scripts/check_docs.py` and
  `./scripts/lint.sh` at least.
- `make validate` pulls the tool and service images of every stack, about
  38 GB on 2026-11-13. On `eden` that filled the 47 GB root disk. Check
  `df -h /` first; on a guest without that much free, run the docs-only
  checks there and leave the full suite to CI or a host that has the room.
- The mutation score runs weekly (`mutation.yml`, ADR-0225), not on a pull request. A new Python suite
  still needs its floor in `scripts/mutation-floors.json` in the same PR, or that run fails.
- Start from a fresh `main`. Docs here move daily, and a branch cut from a
  stale checkout fixes lines that are already fixed.
- Fill in `.github/pull_request_template.md`'s four sections in every PR body.

## Close keywords

GitHub closes an issue for a close keyword anywhere in a PR body or a commit
that lands on `main`. An intended close is its own sentence that starts with
the keyword: `Closes #N.` Work that is not finished is `Refs #N`. Never put
close, fix or resolve in front of an issue number in prose.
`scripts/check_close_keywords.py` enforces this and lists the phrases that
went wrong.

## The `human-read` label

A pull request that changes a risky path (the list is in
`scripts/check_human_read.py`: workflows, the ruleset, `.claude/`, this file,
`secrets/`, `ansible/`, `tofu/`, the gates' own scripts, the coverage and
mutation floors and `scripts/cloud-setup.sh`) fails the
required check *Human read* until it carries `human-read`. That label is the
owner's mark of having read the diff. Never add or remove it, ask a tool or
another session to, or suggest a way round the check: GitHub cannot tell your
actions from the owner's, so this rule is the whole of the control (ADR-0175). When a
pull request of yours waits on it, say so and name the paths.

## Records and current-state documents

Two kinds of document, edited differently:

- **Records** are never rewritten. `docs/changelog.md` is dated and newest
  first, and a correction is a new entry that names the one it corrects. A
  new entry is never typed into `changelog.md`: it is a file,
  `docs/changelog.d/YYYY-MM-DD-<slug>.md`, folded in weekly by a pull request
  a workflow opens (ADR-0169, and that directory's README). An older runbook
  that says "add a `docs/changelog.md` entry" means such a file. An
  accepted ADR in `docs/adr/` is immutable: a changed decision is a new ADR
  that supersedes it. An old ADR that says something has not happened yet
  stays as written. An exercise in `docs/exercises/` is a record too: a re-run
  is a new file. So is a page in `docs/runbooks/records/`, a one-off procedure
  that is done. It may still be followed, and some alerts link to one, but a
  re-run or a changed procedure is a new runbook in `docs/runbooks/`. Only its
  link targets are ever edited.
- **Current-state documents** must stay true: `README.md`,
  `docs/hardware.md`, `docs/network.md`, `docs/architecture.md`,
  `docs/security.md`, `docs/roadmap.md`, `docs/assurance-case.md`,
  `.bestpractices.json`, `docs/runbooks/` (except `records/`) and
  `docs/diagrams/`. When a fact changes, grep for every current-state document
  that states it and change them all in one PR.

`docs/roadmap.md` states its own rules at the top. Two that bite:

- A purchase enters or leaves only through *Everything still to buy*. README's
  "N items now, M later" is checked against that table by `scripts/check_docs.py`.
- When an issue closes, its entry leaves the roadmap and anything worth
  keeping goes to the changelog in the same PR.

## Where the truth lives

- `docs/network.md` is the authority for hosts and addresses, and
  `docs/hardware.md` for the rack and the parts. The diagram restates them.
  `docs/diagrams/current/network.svg` is hand-written SVG. After editing it,
  re-render the PNG with
  `rsvg-convert --zoom=1.5 docs/diagrams/current/network.svg -o docs/diagrams/current/network.png`
  and commit both.
- Image versions live only in `stacks/<stack>/compose.yaml`, and in the
  digest-pinned `FROM` of a stack's Dockerfile (ADR-0147). Prose never pins a
  version; `scripts/check_docs.py` fails it.
- Counts in prose (alert rules, dashboards, ADRs, runbooks) are checked
  against the files. Adding one means updating the count.
- Never hand-edit between `<!-- BEGIN GENERATED … -->` markers: the block is
  written from its sources by `scripts/gen_docs.py`. Edit the source (a unit's
  `Description=` or `OnCalendar=`), run `make docs`, and commit both.
  `make docs-check` runs in CI.

## Secrets and what is never published

- Secrets live only in `secrets/*.sops.yaml`. Never print, commit or paste a
  decrypted value, and never track a rendered `.env` or key file.
- What stays out of every file is set by `docs/security.md`, *What this
  repository deliberately does not publish*. Read that section before writing
  anything about the network or the house; it is the authority, and this
  file does not restate it.
- In a session on a lab host, where `.claude/settings.json` applies, it asks before
  `ansible-playbook`, `tofu apply` or `destroy`, `make up`, `down`, `restart`, `restore`,
  `converge` and the `converge-*` targets, and a checker's rewrite or issue mode (`--write`,
  `--update`, `--fix`, `--sync-issue`). It denies `make nuke`, `make secrets-show`,
  `make secrets-get` and every force-push, `--force-with-lease` included. Say what the command
  will change before asking.

## Cloud sessions

`CLAUDE_CODE_REMOTE=true` means a Claude Code cloud VM: no LAN, no secrets. The docs give about
30 GB of disk; the verification runs on 2026-12-01 measured 51 to 52 GB free. Either way it is
not room for `make validate`.

- Cannot be done here: anything that reaches a lab host or the house; sops/age decryption (no key
  exists, and never ask for one); `make validate` (it pulls about 38 GB). Hand host work to an SSH
  session on the lab host. Leave image-booting checks to CI.
- Project threads: a thread in a claude.ai project loads this file and the skills,
  but runs none of `.claude/settings.json`: no SessionStart hook (dockerd not started, no
  banner), no Stop or lint hooks, no permission rules, no `env`
  ([docs](https://code.claude.com/docs/en/claude-projects)). So in a thread: if `docker info`
  fails, run `bash .claude/hooks/session-start.sh` first; run the `verify` skill before every
  commit, docs-only ones included; and keep the deny rules yourself (no decrypting, no printing
  the environment, no force-push). A thread VM without `/var/lib/homelab-cloud` is not on the
  `HomeLab` environment: say so, because its linters will skip. The project's threads use the
  environment chosen in its settings, under Environment.
- Docker: the SessionStart hook starts dockerd (outside threads; see above). The seven
  `lint`-profile images are pre-pulled; any that are missing, the banner starts pulling in the
  background (`/var/log/homelab-pull.log`). Containers have no internet except through the proxy, so a container that needs network is
  expected to fail here.
- Setup: the `HomeLab` environment's setup script runs `scripts/cloud-setup.sh`, and new sessions
  start from a snapshot of the result. A change to `cloud-setup.sh` on `main` does not rebuild that
  snapshot: only an edit to the environment's setup script or allowed hosts does, or the cache
  expiring after about seven days. When a PR changes `cloud-setup.sh` or a pin file it reads
  (`scripts/requirements.txt`, `scripts/requirements-lint.txt`, `ansible/requirements*.txt`,
  `ansible/requirements.yml`), say in it
  that the user must bump the `rev` line in the environment's setup script once it merges. A
  rebuild after a bump can take about an hour, so a session started sooner can still read
  "Snapshot stale": wait, re-check in a brand-new session, and never bump again to chase it. The
  SessionStart banner, printed by `scripts/cloud-setup.sh --banner`, says "Snapshot stale" when
  `main`'s copies of those files differ from the ones that provisioned it.
- Trust: the SessionStart hook runs the checked-out branch's copy of `.claude/hooks/` and
  `scripts/cloud-setup.sh` as root in the VM, so never open a session in this environment on a
  branch from an outside contributor's pull request. The VM holds no secrets; the exposure is the
  session's push access to this repository.
- The environment's setup script, allowed hosts and variables are recorded in
  `docs/runbooks/verify-the-cloud-environment.md`, *The environment's settings*. The UI is the
  live copy; mirror a change there into that section in the same sitting.
- Stop hook (`.claude/hooks/stop-checks.sh`): once the branch changes anything, Claude cannot
  finish until `check_docs.py` and then `gen_docs.py --check` pass. It never rewrites a file; for
  a stale GENERATED block, run `make docs` and commit the result. Where `origin/main` is not
  fetched it skips with a note on stderr. The hooks are conveniences with no tests of their own;
  CI is the gate.
- Lint hook (`.claude/hooks/lint-edited.sh`, PostToolUse, async): after each edit it runs
  `lint.sh --only` with the linters for that file, and a failure arrives as context on the next
  turn. Fix it then; CI's `lint.sh --require-all` is still the gate.
- Skills in `.claude/skills/`. `verify` is the one Claude runs itself, before each commit (the
  checks below). The rest are invoked by name only: `/ship`, `/docs-only`, `/new-adr`,
  `/fixture`, `/verify-cloud` (the runbook's prompt), `/sync` (rebase on main), `/host-handoff`
  (a paste-ready block for an SSH session on a lab host) and `/correct` (a correcting changelog
  entry plus the current-state fixes). Two slash commands sit in `.claude/commands/`:
  `weekly-audit` (the prompt `weekly-audit.yml` runs) and `wall-critique`.
- PRs: `gh pr`/`gh issue` fail (GraphQL blocked). Use the GitHub tool or `gh api repos/Gerrrt/HomeLab/...`.
- Never print environment variables wholesale (`env`, `printenv`, `set`). Name the one you need.
- Checks by path (run the matching rows; `verify` does this):
  - any change: `python3 scripts/check_docs.py`, `./scripts/lint.sh`
  - docs/changelog.d/**: `python3 scripts/fold_changelog.py --check`
  - scripts/*.py: `python3 <file> --self-test` for each touched checker, `./scripts/self-tests.sh`,
    `./scripts/check_negative_fixtures.sh`
  - *.sh: covered by lint.sh (shellcheck); plus `./scripts/self-tests.sh` if a checker changed
  - stacks/**/compose.yaml: `./scripts/seed-validation-env.sh`, then `docker compose -f <file> config -q`,
    `python3 scripts/check_image_pins.py`; service boots: CI
  - stacks/*/prometheus/**: `promtool check rules` and `promtool test rules` on the touched files
    (or `make check-rules`), `python3 scripts/check_rule_tests.py`; stacks/*/loki/**:
    `make check-loki-rules` and `python3 scripts/attack_layer.py --check` (Loki's behaviour tests
    need Docker: CI)
  - ansible/**, tofu/**, packer/**, .github/workflows/**: covered by lint.sh (ansible-lint, tofu, packer,
    actionlint, zizmor)
  - a workflow added, or a `uses:` line added or changed, in .github/workflows/**: `actions.lock` must be
    regenerated with `gh actions-lock` (ADR-0170), or CI's lockfile step fails. It needs GraphQL, which a
    cloud session cannot reach, so hand that step to a workstation; never edit the lockfile by hand.
    Dependabot's own action bumps regenerate it themselves
  - systemd/**: check_docs.py; behaviour on hosts only
