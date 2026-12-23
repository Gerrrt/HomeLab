---
name: docs-only
description: Checks for a change that touches only Markdown, ADRs, runbooks or diagrams.
disable-model-invocation: true
---
1. Confirm every changed path is *.md, docs/**, or docs/diagrams/**. If not, stop and use /ship.
2. Read docs/security.md "What this repository deliberately does not publish" if the text
   mentions the network, hosts or the house.
3. Carry out step 2 of `.claude/skills/ship/SKILL.md` (what this branch made obsolete), then
   `.claude/skills/verify/SKILL.md` (the checks, and its PASS/FAIL/SKIP table): it
   adds `gen_docs.py --check` and the changelog.d fold check to `check_docs.py` and `lint.sh`.
4. If docs/diagrams/current/*.svg changed, re-render its PNG with `rsvg-convert --zoom=1.5`
   as docs/diagrams/README.md describes.
5. Read `.claude/skills/ship/SKILL.md` and carry out its steps 4 to 7. It is not a skill to invoke
   (`disable-model-invocation`), so follow the file.
