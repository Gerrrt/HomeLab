- **The backups are encrypted to keys no host holds** (ADR-0206). The volume
  sets, the media tier's and the wiki's, and the firewall and switch exports
  that `prometheus` writes now go to the operator's key on `desktop-02` and
  the second on the offline medium, the new backup rule in `.sops.yaml`;
  `prometheus`'s own key opens its stack's secrets only. Each backup is
  checked in the stream before it is encrypted. The nightly verify checks
  each archive's recipients and its MANIFEST sha256 without a key, and
  `--decrypt` makes it decrypt. A restore, the wiki's `--prove` and the
  monthly drill bring the operator's key for one run
  (`restore-the-stack.md`, *Bring the operator's key for one run*). The drill
  lost its timer and is run by the operator (`make restore-drill KEY=…`);
  `RestoreDrillMissed` is the reminder. Refs Gerrrt/Lemmiwinks#426.
