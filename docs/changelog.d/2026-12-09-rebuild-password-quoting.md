- **The lab-domain password snippets paste into zsh again.** The snippets that
  generate the rebuild's password pair, `LAB_TIER_ADMIN_PASSWORD` and
  `LAB_ENDPOINT_ADMIN_PASSWORD` all ended in `…)Aa1!"`. Pasted into an
  interactive zsh, `phoenix`'s login shell, `!"` inside double quotes is
  history syntax, so the paste stopped at a `dquote>` prompt and wrote nothing.
  Found during the first Phoenix drill. The suffix is now `"'Aa1!'`, single
  quoted, which interactive zsh and bash both run
  ([`build-the-lab-domain.md`](../runbooks/build-the-lab-domain.md)).
  The endpoint key step had the same kind of fault: it prompted with
  `read -rsp`, which in zsh, root's shell on `Saruman`, reads from a
  coprocess, so `KEY` stayed empty and the script refused it. It now prompts
  with `printf` and checks the key's format, without printing it, before the
  `qm` line.
