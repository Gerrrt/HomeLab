---
name: ship
description: Remove what this branch made obsolete, run the checks it needs, write the four-section PR body, and open the PR.
disable-model-invocation: true
argument-hint: "[issue number and Closes/Refs]"
---
1. `git fetch origin main`. Changed paths = `git diff --name-only origin/main...HEAD` plus uncommitted.
2. List what this branch made obsolete, and remove it in this PR. Read the whole diff, then
   grep the repository for each name, path, flag, number and behaviour it changed or removed.
   Look for:
   - a comment or docstring that is now false
   - a script, function, make target, variable or file that nothing calls any more
   - a sentence that only restates the change, in a comment or a document
   - a count or list that is now wrong
   Only what this branch made obsolete: anything already stale before it is one line in the
   reply, not an edit. Never touch a record (CLAUDE.md, *Records and current-state documents*).
   Before removing something "nothing calls", grep for its name without its extension too, in
   the Makefile, systemd/, .github/, ansible/ and docs/runbooks/. If a caller could be outside
   this repository, such as a host's timer, keep it and say so.
   Write the list as `path:line: what, why obsolete, removed or kept`. If there is nothing,
   write "Nothing made obsolete" and the names you grepped for.
3. Carry out .claude/skills/verify/SKILL.md (the checks, and its PASS/FAIL/SKIP table). Never
   call a SKIP a pass.
4. Write the body from the repo's PR template under .github/ with all four sections filled
   (What changed, Why, Blast radius with its checklist, Verification). Put step 2's list under What changed.
   Save it to /tmp/pr-body.md.
5. Check close keywords: run `python3 scripts/check_close_keywords.py --help` first, then check
   /tmp/pr-body.md with it. Use "Closes #N" only when the PR finishes the issue, otherwise "Refs #N".
6. Commit, push the branch, then open the PR. In a cloud session `gh pr create` fails (GraphQL is
   blocked); use the built-in GitHub tool, or:
   gh api repos/Gerrrt/HomeLab/pulls -f title="<conventional title>" \
     -f head="$(git branch --show-current)" -f base=main -F body=@/tmp/pr-body.md
7. Reply with the PR URL, step 2's list and the check table. Nothing else.
