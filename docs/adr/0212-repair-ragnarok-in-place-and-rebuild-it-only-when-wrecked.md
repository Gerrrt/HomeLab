# ADR-0212: Repair `ragnarok` in place, and rebuild it only when it is wrecked

**Status:** Accepted · 2026-12 · supersedes, for `ragnarok` alone, the
"rebuilt, not repaired" rule of
[ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)

## Context

[ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md) made the
range disposable. The targets are disposable because they are deliberately
vulnerable images. The attack VM was disposable because "the attack VM's
value is a configuration that can be rebuilt". So every change went through
the template: edit `tpl-kali`, then `tofu destroy` and `apply` of 130, then
`finish-attack-vm.sh`. [ADR-0209](0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)
did exactly that for the desktop.

That stopped being true when `ragnarok` became Garrett's daily HackTheBox
desktop. Its value is now mostly what was done on it:

- the `dotgibson` layers (`dotfiles-Debian`, then `dotfiles-Offense`),
  bootstrapped and tuned by hand;
- browser state, the VPN profiles under `$ATTACKBOX_VPN`, and tools added
  between boxes;
- the work in `~/labs` and `~/engagements`, which
  [ADR-0211](0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)
  now backs up.

A routine destroy and apply throws all of that away to pick up a template
change. On 2026-12-13 Garrett said he wants to rebuild `ragnarok` only when he
has wrecked it and needs a clean box.

## Decision

**`ragnarok` is repaired in place. It is destroyed and rebuilt only when it
is wrecked.**

- **A change is applied to the running VM.** A package goes in with `apt`. A
  setting changes on the box or through `finish-attack-vm.sh`, which already
  writes its files and proves its checks on every run without a rebuild.
  `tofu apply` changes that the provider makes in place, such as cores,
  memory or a larger disk, are fine. A plan that would replace VM 130 is
  stopped and read first.
- **`tpl-kali` (902) is still kept current.** It is what a wrecked
  `ragnarok` comes back from. A change that is made in place and should
  survive a rebuild also goes into 902's preseed or into
  `finish-attack-vm.sh`, in the same pull request.
- **A rebuild is for a wrecked box.** That means broken beyond a reasonable
  evening of repair, or suspected of being compromised through the
  HackTheBox VPN. It is `tofu destroy` and `apply` of 130, then
  `finish-attack-vm.sh`, then the `dotgibson` bootstrap, then the work
  restored from ADR-0211's backup.
- **The targets stay disposable.** VMIDs 100 to 102 on `vmbr1` are still
  rebuilt, not repaired, as ADR-0017 decided.

## Consequences

- **`ragnarok` can drift from `tpl-kali`.** A fix made on the box and not
  carried back to 902 or `finish-attack-vm.sh` is lost at the next rebuild.
  The rule above is the only guard. `finish-attack-vm.sh` still proves the
  isolation on every run, so drift cannot quietly undo the scope.
- **A compromise is handled by rebuild, not by cleaning.** Anything that
  suggests something on the VPN got in is a wreck under this ADR.
- **ADR-0211's backup is what makes a rebuild cheap.** Without it, a rebuild
  would cost the work as well as the box.
- **`build-the-playground.md`'s rebuild steps still apply**, now for a
  wrecked box rather than for every change.
- **This decision is reopened** if `ragnarok` stops being a daily desktop, or
  if a second attack VM takes its place.
