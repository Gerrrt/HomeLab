# ADR-0206: Encrypt the backups to keys no host holds

**Status:** Accepted · 2026-12

## Context

`prometheus` writes every backup the estate keeps of itself: the weekly volume
sets, the media tier's state from `smaug`, the wiki's database from `oracle`,
and the nightly firewall and switch exports. Until this decision each was
encrypted to the estate's two recipients, `prometheus`'s own key and the
second on the offline medium ([ADR-0024](0024-hold-a-second-age-recipient-and-prove-each-one-separately.md)).
The nightly verify proved a set by decrypting it, and the monthly drill
([ADR-0176](0176-drill-a-restore-of-the-newest-set-every-month.md)) restored
one on a timer, both with the key on the host.

So the key on `prometheus` opened more than its own stack's secrets. Anyone
who read that one file could also read every copy of the router's and the
switch's configuration, the NAS's media state, the wiki's accounts and every
volume the estate backs up, including what sits on `oracle` and the offsite
drive. A review on 2026-12-10 raised it. The operator chose, the same day, to
take the backups off that key rather than accept it.

## Decision

**The backups `prometheus` writes are encrypted to two keys that no host
holds: the operator's, made on `desktop-02`, and the second, on the offline
medium.** `prometheus` keeps a key for its own stack's secrets and nothing
else.

- **One rule says which keys.** `.sops.yaml` gets a backup rule for the
  firewall and switch exports, which sops encrypts. `key-recipients.sh --list
  --backups` reads the same rule for the volume, NAS and wiki sets, which age
  encrypts. `check_sops_rules.py` fails if a host's key is on it, and it
  refuses to run while the first key is a placeholder.
- **Each backup is checked before it is encrypted.** The stream is read as it
  passes, by `tee` into the same check the verify used to run after
  decrypting: a tar listing that holds the volume's sentinel paths, a
  `pg_dump` that lists, an export that parses as pfSense's or RouterOS's.
  Nothing plaintext lands on a disk.
- **The nightly verify needs no key.** It checks that each archive is age
  ciphertext to exactly the recipients its MANIFEST names, and that its
  sha256 is the one the MANIFEST recorded when it was written. `--decrypt`
  makes it decrypt as well, and fails if the key given cannot.
- **Reading a backup is attended.** A restore, the wiki's `--prove` and the
  monthly drill take the operator's key, brought to `/dev/shm` on
  `prometheus` for one run and shredded after
  ([`restore-the-stack.md`](../runbooks/restore-the-stack.md#bring-the-operators-key-for-one-run)).
- **The drill loses its timer.** It still runs monthly, by the operator, and
  still records its checks; `RestoreDrillMissed` is the reminder. This
  supersedes ADR-0176's timer, and only that.

## Alternatives

- **Move the key to a hardware token on `prometheus`.** The host could still
  ask the token to decrypt, unattended, so whoever controls the host still
  reads the backups. It moves the key file, not who can use it.
- **Keep the key and accept it.** The backups would stay readable by
  anything that reads one file on a host that runs converge from `main`.
- **Encrypt to the offline medium alone.** One key that no one carries day to
  day makes every restore wait on the medium. The operator's key on
  `desktop-02` is the one used; the medium's is the one kept.

## Consequences

- A copy of `prometheus`'s key, or of its disk, opens its stack's secrets and
  no backup written from now on.
- The nightly verify now proves less on its own: that each archive is what was
  written, and is sealed to the right keys, not that it decrypts. The check
  before encryption and the monthly drill, which does decrypt, close that.
- A restore needs the operator, or the offline medium. That is the cost, and
  it is accepted: a restore is attended anyway.
- **Residuals.** `prometheus` sees each backup's plaintext as it passes, so a
  host taken over reads what it backs up from then on. Sets written before
  the change stay on the old keys until retention ages them out: seven weekly
  volume and NAS sets, fourteen wiki dumps, thirty nightly exports. The
  escrowed OpenTofu state, `secrets/tofu.sops.yaml`, is still on the estate's
  keys; moving it is a change made on `phoenix`, which holds the passphrase.
  `trinity`'s own sets stay on `trinity`'s key, the same shape on a host that
  converges only the sensitive tier.
- `docs/security.md`, `docs/runbooks/restore-the-stack.md`,
  `docs/runbooks/back-up-the-age-key.md`,
  `docs/runbooks/schedule-maintenance.md` and `stacks/wiki/README.md` say so.
