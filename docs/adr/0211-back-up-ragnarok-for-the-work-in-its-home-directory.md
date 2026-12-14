# ADR-0211: Back up `ragnarok` nightly, for the work in its home directory

**Status:** Accepted · 2026-12 · amends
[ADR-0053](0053-run-pbs-on-saruman-with-its-datastore-on-smaug-over-nfs.md)
and the backup-guest half of
[ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)

## Context

`ragnarok` (VMID 130 on `gandalf`) is where HackTheBox and practice work
happens since [ADR-0209](0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md).
Its terminal environment is `dotfiles-Offense`, and that layer decides where
the work lives:

- `mklab <box>` makes `~/labs/<box>` (`$LABS_DIR`), with `scope/scope.txt`,
  `notes.md`, a `writeup.md` and a `loot/` tree.
- `mkengagement` makes `~/engagements/<name>` (`$ENGAGEMENTS_DIR`), kept
  apart from the labs on purpose.
- `bhce` writes its BloodHound collector zips into the active one's
  `loot/bloodhound/`.

None of that is in a repository, and none of it should be. `.gitignore` in
`dotfiles-Offense` refuses it, because it is engagement data. Two things
follow:

- **A rebuild deletes all of it.** The range is rebuilt, not repaired
  ([ADR-0017](0017-buy-ifrit-for-iops-and-keep-the-range-disposable.md)).
  Changing the template means `tofu destroy` and `apply` of 130, and that
  takes `/home/kali` with it.
- **The disk fills.** The VM has 64 GiB. After the `dotgibson` layers it had
  about 25 GB free on 2026-12-13. Loot, packet captures and collector output
  grow with every box, and writeups pile up behind them.

On 2026-12-13 Garrett asked for the long-term fix rather than a stopgap, and
for it to fit the `dotfiles-Offense` layout rather than replace it. He also
asked whether HackTheBox data should go into `eden`'s BloodHound.

Four ways to get the work off the VM were weighed against the decisions
already in force:

1. **Mount a share from `smaug` on `ragnarok`.** That would be a new
   `morpheus` pass from the attack VM into CasaBonita, and a write path into
   the NAS from the one host that sits on HackTheBox's VPN with strangers.
   ADR-0209 says it is reopened "if `ragnarok` is ever given a credential
   for anything in the estate". Refused.
2. **Have `smaug` pull from `ragnarok` over SSH.**
   [ADR-0016](0016-open-casabonita-inward-and-keep-it-terminal-outward.md)
   says "Nothing on CasaBonita initiates anywhere." Refused.
3. **Have an estate host pull from `ragnarok` over SSH, and write to
   `smaug`.** That works within ADR-0016. But an estate host would open
   sessions to, and parse what comes back from, a machine that strangers on
   the VPN can reach. rsync has had client-side bugs that a malicious server
   could exploit. The puller would be `phoenix` or `golem`, and each holds
   more than this data is worth.
4. **Have `gandalf` back the VM up to `golem`.** PVE reads the guest's disk
   from the hypervisor. Nothing in the guest takes part, so a compromised
   `ragnarok` cannot reach the backup path, and it learns nothing new. The
   chunks land on `erebor/pbs` on `smaug`, which TrueNAS already snapshots
   (ADR-0053). This is the shape that ADR-0091 used for `garuda`'s case
   notes and ADR-0143 used for `phoenix`'s state.

## Decision

**`gandalf` backs `ragnarok` up to `golem` every night, encrypted, into its
own PBS namespace with long retention. The work stays where `dotfiles-Offense`
puts it.**

- **Nothing changes on `ragnarok`, or in `dotfiles-Offense`.** `$LABS_DIR`
  and `$ENGAGEMENTS_DIR` keep their defaults, and `mklab`, `labs`, `bhce` and
  `mkreport` work as they do now. The VM holds no new key, token or mount.
- **The job.** A backup job on `gandalf` at `22:00`, after `Saruman`'s
  `21:00`. It selects VMID `130`, uses snapshot mode with the guest agent's
  filesystem freeze, and keeps every backup on the PVE side
  (`keep-all`). PBS's prune decides retention.
- **Its own namespace, `range`, on the `erebor` datastore.** It gets a prune
  job of its own: 7 daily, 4 weekly, 12 monthly and 5 yearly. That retention
  is what makes this an archive rather than a rollback. Once a retired box
  has been through a nightly run, deleting it from `~/labs` is safe, and it
  can still be restored years later. The existing `daily` prune job is set
  to `--max-depth 0`. A PBS prune job with no depth recurses into every
  namespace below its own, so without the change its 3-month retention
  would apply to `range` too.
- **A token that can only back up into `range`.** It is `gandalf@pbs!gandalf`,
  with `DatastoreBackup` on `/datastore/erebor/range` and nothing on the
  datastore's root. `gandalf` cannot read or prune `Saruman`'s backups.
- **Encrypted with a key of its own.** `--encryption-key autogen` on
  `gandalf`. A copy goes into `secrets/lab.sops.yaml` as
  `PBS_ENCRYPTION_KEY_GANDALF`, and a paper copy goes where the age key's
  backup lives, as `Saruman`'s key does (`build-the-backup-guest.md` §7).
- **`golem` admits `gandalf` to `8007` and nothing else.** That is one line
  in its `nftables` ruleset, `10.0.30.30` to `8007`, separate from the
  `admin` set, so `gandalf` gets no SSH. Both hosts are on VLAN 30, so
  `morpheus` gets no new rule.
- **BloodHound for HackTheBox runs on `ragnarok`, and its graph is
  disposable.** Kali's own `bloodhound` package is BloodHound CE, installed
  with `apt` over the 443 that ADR-0209 already opens. The graph is cleared
  between boxes. The collector zips are what is kept, and `bhce` already
  writes them into the box's `loot/`, so they are backed up with everything
  else. `eden`'s instance stays the lab domain's alone, because its graph
  is the baseline that [ADR-0191](0191-diff-bloodhound-snapshots-against-the-weakness-tags.md)
  diffs against. A separate BloodHound VM on `gandalf` would cost memory and
  buy no storage.
- **Client data is not covered.** This covers practice work: HackTheBox,
  Proving Grounds, CTFs and the home lab. A paid engagement's data is
  governed by its contract and rules of engagement. Those can forbid
  copying it to a home NAS at all. Whether `~/engagements/<client>` may go
  into this backup is decided per engagement, before it starts. When it may
  not, that client's work goes on a host the contract allows.

## Consequences

- **The range host holds a credential for the estate.** It is a PBS token,
  scoped to writing backups into one namespace. A guest escape from
  `ragnarok` to `gandalf` would get that token: enough to fill the datastore
  or write junk into `range`, and not enough to read or delete anything
  else. The TrueNAS snapshots of `erebor/pbs` are still the copy that no PBS
  client can touch. ADR-0209's reopening clause is about the VM, and the VM
  holds nothing new.
- **`golem`'s PBS API answers one more host.** `security.md`'s row for
  `golem` names `Saruman` and Hicks. It now also names `gandalf`, on `8007`
  alone.
- **The disk stops being the archive.** Local space only has to hold the
  boxes in progress and the BloodHound install, which is about 5 GB once.
  When it runs short, the oldest retired boxes are deleted locally after a
  backup has run. [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md)
  §6 has the one-line checks.
- **A restore is file-level.** PVE's file restore browses the backup's
  `/home/kali` and downloads a directory as a zip. A rebuilt `ragnarok`
  gets its work back that way, not by restoring the whole VM over the new
  one. That would undo the rebuild.
- **The datastore grows by what `ragnarok` changes.** PBS deduplicates, so
  the first backup is the VM's used space, about 40 GB, and each later one
  is the blocks that changed. Retention of five years on a host that churns
  tools could reach a few hundred GB. `erebor` is an 18 TB mirror.
- **ADR-0017's "the range is disposable" still holds for the machine.** The
  template, the VM and its tooling are rebuilt from this repository. What is
  kept is the work done on it, which was never in the repository.
- **This decision is reopened** if a paid engagement's data needs to be
  kept, or if `ragnarok` stops being the only range guest worth keeping
  anything from.
