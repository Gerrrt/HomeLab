- **The SSH login allow-list stays public, as an accepted residual.**
  `docs/security.md`, *What this repository deliberately does not publish*,
  now says why `SshLoginOutsideExpectedSet`'s list, the accounts and the key
  names are published: git history already holds them, the scripts the hosts
  run name the same accounts, and the logins it names are held by forced
  commands and the backup gate as well as by the alert. Refs
  Gerrrt/Lemmiwinks#430.
