---
name: correct
description: Correct a wrong fact with a new changelog entry and fix it in every current-state document.
disable-model-invocation: true
argument-hint: "<what was wrong>"
---
1. Find the changelog entry that states the wrong fact, in docs/changelog.md or as a file in
   docs/changelog.d/. Never edit it: it is a record.
2. Add a new entry file, docs/changelog.d/<today>-<slug>.md (its README says how), that names the
   one it corrects by date and its first words, says what was wrong and what is true.
3. Grep the current-state documents CLAUDE.md lists (README.md, docs/hardware.md, docs/network.md,
   docs/architecture.md, docs/security.md, docs/roadmap.md, docs/assurance-case.md,
   .bestpractices.json, docs/runbooks/, docs/diagrams/) for
   the same wrong fact, and fix every one. An accepted ADR is not edited; a changed decision is a
   new ADR (/new-adr).
4. If an SVG under docs/diagrams/current/ changed, re-render its PNG (CLAUDE.md says how).
5. Run `python3 scripts/check_docs.py`, then read `.claude/skills/ship/SKILL.md` and carry out all
   its steps in the same PR. It is not a skill to invoke (`disable-model-invocation`), so follow the file.
