- **`tofu/` matches the three range guests again.** A full `tofu plan` wanted to
  change `ragnarok`, `fimbulwinter` and `gjallarhorn`, and applying it would
  have rebooted all three. The code was wrong, not the guests, so nothing was
  applied.
  - **Secure Boot is set per guest.** `module.range_guest` declared it off for
    all of them, which fits only `ragnarok`'s Kali template. The other two are
    clones of 901, which has it on, and both run with it on. The provider does
    not apply the setting to a clone, and the runbooks plan one guest at a time
    with `-target`, so no build showed the difference. An untargeted apply would
    have replaced both EFI disks with empty ones.
  - **`ragnarok` declares the operator's key.** It had been added to the VM's
    cloud-init by hand. `var.ragnarok_operator_key_file` names it now, so a
    rebuild keeps it.
