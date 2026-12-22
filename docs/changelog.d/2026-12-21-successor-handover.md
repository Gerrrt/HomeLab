- **The successor handover is true again** after the 2026-12-21 audit
  ([`successor-handover.md`](../runbooks/successor-handover.md)). It now names
  every host's stack, not one; says `stacks/lab` runs on `alexander` and what
  stopping it loses; lists every `ALERTMANAGER_*` key rather than "four URLs";
  names all the `secrets/*.sops.yaml` files and `key-recipients.sh --stack`;
  says `make validate` is not all of CI; puts the laptops' switch on the UPS,
  where it has been since 2026-09-08; drops the old switch's undeletable
  community from the lost-key path; sends a newcomer to Grafana from the
  `Admin_Workstations` alias; and adds the sensitive tier's restore to the
  reading order. [`security.md`](../security.md) names that switch as the
  MokerLink, not the TP-Link it replaced.
