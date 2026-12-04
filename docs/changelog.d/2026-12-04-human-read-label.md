- **A risky pull request now waits for the owner to read it.** A pull request
  that changes a workflow, the ruleset, `CLAUDE.md`, `.claude/`, `secrets/`,
  `.sops.yaml`, `ansible/`, `tofu/` or a gate's own script fails the new
  required check *Human read* until it carries the `human-read` label, and a
  push takes the label off. Claude is barred from the label by `CLAUDE.md`,
  because GitHub cannot tell Claude's actions from the owner's on the same
  token. The checker is read from the base commit. New control CHG-03. The
  ruleset change needs `make apply-ruleset` by an administrator
  ([ADR-0175](../adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)).
