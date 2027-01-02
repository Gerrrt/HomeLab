- **Lab domain: Domain Admins are to lose network logon on members
  ([#2570](https://github.com/Gerrrt/HomeLab/issues/2570)). Written, not applied.**
  The RBCD and relay exercises both read `titan`'s SAM as `AD\Administrator`, and
  with them recorded
  [ADR-0246](../adr/0246-deny-domain-admins-network-logon-on-members-and-give-the-servers-a-tier-1-group.md)
  supersedes ADR-0142. *Deny Tier 0 Logon on Members* now names Domain and
  Enterprise Admins in all three of its rights, and a new `Tier 1 Admins` group,
  holding `t1-admin`, administers `titan` and `ramuh`.
  - **No guest has changed.** It is applied from `phoenix` after
    [#2569](https://github.com/Gerrrt/HomeLab/issues/2569) is recorded, by the
    steps in `build-the-lab-domain.md` §5. Until then a plain `verify.yml` fails
    on the new checks.
  - **Every member's SAM held the domain Administrator's hash.** `roles/base` set
    the members' local Administrator from `LAB_ADMIN_PASSWORD`, so the two SAM
    reads were already a way to a DC. The members now get
    `LAB_MEMBER_ADMIN_PASSWORD`. Applying that, and resetting `AD\Administrator`,
    waits for nothing.
  - **`t0-admin` gets its own password.** A rebuild gave all three tier admins
    one, so `t1-admin`'s hash from a server would also have opened a DC.
  - **`phoenix.env` needs `LAB_MEMBER_ADMIN_PASSWORD` and
    `LAB_TIER0_ADMIN_PASSWORD` before the next run of any tag.**
