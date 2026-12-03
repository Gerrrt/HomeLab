---
name: verify
description: Run this branch's checks before a commit. Use before every commit, docs-only ones included, and before /ship opens a PR.
---
1. In a cloud VM (`CLAUDE_CODE_REMOTE=true`) where `docker info` fails, nothing ran at session
   start (a project thread runs no repository hooks): run `bash .claude/hooks/session-start.sh`
   and read its banner. If `/var/lib/homelab-cloud` does not exist, this VM is not on the
   `HomeLab` environment; say so, since the linters that need its images will skip.
2. `git fetch origin main`. Changed paths = `git diff --name-only origin/main...HEAD` plus
   uncommitted and untracked files.
3. Always: `python3 scripts/check_docs.py`, then `python3 scripts/gen_docs.py --check` (on a
   failure run `make docs` and stage the result), then `./scripts/lint.sh`, with
   `--require-all` when `/var/lib/homelab-cloud` exists.
4. Run every other row of CLAUDE.md "Checks by path" that matches a changed path. Never
   `make validate` in a cloud session.
5. Report one line per check: PASS, FAIL or SKIP with its reason. A SKIP has not passed.
   Fix every FAIL before committing; if one cannot be fixed here, stop and say why.
