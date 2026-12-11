- **`install-host-audit.sh` no longer thinks every host has an age key.** It
  asked for sops whenever its generated rules named `homelab_agekey`, and the
  section heading always does, so on `oracle`, which has no age key and no
  sops, `--install` refused. It now reads the key from rule lines only. A
  self-test case covers a host with no age key. Refs Gerrrt/Lemmiwinks#429.
