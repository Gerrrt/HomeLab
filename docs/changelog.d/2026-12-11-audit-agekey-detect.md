- **`install-host-audit.sh` no longer thinks every host has an age key.** It
  asked for sops whenever its generated rules named `homelab_agekey`, and the
  section heading always does, so on `oracle`, which has no age key and no
  sops, `--install` refused. It now reads the key from rule lines only. A
  self-test case covers a host with no age key. Refs Gerrrt/Lemmiwinks#429.
- **`install-host-audit.sh` waits for audit's own rule load before its
  own.** On `oracle`, where auditd started for the first time during the
  install, audit 4's `audit-rules.service` loaded `rules.d` at the same moment
  as the installer, and the kernel refused a rule as already present. The
  installer now starts that oneshot, which waits for it, before loading.
  Refs Gerrrt/Lemmiwinks#429.
