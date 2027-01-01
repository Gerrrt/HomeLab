# Runbook: Build `fimbulwinter`, the range's BloodHound CE

**Target:** `fimbulwinter`, VMID 131 on `gandalf`, `10.0.30.31`, the BloodHound
CE that `ragnarok`'s `bh-autoingest` uploads every collector zip to
([ADR-0213](../adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)).
It is `eden`'s stack on the range host, with secrets of its own.

> **Built 2026-12-15.** Template 901 was built on `gandalf` on 2026-12-14
> (the packer run ended with the expected `403` while deleting its `cidata`
> seed, which was then removed by hand — §1), and the guest applied the same
> day. The data disk, Docker and the installs went in through
> [`scripts/prepare-bloodhound-guest.sh`](../../scripts/prepare-bloodhound-guest.sh),
> and the secrets, certificate, stack, watcher and verification were done on
> 2026-12-15. Two things differed from what was written: `ragnarok` had
> `Docker` installed, which `finish-attack-vm.sh` correctly refused as a
> `NAT`/forwarding breach until it was removed (§7), and §8's filter check
> returns `301` from an admitted host, not `200` (BloodHound redirects `/`).

Most of the build is [`build-the-bloodhound-guest.md`](build-the-bloodhound-guest.md)'s,
with other names. This runbook gives every command that differs. Where a
step is the same, it names the section in that runbook. Commands are single
lines, written for zsh. Run each where its heading says.

## 0. What is decided, and why

| What | Value | Why |
| --- | --- | --- |
| Guest | VMID 131 on `gandalf`, from 901 built on `gandalf` | ADR-0213. A template belongs to one node |
| Size | 4 cores, 8 GiB, a 32 GiB OS disk and a 32 GiB data disk, both on `range` | `eden`'s shape, on the range's pool |
| Address | `10.0.30.31`, static, gateway `10.0.30.1` | The certificate and the browser name it |
| Power | Always on, tagged `bloodhound` and `range` | Uploads come whenever a box is worked |
| UI | `8443` through Caddy, from Hicks and from `ragnarok` at `10.0.30.32` | ADR-0213. The filter is the only fence inside VLAN 30 |
| Secrets | `secrets/fimbulwinter.sops.yaml`, its own key, one recipient, no backup | The graph is reloaded from the zips on `ragnarok`. ADR-0211 decided a backup of them, not built as of 2026-12-29 |
| Login user | `garnet`, with `phoenix`'s key and the operator's | As on `eden` |

The stack runs as an **instance** of `stacks/bloodhound`:
`make up STACK=bloodhound INSTANCE=fimbulwinter`. `INSTANCE` names the secrets
file and adds [`stacks/bloodhound/instances/fimbulwinter.env`](../../stacks/bloodhound/instances/fimbulwinter.env),
whose values override the stack's `.env.example`: the URL BloodHound puts in
its links, the Caddy allow-list, and Alloy's host name. **Forget `INSTANCE`
on this host and `make up` reaches for `eden`'s secrets, which this host's key
cannot open.** It stops at the decrypt and changes nothing.

## 1. Template 901 on `gandalf`, from `phoenix`

`gandalf` has had its own 901 since 2026-12-14, so this section is for a
rebuild. `Saruman`'s 901 cannot be cloned here: a template belongs to one node.
Build it on `gandalf` the way 902 was built
([`build-the-lab-templates.md`](build-the-lab-templates.md) §5): steps 1 and
2 there are already done for 902 (the user on `gandalf`, its CA trusted on
`phoenix`, `gandalf.env`).

1. Put the Ubuntu ISO on `gandalf`'s `local`. `gandalf` cannot mount
   `smaug-iso`. In `gandalf`'s web UI **Shell**, as root:

   ```zsh
   wget -q -P /var/lib/vz/template/iso https://releases.ubuntu.com/26.04.1/ubuntu-26.04.1-live-server-amd64.iso
   ```

   ```zsh
   sha256sum /var/lib/vz/template/iso/ubuntu-26.04.1-live-server-amd64.iso
   ```

   It must print the hash `scripts/collect-iso-store-state.sh` holds for
   that file: `cc8a95cd…a117f1d927`. Delete the file if it does not.
2. On `phoenix`, load both env files, `phoenix.env` first:

   ```zsh
   set -a; . ~/.config/proxmox/phoenix.env; . ~/.config/proxmox/gandalf.env; set +a
   ```

3. Build, naming `gandalf`, its pool and its copy of the ISO:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && packer build -only='ubuntu.*' -var node=gandalf -var disk_storage=range -var ubuntu_iso_file=local:iso/ubuntu-26.04.1-live-server-amd64.iso packer/
   ```

   It ends red, and that is expected: after *Converting VM to template* and
   *Adding a cloud-init cdrom*, Packer tries to delete the `cidata` seed it
   uploaded to `local` and stops on `403 Permission check failed
   (/storage/local, Datastore.Allocate)` (first build, 2026-12-14). The
   template is already made. `gandalf`'s token holds no `Datastore.Allocate`
   on `local` by decision ([`build-the-lab-templates.md`](build-the-lab-templates.md)
   revoked `PhoenixIsoCleanup` there twice), and the Ubuntu seed carries only
   `phoenix`'s public key, so the seed is removed by hand instead of granting
   it. As root on `gandalf`, in the web UI **Shell**, confirm the template
   and its cloud-init drive:

   ```zsh
   qm config 901 | grep -E '^(template|ide[0-9])'
   ```

   It should print `template: 1` and an `ide` line ending `cloudinit`. If
   there is no `template: 1`, run `qm destroy 901` and build again. Then
   delete the seed, using the `packer<digits>.iso` name the build printed in
   *Uploaded ISO to local:iso/…*:

   ```zsh
   pvesm list local --content iso | grep packer
   pvesm free local:iso/packerNNNNNNNNNN.iso
   ```

   The `userdel: user packer is currently used by process …` line near the
   end is harmless: the build's last provisioner runs `userdel -f`, which
   removes the user anyway.
4. Prove it:

   ```zsh
   PROXMOX_NODE=gandalf scripts/packer-smoke.sh 901
   ```

## 2. `ragnarok`'s reservation, on `morpheus`

The Caddy filter names `ragnarok` by address, so its lease becomes a
reservation at `10.0.30.32`. Read its MAC on `gandalf`, as root in the
web UI **Shell**:

```zsh
qm config 130 | grep '^net0'
```

In `morpheus`'s web UI, **Services → DHCP Server → ImaginationLAN**, add a
static mapping: that MAC, `10.0.30.32`, hostname `ragnarok`, description
`ADR-0213`. Save, then apply. `.32` is below the pool, as every reservation
on this segment is ([`docs/network.md`](../network.md)).

On `ragnarok`, take the new address by rebooting it. Releasing the lease
in place would drop the SSH or RDP session you are typing in halfway
through:

```zsh
sudo reboot
```

Then, on `gandalf`:

```zsh
qm guest cmd 130 network-get-interfaces | grep -o '"10\.0\.30\.[0-9]*"'
```

It must print `"10.0.30.32"`.

## 3. The guest, from `phoenix`

1. Add its line to `tofu/identities.auto.tfvars`, beside `ragnarok`'s, with
   the MAC the example gives it (`BC:24:11:00:00:83`, the VMID in hex). Then
   escrow the file again into `TOFU_GUEST_IDENTITIES`
   ([`provision-lab-guests.md`](provision-lab-guests.md)).
2. Grant the token on `gandalf` the host-key read on the new VMID, as
   `ragnarok`'s was. In `gandalf`'s **Shell**, after the apply in step 3:

   ```zsh
   pveum acl modify /vms/131 --users phoenix@pve --roles PhoenixBuilder,PhoenixHostKeys
   ```

3. Plan and apply only this guest:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && umask 077 && set -a && . ~/.config/proxmox/phoenix.env && . ~/.config/proxmox/gandalf.env && set +a
   ```

   ```zsh
   tofu -chdir=tofu plan -target='module.range_guest["fimbulwinter"]' -out=fimbulwinter.tfplan
   ```

   The plan must **create** one VM and touch nothing else.
   `module.range_guest["ragnarok"]` must not appear in it: this pull request
   reshaped the local that both guests come from, and it is meant to read
   the same for `ragnarok`. If the plan would replace 130, stop
   ([ADR-0212](../adr/0212-repair-ragnarok-in-place-and-rebuild-it-only-when-wrecked.md)).

   ```zsh
   tofu -chdir=tofu apply fimbulwinter.tfplan && rm tofu/fimbulwinter.tfplan
   ```

## 4. First boot, the data disk, Docker and the checkout, on `fimbulwinter`

**Cloud-init's first boot leaves the guest on DHCP. Reboot it once.** Its
netplan renames the NIC to `eth0` by MAC, and on the first boot the rename
fails with `[busy]` because the interface is already up, so the static
`10.0.30.31` is written but not applied (`eden` §2 found this). On `gandalf`,
as root in the **Shell**, wait for cloud-init, reboot, and check the address:

```zsh
qm guest exec 131 --timeout 600 -- cloud-init status --wait
```

```zsh
qm reboot 131
```

```zsh
qm guest exec 131 -- ip -br addr show eth0
```

The last must show `10.0.30.31/24`. Then, from `phoenix`:

```zsh
ssh garnet@10.0.30.31 hostname
```

It must print `fimbulwinter`. Answer `yes` to the host key, which is new.

The rest of `eden`'s §2 and §3 is one script,
[`scripts/prepare-bloodhound-guest.sh`](../../scripts/prepare-bloodhound-guest.sh):
the data disk at `/srv/bloodhound-data` with its `chattr +i` guard and its two
directories, Docker on `overlay2`, `age`, `git`, `make`, `sops` checked
against its release's checksums, and the checkout as `garnet`. Copy it from
`phoenix`'s checkout and run it there. It is safe to run again:

```zsh
cd ~/code/Gerrrt/HomeLab && git pull && scp scripts/prepare-bloodhound-guest.sh garnet@10.0.30.31:
```

```zsh
ssh -t garnet@10.0.30.31 'sudo bash prepare-bloodhound-guest.sh && rm prepare-bloodhound-guest.sh'
```

It ends `prepare-bloodhound-guest: done.` Log out and back in so `garnet` is
in the `docker` group, and check the disk survives a reboot before any data
depends on it:

```zsh
ssh garnet@10.0.30.31 'sudo reboot'
```

```zsh
ssh garnet@10.0.30.31 'df -h /srv/bloodhound-data && docker info --format "{{.Driver}}"'
```

About 31G on `/srv/bloodhound-data`, and `overlay2`. **Do not run `make
validate` here** (`eden` §3 says why).

## 5. Its key and its secrets, on `fimbulwinter`

```zsh
cd ~/code/Gerrrt/HomeLab && make secrets-init STACK=bloodhound INSTANCE=fimbulwinter
```

That writes this host's public key over
`REPLACE_WITH_FIMBULWINTER_AGE_PUBLIC_KEY` in `.sops.yaml` and creates
`secrets/fimbulwinter.sops.yaml` from
[`secrets/fimbulwinter.example.yaml`](../../secrets/fimbulwinter.example.yaml).
Check that the file resolves to its own rule:

```zsh
scripts/check_sops_rules.py | grep fimbulwinter
```

As on `eden`, **do not back the key up**. Fill the three values made here
(the fourth, `INGEST_TOKEN`, is §6's):

```zsh
make gen-secret ARGS='--count 2'
```

```zsh
openssl rand -base64 32
```

```zsh
make secrets-edit STACK=bloodhound INSTANCE=fimbulwinter
```

The admin password takes a `!` on the end, as the example file says.

## 6. The certificate, and its token at the lab's ingest proxy

**The certificate.** On `prometheus`, where the CA lives:

```zsh
make certs ARGS="--host fimbulwinter.matrix.elysium --ip 10.0.30.31 --dns bloodhound"
```

The stack mounts its leaf under `eden`'s file names
(`stacks/bloodhound/compose.yaml`), so on `fimbulwinter` the files take
those names. From the Mac, first the directory:

```zsh
ssh garnet@10.0.30.31 'mkdir -p code/Gerrrt/HomeLab/certificates && chmod 700 code/Gerrrt/HomeLab/certificates'
```

Then the three files, one command each:

```zsh
scp -3 -p robo@10.0.99.20:/home/robo/code/Gerrrt/HomeLab/certificates/ca.pem garnet@10.0.30.31:code/Gerrrt/HomeLab/certificates/ca.pem
```

```zsh
scp -3 -p robo@10.0.99.20:/home/robo/code/Gerrrt/HomeLab/certificates/fimbulwinter.matrix.elysium.pem garnet@10.0.30.31:code/Gerrrt/HomeLab/certificates/bloodhound.matrix.elysium.pem
```

```zsh
scp -3 -p robo@10.0.99.20:/home/robo/code/Gerrrt/HomeLab/certificates/fimbulwinter.matrix.elysium-key.pem garnet@10.0.30.31:code/Gerrrt/HomeLab/certificates/bloodhound.matrix.elysium-key.pem
```

On `fimbulwinter`:

```zsh
chmod 640 ~/code/Gerrrt/HomeLab/certificates/bloodhound.matrix.elysium-key.pem
```

**Never `make certs ARGS=--ca` on `fimbulwinter`.**

**The ingest token.** [`build-the-bloodhound-guest.md`](build-the-bloodhound-guest.md)
§5, with `INGEST_TOKEN_FIMBULWINTER` and `fimbulwinter agent` for `eden`'s,
in the five places it lists. That lab-side change goes in **one pull
request** with the `.sops.yaml` key §5 wrote and the new
`secrets/fimbulwinter.sops.yaml`, after `INGEST_TOKEN_FIMBULWINTER` is in
`secrets/lab.sops.yaml` on `alexander`. Merging the name first would fail
`alexander`'s next render. `fimbulwinter`'s clone cannot push, so both
ciphertexts reach that branch from `alexander`'s checkout, which can. On
`alexander`, check the branch out and add the value:

```zsh
cd ~/code/Gerrrt/HomeLab && git fetch origin && git switch claude/fimbulwinter-ingest-token
```

```zsh
openssl rand -hex 32
```

```zsh
make secrets-edit STACK=lab
```

From the Mac, bring `fimbulwinter`'s encrypted file across, ciphertext only:

```zsh
scp -3 -p garnet@10.0.30.31:code/Gerrrt/HomeLab/secrets/fimbulwinter.sops.yaml garnet@10.0.30.40:code/Gerrrt/HomeLab/secrets/fimbulwinter.sops.yaml
```

On `alexander`, commit the two and go back to `main`:

```zsh
git add secrets/lab.sops.yaml secrets/fimbulwinter.sops.yaml && git commit -m "chore(secrets): add fimbulwinter's ingest token and secrets" && git push && git switch main
```

Then set `INGEST_TOKEN` here to the same value:

```zsh
make secrets-edit STACK=bloodhound INSTANCE=fimbulwinter
```

## 7. Bring it up, and connect `ragnarok`

On `fimbulwinter`:

```zsh
make up STACK=bloodhound INSTANCE=fimbulwinter
```

```zsh
grep -E '^(BLOODHOUND_HOSTNAME|BLOODHOUND_ALLOWED_SOURCES|ALLOY_HOSTNAME)=' stacks/bloodhound/.env
```

`BLOODHOUND_HOSTNAME` and `BLOODHOUND_ALLOWED_SOURCES` print twice —
`eden`'s values from `.env.example`, then this instance's — and `ALLOY_HOSTNAME`
three times, because `render-config.sh` also writes it from `$(hostname)` last
of all. Compose takes the last of each, so the instance file's `ALLOY_HOSTNAME`
is the effective one only when the guest is itself named `fimbulwinter`. Then
[`build-the-bloodhound-guest.md`](build-the-bloodhound-guest.md) §6's three
checks, and its patch-state collector with `AGENT=garnet@10.0.30.31`.

**Join its patch ring.** `scripts/configure-patching.sh` puts `fimbulwinter` on
ring 1, and a rebuilt guest has none of it until the script installs it again, as
[`patch-the-hosts.md`](patch-the-hosts.md) describes (`--install`, then
`--check`).

**Prune old images.** Each image bump leaves the old image behind, and nothing
removes it until this weekly timer is installed. From the same checkout on
Hicks; it asks for the guest's sudo password, and runs the prune once at once:

```zsh
make install-agent-collectors AGENT=garnet@10.0.30.31 ARGS='--only prune-images'
```

**The first login.** From a Hicks browser, `https://10.0.30.31:8443/`, as
`admin` with the bootstrap password from §5. Change it when asked, and keep
the new one in the password manager.

**The watcher's user.** In the UI, **Administration → Manage Users → Create
User**: name `autoingest`, role **Administrator** (clearing the graph needs
it, ADR-0213), a password from `make gen-secret` with `!` appended. Log in as
it once in a private window and set its password when asked: until then
the API answers `auth_expired`, and the watcher says so. Keep that password
in the password manager.

**`ragnarok`'s side.** `finish-attack-vm.sh` installs `bh-autoingest`, but
only since 2026-12-14. A `ragnarok` last finished before then has no
`~/.config/bh-autoingest`, and the copy below fails with *No such file or
directory*. Rerun the script first, from `phoenix`; it is safe on a guest in
use (ADR-0212):

```zsh
cd ~/code/Gerrrt/HomeLab && git pull && ( umask 077; set -a; . ~/.config/proxmox/phoenix.env; . ~/.config/proxmox/gandalf.env; set +a; scripts/finish-attack-vm.sh )
```

It must say `bh-autoingest is installed and waits for
~kali/.config/bh-autoingest/config`. The watcher verifies `fimbulwinter` against the estate CA, so
copy the CA's public half from `fimbulwinter` to `ragnarok`. From `phoenix`,
whose key both accept:

```zsh
scp -3 -p garnet@10.0.30.31:code/Gerrrt/HomeLab/certificates/ca.pem kali@10.0.30.32:.config/bh-autoingest/ca.pem
```

Then on `ragnarok` (`ssh kali@10.0.30.32` from `phoenix`, or a terminal in
its desktop), write the config one line at a time. Each `printf` adds
a line, and the first creates the file `0600`:

```zsh
umask 077 && printf 'BH_URL=https://10.0.30.31:8443\n' > ~/.config/bh-autoingest/config
```

```zsh
printf 'BH_USER=autoingest\nBH_CA=%s/.config/bh-autoingest/ca.pem\n' "$HOME" >> ~/.config/bh-autoingest/config
```

```zsh
read -rs 'p?autoingest password: ' && printf 'BH_PASSWORD=%s\n' "$p" >> ~/.config/bh-autoingest/config && unset p
```

```zsh
systemctl --user restart bh-autoingest && journalctl --user -u bh-autoingest -n 5 --no-pager
```

The journal must say `watching /home/kali/labs, /home/kali/engagements`.

## 8. Verify

1. **The filter.** From `phoenix`, which is on VLAN 30 but neither Hicks nor
   `ragnarok`:

   ```zsh
   curl -sk -o /dev/null -w '%{http_code}\n' https://10.0.30.31:8443/
   ```

   It must print `403`. From `ragnarok` and from Hicks, the same command
   prints `301`, BloodHound's redirect from `/` to its UI: anything but `403`
   means the filter let it through (measured from `ragnarok` on 2026-12-15).
2. **An upload.** On `ragnarok`, in any box made with `mklab`, run `bhce`
   as usual. Within a minute of the zip being written, the journal shows
   `uploaded …`, then `ingested and analysed`, and the desktop shows *the
   graph is ready*. The box's users appear in the UI.
3. **A box change.** Run `bhce` in a second box. The journal shows
   `new box …: clearing the graph` before the upload, and the first box's
   objects are gone from the UI.
4. **`HypervisorGuestStopped` and the patch state** name `fimbulwinter` once its Alloy has
   pushed for a few minutes:
   `up{host="fimbulwinter"}` in the lab's Prometheus.

## 9. Write it down

- In this runbook, replace the banner at the top with what happened:
  the dates, the template build's time, anything that differed.
- `docs/network.md`: the rows for `fimbulwinter` and `ragnarok`'s
  reservation lose their *planned* notes.
- A changelog entry in `docs/changelog.d/`.

## 10. Take it out

`tofu destroy -target='module.range_guest["fimbulwinter"]'` from `phoenix`,
then remove its entry from `tofu/guests.tf` in the same pull request as its
`.sops.yaml` rule, `secrets/fimbulwinter.sops.yaml`,
`stacks/bloodhound/instances/fimbulwinter.env` and its ingest token in the
lab stack. On `ragnarok`, `systemctl --user disable --now bh-autoingest`.
Nothing is lost that the zips under `~/labs` and `~/engagements` cannot
rebuild.
