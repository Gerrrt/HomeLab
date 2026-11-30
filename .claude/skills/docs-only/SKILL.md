---
name: docs-only
description: Checks for a change that touches only Markdown, ADRs, runbooks or diagrams.
disable-model-invocation: true
---
1. Confirm every changed path is *.md, docs/**, or docs/diagrams/**. If not, stop and use /ship.
2. Read docs/security.md "What this repository deliberately does not publish" if the text
   mentions the network, hosts or the house.
3. Run `python3 scripts/check_docs.py` and `./scripts/lint.sh`.
4. If docs/diagrams/current/*.svg changed, re-render its PNG with `rsvg-convert --zoom=1.5`
   as docs/diagrams/README.md describes.
5. Hand off to /ship from step 3.
