---
name: new-adr
description: Create the next ADR with a number no open PR already uses.
disable-model-invocation: true
argument-hint: "<short title>"
---
1. `git fetch origin main`. On main: `git ls-tree --name-only origin/main docs/adr/ | grep -oE '[0-9]{4}' | sort -n | tail -1`.
2. Numbers taken by open PRs:
   for n in $(gh api 'repos/Gerrrt/HomeLab/pulls?state=open&per_page=100' --jq '.[].number'); do
     gh api "repos/Gerrrt/HomeLab/pulls/$n/files?per_page=100" --jq '.[].filename'; done \
     | grep -oE '^docs/adr/[0-9]{4}' | grep -oE '[0-9]{4}' | sort -n | tail -1
3. Next = highest of the two + 1, zero-padded to four digits. Say which PR held a number you skipped.
4. Copy the structure of the newest ADR on main. File: docs/adr/NNNN-<kebab-title>.md.
5. Update every count or index check_docs.py asserts (run it). Then read `.claude/skills/ship/SKILL.md`
   and carry out all its steps. It is not a skill to invoke (`disable-model-invocation`), so follow the file.
