# Runbook: Back up `ragnarok`, the attack VM, to `golem`

**Target:** a nightly, encrypted backup of `ragnarok` (VMID 130 on `gandalf`)
into the `range` namespace of `golem`'s `erebor` datastore, as
[ADR-0211](../adr/0211-back-up-ragnarok-for-the-work-in-its-home-directory.md)
decided. Also BloodHound CE on `ragnarok` itself, for HackTheBox.

**Time:** about an hour, most of it waiting for the first backup.

**You will need:** root on `golem` (SSH from the Mac, with its TOTP for the
web UI) and on `gandalf`, `golem`'s web UI from Hicks, `alexander` for the
SOPS step, and a printer for the paper key.

**What does not change:** `ragnarok` itself, and `dotfiles-Offense`.
`mklab` still writes `~/labs/<box>`, `mkengagement` still writes
`~/engagements/<name>`, and `bhce` still writes its zips into the active
one's `loot/bloodhound/`. The backup reads the VM's disk from `gandalf`, so
the VM gets no key, token or mount.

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

Commit the re-encrypted file. Then, on `gandalf`, the paper copy. Print it and
keep it beside the age key's backup ([`back-up-the-age-key.md`](back-up-the-age-key.md)):

```bash
proxmox-backup-client key paperkey /etc/pve/priv/storage/golem.enc --output-format text
```

## 5. The job, and the first backup

On `gandalf`. The job runs at `22:00`, after `Saruman`'s at `21:00`, and keeps
everything on the PVE side, because §1's prune job decides:

```bash
pvesh create /cluster/backup --id ragnarok-nightly --schedule '22:00' --storage golem --vmid 130 --mode snapshot --prune-backups keep-all=1 --enabled 1
```

```bash
pvesh get /cluster/backup --output-format json-pretty | grep -E '"(id|schedule|storage|vmid)"'
```

Then the first one, now. It copies the VM's used space, about 40 GB, so it
takes a while over the 1 Gb link:

```bash
vzdump 130 --storage golem --mode snapshot
```

It must end with `INFO: Finished Backup of VM 130` and no `ERROR` line. If it
warns that the guest agent's freeze failed, the backup is crash-consistent
rather than frozen. That is still usable, but check that `qemu-guest-agent` is
running on `ragnarok`.

## 6. Prove a file comes back

On `golem`'s web UI: *Datastore → erebor*, choose the `range` namespace, and
check the new `vm/130` snapshot is marked **encrypted**. Run *Verify* on it.
It must pass.

On `gandalf`'s web UI: *VM 130 → Backup*, select the backup, then *File
Restore*. Open the disk, then `home/kali/labs`. Your boxes must be listed.
Download one box's directory as a zip and open it on the Mac. That proves the
key works, not just that the backup exists.

## 7. Clearing space on `ragnarok`, once a box is retired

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

## 8. BloodHound CE on `ragnarok`, for HackTheBox

`eden`'s BloodHound belongs to the lab domain. Its graph is the baseline that
ADR-0191 diffs against, so HackTheBox data stays out of it. On `ragnarok`, as
`kali`, Kali's own package is BloodHound CE. It comes over the `443` that
ADR-0209 opens:

```zsh
sudo apt update && sudo apt install -y bloodhound
```

The first run sets up Neo4j and PostgreSQL. Follow what it prints for the first
login, and change the admin password when the UI asks:

```zsh
sudo bloodhound-setup
```

After that, start it for a box and stop it after:

```zsh
sudo bloodhound-start
```

```zsh
sudo bloodhound-stop
```

The UI is `http://127.0.0.1:8080` in `ragnarok`'s browser. It listens on
loopback, so nothing on the VPN reaches it. To check that, `ss -ltnp | grep 8080`
must show `127.0.0.1:8080` and no `0.0.0.0` or `*`.

`bhce` collects a box's domain into `~/labs/<box>/loot/bloodhound/`. Upload
that zip in the UI. Between boxes, clear the graph with *Administration →
Database Management*, ticking everything, so one box's objects never mix with
the next one's. The zips are what you keep, and §5's backup keeps them.
To look at an old box again, clear the graph and upload its zip.

If the admin password is lost:

```zsh
sudo env bhe_recreate_default_admin=true bloodhound-start
```

## 9. Write it down

Add a changelog entry under `docs/changelog.d/`, dated the day this was built,
naming the first backup's size and that §6's restore worked. Update
`docs/security.md`'s `golem` row with the date `gandalf` was admitted to
`8007`.
