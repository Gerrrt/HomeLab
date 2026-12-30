# ADR-0236: Keep `trinity` out of the firewall's recovery, and hold no spare

**Status:** Accepted · 2026-12 · supersedes decisions 3 and 4 of
[ADR-0034](0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md)
and the reservation of `zion` in
[ADR-0038](0038-name-the-nas-smaug-and-reserve-zion-for-the-box-that-does-not-exist.md)

## Context

ADR-0034 gave one ProDesk two jobs. `trinity` hosts the sensitive tier, and if
`morpheus` died it was to be wiped and have the firewall restored onto it.
ADR-0034 deferred a dedicated cold spare, and ADR-0038 reserved the name
`zion` for that box should it ever be bought.

The restore was rehearsed on `trinity` on 2026-09-27, before it held anything
([#92](https://github.com/Gerrrt/HomeLab/issues/92)). The tier has held the
household's real data since the next day: its passwords, photos and documents.

On 2026-12-29 a reading of `trinity` found its Intel I226 network card gone
from the PCI bus since 2026-11-06. That card was there only for the restore.
Asked about it, the operator said that `trinity` will not be used to restore
the firewall, that this was only ever meant for `zion`, and that `zion` was
never going to be a real machine here.

## Decision

1. **`trinity` is the sensitive tier's host and nothing else.** It is not wiped
   for a firewall restore.
2. **The estate holds no spare firewall.** If `morpheus`'s hardware dies, its
   configuration is restored onto a replacement bought then.
   [`restore-the-firewall.md`](../runbooks/restore-the-firewall.md) §3 is
   written for that box. The same model with an I226 card is still what
   restores without questions.
3. **No machine will be called `zion`.** The reservation ends, and the
   dedicated cold spare leaves the roadmap.

ADR-0034's first two decisions stand: the restore was rehearsed, and the box
became the tier's host.

## Consequences

- **A dead `morpheus` is a house with no network until a replacement arrives.**
  Wiping `trinity` would have taken about 40 minutes. What is given up is that
  speed, and what is kept is the household's data and services.
- **The restore gets simpler in one place.** AdGuard, the firewall's only DNS
  forwarder, is on `trinity`. It now survives the restore, where the old plan
  wiped it.
- **The rehearsal still counts.** It proved the export restores onto this model
  with this card. A replacement is the same case if it matches both.
- **`trinity`'s missing card is no longer a fault.** Nothing there uses it. If
  it turns up, it is the card a replacement firewall needs.
- **The configuration backups matter as much as before.** They are what the
  replacement is restored from.
- **Reopened by:** the operator deciding that waiting for a replacement is too
  long. That is a purchase, not a second job for `trinity`.
