---
name: ship
description: Run the checks this branch needs, write the four-section PR body, and open the PR.
disable-model-invocation: true
argument-hint: "[issue number and Closes/Refs]"
---
1. `git fetch origin main`. Changed paths = `git diff --name-only origin/main...HEAD` plus uncommitted.
2. Run every row of CLAUDE.md "Checks by path" that matches. Never `make validate` in a cloud
   session. Report each check as PASS, FAIL or SKIP with its reason. Never call a SKIP a pass.
3. Write the body from the repo's PR template under .github/ with all four sections filled
   (What changed, Why, Blast radius with its checklist, Verification). Save it to /tmp/pr-body.md.
4. Check close keywords: run `python3 scripts/check_close_keywords.py --help` first, then check
   /tmp/pr-body.md with it. Use "Closes #N" only when the PR finishes the issue, otherwise "Refs #N".
5. Commit, push the branch, then open the PR. In a cloud session `gh pr create` fails (GraphQL is
   blocked); use the built-in GitHub tool, or:
   gh api repos/Gerrrt/HomeLab/pulls -f title="<conventional title>" \
     -f head="$(git branch --show-current)" -f base=main -F body=@/tmp/pr-body.md
6. Reply with the PR URL and the check table. Nothing else.
