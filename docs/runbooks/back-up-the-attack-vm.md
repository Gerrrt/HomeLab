# Runbook: Back up `ragnarok` and `gjallarhorn` to `golem`

**Target:** a nightly, encrypted backup of `ragnarok`, the attack VM (VMID 130
on `gandalf`), and `gjallarhorn`, the Sliver team server (132), into the
`range` namespace of `golem`'s `erebor` datastore.
[ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)
decided it for `ragnarok`, and
[ADR-0245](../adr/0245-back-up-gjallarhorn-beside-ragnarok.md) added
`gjallarhorn`.

> **Not yet run, as of 2026-12-29.** `gandalf` has no `golem` storage and no
> backup job. `golem` has no `range` namespace, no `gandalf@pbs` user and no
> firewall line for `gandalf`, so it does not answer it on `8007`. Until §6
> passes, neither guest has a backup.

**Time:** about an hour, most of it waiting for the first backups.

**You will need:** root on `golem` (SSH from the Mac, with its TOTP for the
web UI) and on `gandalf`, `golem`'s web UI from Hicks, `alexander` for the
SOPS step, and a printer for the paper key.

**What does not change:** `ragnarok` itself, and `dotfiles-Offense`.
`mklab` still writes `~/labs/<box>`, `mkengagement` still writes
`~/engagements/<name>`, and `bhce` still writes its zips into the active
one's `loot/bloodhound/`, so the zips are kept with the box. Nor does
`gjallarhorn`: it stays on demand, behind its own fence. The backup reads each
VM's disk from `gandalf`, so neither VM gets a key, token or mount.

Every command below is one line. Paste them one at a time.

---

## 1. A namespace, and its own retention, on `golem`

In `golem`'s web UI (`https://10.0.30.80:8007` from Hicks): *Datastore →
erebor → Content → Add Namespace*. Leave the parent as *Root*, name it
`range`, and create it.

Then, over SSH on `golem`, the retention for it. Seven daily, four weekly,
twelve monthly and five yearly, so a box deleted from `ragnarok` can still be
restored years later:

```bash
proxmox-backup-manager prune-job create range --store erebor --ns range --schedule 'daily' --keep-daily 7 --keep-weekly 4 --keep-monthly 12 --keep-yearly 5
```

The existing `daily` job prunes from the datastore's root and, with no depth
set, recurses into every namespace below. Left alone, it would apply its three
months to `range` too. Stop it at the root:

```bash
proxmox-backup-manager prune-job update daily --max-depth 0
```

Check both. `daily` must show `max-depth` `0`, and `range` must show
`ns` `range`:

```bash
proxmox-backup-manager prune-job list
```

## 2. A user and a token for `gandalf`, on `range` alone

On `golem`:

```bash
proxmox-backup-manager user create gandalf@pbs && proxmox-backup-manager user generate-token gandalf@pbs gandalf
```

Keep the token secret it prints for §4. It is shown once. Grant the
permission **to the user and to the token**, on the namespace only. A PBS
token holds the intersection of its own permissions and its user's
(`build-the-backup-guest.md` §6):

```bash
proxmox-backup-manager acl update /datastore/erebor/range DatastoreBackup --auth-id gandalf@pbs && proxmox-backup-manager acl update /datastore/erebor/range DatastoreBackup --auth-id 'gandalf@pbs!gandalf'
```

Then the fingerprint §4 pins:

```bash
proxmox-backup-manager cert info | grep -i fingerprint
```

## 3. Let `gandalf` reach `8007`, and nothing else

`golem`'s host firewall admits `22` and `8007` from its `admin` set, which is
`Saruman` and Hicks. `gandalf` gets `8007` alone, on a line of its own. Keep
this SSH session open while you do it.

```bash
cp /etc/nftables.conf /etc/nftables.conf.pre-0211
```

```bash
sed -i '/ip saddr @admin tcp dport { 22, 8007 } accept/a\        ip saddr 10.0.30.30 tcp dport 8007 accept    # gandalf, ADR-0211' /etc/nftables.conf
```

The new line must appear once, directly under the `@admin` line:

```bash
grep -n 'dport' /etc/nftables.conf
```

```bash
nft -c -f /etc/nftables.conf && nft -f /etc/nftables.conf
```

The file is already loaded at boot (`build-the-backup-guest.md` §2), so
nothing else is needed. Check it from both sides. On `gandalf` this prints
`200`:

```bash
curl -sk -m 5 -o /dev/null -w '%{http_code}\n' https://10.0.30.80:8007/
```

and on `gandalf` an SSH attempt to `golem` must time out:

```bash
ssh -o ConnectTimeout=5 -o BatchMode=yes root@10.0.30.80 true
```

A new SSH session from the Mac to `golem` must still open. If anything here
goes wrong, put the old file back on `golem` with
`cp /etc/nftables.conf.pre-0211 /etc/nftables.conf && nft -f /etc/nftables.conf`.

## 4. `gandalf` stores to it, encrypted

On `gandalf`, with the secret from §2 and the fingerprint from §2:

```bash
pvesm add pbs golem --server 10.0.30.80 --datastore erebor --namespace range --username 'gandalf@pbs!gandalf' --password '<token secret from §2>' --fingerprint '<fingerprint from §2>' --encryption-key autogen
```

```bash
pvesm status
```

lists `golem` as *active*. The key is now at
`/etc/pve/priv/storage/golem.enc` on `gandalf`, and **it is the only thing
that can read these backups.** Copy it off now, the same two ways as
`Saruman`'s (`build-the-backup-guest.md` §7). On `gandalf`, print it as one
JSON string:

```bash
jq -c . /etc/pve/priv/storage/golem.enc | jq -R .
```

On `alexander`, set it, pasting that output between the single quotes. Use
`sops set`, not `make secrets-edit`, which turns the JSON into a nested map:

```bash
cd ~/code/Gerrrt/HomeLab && sops set secrets/lab.sops.yaml '["PBS_ENCRYPTION_KEY_GANDALF"]' '<the output>'
```

Check it reads back as a key file. This must print `{"kdf":`:

```bash
sops -d --extract '["PBS_ENCRYPTION_KEY_GANDALF"]' secrets/lab.sops.yaml | head -c 7; echo
```

Commit the re-encrypted file, and in the same commit name the new key in the
two places `scripts/check_credentials.py` holds the file to, or that check
fails. In `controls/credentials.yaml`, the `gandalf-backup-key` row is already
there: replace its first `in` entry, the `held` line that says "once
back-up-the-attack-vm.md §4 adds it", with
`{sops: lab, keys: [PBS_ENCRYPTION_KEY_GANDALF]}`. In
`secrets/lab.example.yaml`, add a placeholder line beside
`PBS_ENCRYPTION_KEY`.

Then, on `gandalf`, the paper copy. It is not optional: like `Saruman`'s key,
this one must have an offline second copy, and the inventory row names it.
Print it and keep it beside the age key's backup
([`back-up-the-age-key.md`](back-up-the-age-key.md)):

```bash
proxmox-backup-client key paperkey /etc/pve/priv/storage/golem.enc --output-format text
```

## 5. The job, and the first backup

On `gandalf`. The job runs at `22:00`, after `Saruman`'s at `21:00`, and keeps
everything on the PVE side, because §1's prune job decides. `gjallarhorn` is
often off at that hour, which is fine: Proxmox reads a stopped VM's disk without
booting its operating system.

```bash
pvesh create /cluster/backup --id range-nightly --schedule '22:00' --storage golem --vmid 130,132 --mode snapshot --prune-backups keep-all=1 --enabled 1
```

```bash
pvesh get /cluster/backup --output-format json-pretty | grep -E '"(id|schedule|storage|vmid)"'
```

`vmid` must show both, `130,132`.

Then the first ones, now. `ragnarok`'s copies its used space, about 40 GB, so it
takes a while over the 1 Gb link:

```bash
vzdump 130 --storage golem --mode snapshot
```

It must end with `INFO: Finished Backup of VM 130` and no `ERROR` line. If it
warns that the guest agent's freeze failed, the backup is crash-consistent
rather than frozen. That is still usable, but check that `qemu-guest-agent` is
running on `ragnarok`.

Then `gjallarhorn`, which is smaller. It must end the same way, naming VM 132:

```bash
vzdump 132 --storage golem --mode snapshot
```

## 6. Prove a file comes back

On `golem`'s web UI: *Datastore → erebor*, choose the `range` namespace, and
check the new `vm/130` and `vm/132` snapshots are both marked **encrypted**.
Run *Verify* on each. Both must pass.

On `gandalf`'s web UI: *VM 130 → Backup*, select the backup, then *File
Restore*. Open the disk, then `home/kali/labs`. Your boxes must be listed.
Download one box's directory as a zip and open it on the Mac. That proves the
key works, not just that the backup exists.

Then the same for `gjallarhorn`: *VM 132 → Backup*, *File Restore*, open the
disk and its root partition, then `var/lib/sliver`. Sliver's files must be
listed. Download one small file and check it is not empty, then delete it from
the Mac: that directory holds the server's certificate authority and its
operators' credentials. [`build-gjallarhorn.md`](build-gjallarhorn.md) §9 is the
full restore.

## 7. Clearing space on `ragnarok`, once a box is retired

**Not before §6 has passed:** until then there is no backup to restore from.

A box can be deleted from `ragnarok` once a backup has run since you last
touched it. On `gandalf`, this prints the newest backup's time:

```bash
pvesm list golem --vmid 130 | tail -n 1
```

On `ragnarok`, as `kali`, the largest boxes first:

```zsh
du -sh ~/labs/*(N/) | sort -rh | head -n 20
```

and how much is free:

```zsh
df -h /
```

Then delete one retired box. Replace `<box>` with its directory name:

```zsh
rm -rf -- ~/labs/<box>
```

It stays restorable from §6's *File Restore* for as long as §1's retention
keeps a backup taken before the delete: five years for the yearly one.

Client engagements under `~/engagements` are a separate question. Before a
paid engagement starts, its contract and rules of engagement decide whether
its data may go into this backup at all (ADR-0211).

## 8. Write it down

Add a changelog entry under `docs/changelog.d/`, dated the day this was built,
naming each first backup's size and that §6's restore worked for both guests. Update
`docs/security.md`'s `golem` row with the date `gandalf` was admitted to
`8007`.

Then change what says this is not built yet: the note at the top of this
runbook, [`build-the-backup-guest.md`](build-the-backup-guest.md) §2 (its
ruleset gains §3's line) and §8, the *Backup* and *Secrets* rows, §2, §8 and §9
in [`build-gjallarhorn.md`](build-gjallarhorn.md), the `gjallarhorn` bullet
under the lab's own keys in `docs/security.md`, the *NOTHING HERE IS BACKED UP*
comment in `secrets/gjallarhorn.example.yaml`, the *Secrets* row in
[`build-fimbulwinter.md`](build-fimbulwinter.md), and the `gandalf-backup-key`
comment in `controls/credentials.yaml`.

Last, let the estate watch the job. In the same pull request, add the tag
`backup` to `ragnarok`'s and `gjallarhorn`'s `tags` in `tofu/guests.tf`, and
apply it from `phoenix` once it merges. The `GuestNotInBackupJob` alert then
fires if either guest drops out of the job. Its advice names `golem-nightly`,
which is `Saruman`'s job; on `gandalf` the job is `range-nightly`. Not before §5:
with the tag and no job, the alert fires at once.

[#2369](https://github.com/Gerrrt/HomeLab/issues/2369) is done when §6 has
passed for `gjallarhorn`.
