# Runbook: Build `alexander`, the guest that runs `stacks/lab`

**Target:** `alexander` — a guest on `Saruman`, ImaginationLAN (VLAN 30)
**Time:** about an hour, most of it the OS installer
**You will need:** the Proxmox web UI on `Saruman` (or a shell on it through the
KVM or `shiva`), an Ubuntu Server ISO, and a shell on the monitoring host for
the certificate in §5

> **Status — 2026-09-05: `alexander` is built and `stacks/lab` is running.**
>
> Ubuntu 26.04 LTS, `10.0.30.40`, `bc:24:11` OUI. §7 passed with all three Loki
> jobs — `/var/log/auth.log`, `/var/log/syslog` and `/var/log/journal` — so the
> file sources are collecting and not merely configured.
>
> **26.04 ships rsyslog**, which §0 could not assume: both files are present and
> `syslog:adm 0640`, the ownership `LOG_READ_GID` is derived from. That is one
> LTS confirmed, not a guarantee about the next one — §7 stays the check.
>
> Two things bit on the way through and are fixed rather than described: the
> lab's `.sops.yaml` rule matched nothing, so §4 encrypted to the estate's key
> (#321), and `make validate` told the guest to install the estate's timers
> (#323). Both are in the repository's history if the symptoms recur.

This builds the host [ADR-0020](../adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md)
called for: a guest, **not** the hypervisor, because a compose stack is Docker
and Docker would rewrite the iptables of the box whose own firewall ADR-0014
relies on. That is the same fact that put the native `.deb` agent on `Saruman`
rather than a container ([#88](https://github.com/Gerrrt/HomeLab/issues/88)).

Closes [#262](https://github.com/Gerrrt/HomeLab/issues/262). The stack it runs
is already built and validated; what is missing is somewhere to run it.

---

## 0. What is decided, and why

| | Decision | Why this and not the obvious alternative |
| --- | --- | --- |
| Name | `alexander` | A Final Fantasy summon, like `shiva` already on this segment. A fortress, which is what the defended estate's own observer is |
| Address | `10.0.30.40/24` | Statics on this segment live **below `.100`**; the pool is `.100–.200`. Continues the decade spacing — `shiva` .10, `Saruman` .20 (after #421), `gandalf` .30 |
| Kind | **VM, not LXC** | `stacks/lab` uses `cgroup: host`, `cap_drop: [ALL]` and a Docker socket mount. Docker in an LXC needs nesting and keyctl workarounds, and those settings behave differently under one. A VM has no such asterisks |
| OS | **Ubuntu Server LTS** — `alexander` runs 26.04 | See below. This is the one that would have bitten quietly |
| Disk | 100 GiB, on `large_data` | Prometheus is capped at 4 GB and Loki keeps 15 days of a small estate, so this is room rather than need. It is the size the guest has actually had since it was built on 2026-09-04, now recorded rather than inherited ([#562](https://github.com/Gerrrt/HomeLab/issues/562)). The thin pool `large_data` is 876.21 GiB, 56.6% of its data and 2.0% of its metadata used, inside the volume group `large_data` of 894.22 GiB (`lvs` and `vgs` on `Saruman`, read 2026-12-22), and a thin disk costs only what is written |
| RAM | 8 GB | The estate's whole stack runs on a 2012 MacBook with 8 GB. This one is smaller and has headroom for the domain arriving |

> [!IMPORTANT]
> **Ubuntu, not Debian, and the reason is not taste.**
> `alloy/config.alloy` — which this stack mounts unchanged from
> `stacks/observability/alloy/` — tails `/var/log/auth.log` and
> `/var/log/syslog` as explicit file sources, alongside the journal. A default
> Debian 12/13 install ships **no rsyslog**: journald only, and neither file
> exists. Alloy would start cleanly, report healthy, and collect nothing from
> two of its four log sources.
>
> That is the exact failure this repository keeps paying for — #62 and #63 were
> both collectors that ran healthy and produced nothing. Ubuntu is what
> `prometheus` and `oracle` already run, so the agent behaves identically on
> every Linux host in the estate.
>
> **Verify it rather than trusting the distribution.** 24.04 ships rsyslog;
> Ubuntu has been steadily narrowing what it installs by default, and this
> runbook does not know what the LTS you are installing does. §7 is the check,
> and it is the reason §7 exists. If either file is missing — on Ubuntu or on
> Debian — `sudo apt-get install -y rsyslog` restores both, and §7 confirms it.

## 1. Create the VM

VMID `140`, so the last octet is legible from `qm list`. Storage is
`large_data`, the SSD pool (below) — check `pvesm status` if yours differs, and
the ISO name will be whatever you uploaded.

> **Since 2026-09-20 the built guest lives on `large_data`, not `local-lvm`.**
> The SSD pool exists since 2026-09-19
> ([`fit-the-saruman-ssds.md`](records/fit-the-saruman-ssds.md)); the disk was moved
> across online and the guest rebooted with `ssd=1`. The `--scsi0` line below
> is what a rebuild runs, not what the first build ran.
>
> **The disk was 100 GiB from the first build, not 64.** This page said
> `local-lvm:64` and #562 assumed someone had grown the disk by hand
> afterwards. The installer's own log says otherwise:
> `/var/log/installer/curtin-install.log` on `alexander`, from
> 2026-09-04, creates partition 3 at 105,223,553,024 bytes, which only fits a
> 100 GiB disk. So the VM was created at 100 and this line was never what
> ran. Nobody grew the disk; the page was wrong.

```bash
qm create 140 \
  --name alexander \
  --ostype l26 \
  --cpu host --cores 4 --sockets 1 \
  --memory 8192 --balloon 0 \
  --scsihw virtio-scsi-single \
  --scsi0 large_data:100,discard=on,iothread=1,ssd=1 \
  --net0 virtio,bridge=vmbr0 \
  --agent enabled=1 \
  --onboot 1 \
  --ide2 local:iso/ubuntu-26.04.1-live-server-amd64.iso,media=cdrom \
  --boot order='scsi0;ide2'
```

Four of those are worth knowing rather than copying:

- **`--net0 ... bridge=vmbr0`, and no VLAN tag.** `vmbr0` carries VLAN 30
  untagged, with no trunk and no VLAN-aware bridge (ADR-0007), so it *is*
  ImaginationLAN. `Saruman` is no longer single-homed: since 2026-12-18 a
  third bridge, `vmbr2` on `eno3`, carries Hicks (VLAN 50) untagged for the
  two dev VMs ([ADR-0216](../adr/0216-put-the-offensive-dev-vms-on-hicks-not-the-range.md),
  [`network.md`](../network.md)). This guest is not one of them. A `tag=` here would put the guest on a VLAN the
  switch port does not carry, and it would simply have no network.
- **`--balloon 0`.** Ballooning on a 256 GB host with an 8 GB guest buys
  nothing, and it makes the guest's own memory metrics — which this VM exists
  to collect — move for reasons that are not the workload.
- **`--onboot 1`.** Nothing converges this stack (`converge.sh` runs a bare
  `make up`, which is the estate's) and nothing outside the lab notices if it
  dies ([#257](https://github.com/Gerrrt/HomeLab/issues/257)). Coming back by
  itself after a `Saruman` reboot is the cheapest resilience available.
- **`iothread=1` with `virtio-scsi-single`.** They pair; `iothread` does
  nothing without the `-single` controller, and a disk that benefits from not
  serialising behind the emulator thread. It was written for the spinning
  RAID 1 pair the guest was built on; `large_data`, the SSD pool, is no
  different in that.

**`--agent enabled=1` tells QEMU to expect a guest agent; it installs
nothing.** This page never installed one either, which was found on
2026-09-20 when `qm guest exec` and `qm reboot` both answered *"QEMU guest
agent is not running"*. Inside the guest, once it has a network:

```bash
sudo apt-get install -y qemu-guest-agent && sudo systemctl start qemu-guest-agent
```

The unit is static on Ubuntu and starts itself on the next boot; `qm guest
exec 140 -- uptime` from `Saruman` is the check. Without it `qm shutdown` and
`qm reboot` fail, and `vzdump` cannot quiesce the filesystem.

Leave the disk cache at the Proxmox default. ~~The DL360's Smart Array cache is
enabled and battery-backed again since the pack was fitted on 2026-09-02
([#76](https://github.com/Gerrrt/HomeLab/issues/76)) — but that runbook records
`cpqDaAccelWriteCachePercent` still reading `0`, unexplained. Until that is
understood, `writeback` here would be leaning on a cache nobody has confirmed
is absorbing writes.~~ The reason changed on 2026-09-19 and the setting did
not: `ssacli` reads the controller's cache at `10% Read / 90% Write`,
battery-backed and enabled on the HDD logical drive — the iLO's `0` was the
iLO's blind spot ([#76](https://github.com/Gerrrt/HomeLab/issues/76), settled
by [#527](https://github.com/Gerrrt/HomeLab/issues/527)) — so on `local-lvm`
the writes are absorbed below the hypervisor, and `writeback` would add a
layer of host RAM that nothing backs. On `large_data` the SSD array runs
Smart Path with no controller cache at all, and the SM863a's own buffer is
capacitor-backed; the default is right there for the same reason.

## 2. Install Ubuntu Server

Nothing unusual. During the installer:

- **Hostname `alexander`.** `scripts/render-config.sh` writes `ALLOY_HOSTNAME`
  from `hostname` at render time, and every metric and log line this host
  produces is labelled with it. Getting it wrong here means relabelling a
  Loki stream later.
- **Static addressing**, not DHCP — `.40` is outside the pool and belongs to
  this host:

  | | |
  | --- | --- |
  | Address | `10.0.30.40/24` |
  | Gateway | `10.0.30.1` |
  | DNS | `10.0.30.1` — Unbound on the gateway, per [ADR-0010](../adr/0010-keep-the-resolver-on-the-gateway.md) |

- **Install OpenSSH.** Skip the snap Docker the installer offers; §3 uses the
  official repository so the version is one apt manages.
- **Give `ubuntu-lv` the whole volume group.** The guided *LVM* layout
  sizes the root volume at half the space and leaves the rest of
  `ubuntu-vg` unallocated. On this guest that meant a 48 GB `/` on a 100 GiB
  disk for sixteen days, while Loki's retention was sized against the disk
  ([#562](https://github.com/Gerrrt/HomeLab/issues/562)). On the storage
  summary screen, edit `ubuntu-lv` and set its size to the maximum shown.
  If the install is already done, it can be fixed online, with no reboot:

  ```bash
  sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
  ```

  `-r` grows the ext4 filesystem in the same step. `df -h /` should then
  read about 97G. Done on `alexander` on 2026-09-23.

### SSH: keys only

The installer's OpenSSH ships `PasswordAuthentication yes` and
`X11Forwarding yes` in `/etc/ssh/sshd_config`. Guests cloned from the Packer
template refuse passwords, because `packer/ubuntu/user-data.pkrtpl` sets
`allow-pw: false`, but this guest is installed by hand from the ISO and
accepts them. X11 forwarding is a separate setting that the template does not
change either way, so this step turns it off here too. That matters more here
than on most hosts. `sshd` answers on all of VLAN 30,
which holds the deliberately weak domain and expects ARP spoofing, and this
guest holds the lab's age key (§4).

First put the keys of the machines that administer `alexander` in
`garnet`'s `~/.ssh/authorized_keys`, one line each: Hicks's, `phoenix`'s
(`~/.ssh/id_ed25519.pub` there, made by
[`build-the-jumpbox.md`](build-the-jumpbox.md)), `desktop-02`'s and
`laptop-02`'s, and `root@Saruman`'s, which deploys and checks from the
hypervisor. That is wider than `garuda` and `eden`, which take Hicks's and
`phoenix`'s only: the lab is worked on from here, and the operator's own
machines log in directly. A key may be carried by more than one of these
machines, so the file can hold fewer lines than there are machines. No key
from any other machine belongs in it. Every line must be one you can name:

```bash
ssh-keygen -lf ~/.ssh/authorized_keys
```

lists them with their comments, and a key you cannot tie to a machine on this
list comes out. From Hicks, which can still use a password at this point:

```bash
ssh-copy-id garnet@10.0.30.40
```

Then append each other machine's line on `alexander`, pasting it from `cat
~/.ssh/id_ed25519.pub` on that machine. `phoenix`'s, for example:

```bash
echo '<phoenix line>' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
```

Log in with the key from Hicks and keep that session open while you do the
rest, so a mistake cannot lock you out:

```bash
sudo tee /etc/ssh/sshd_config.d/10-homelab.conf > /dev/null <<'EOF'
# Keys only (build-the-lab-guest.md §2). Read before sshd_config's own lines,
# and sshd keeps the first value it reads, so these win.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
X11Forwarding no
EOF
sudo sshd -t && sudo systemctl reload ssh
```

Then, from Hicks, in a new terminal, prove both halves. `ControlPath=none`
makes each probe open a fresh connection instead of riding on the session you
kept open:

```bash
ssh -o ControlPath=none -o PubkeyAuthentication=no -o PreferredAuthentications=password garnet@10.0.30.40 true
```

```bash
ssh -o ControlPath=none -o PreferredAuthentications=publickey -o PasswordAuthentication=no garnet@10.0.30.40 true
```

The first must fail with `Permission denied (publickey)`, and the second must
succeed. Run the second from `phoenix` too: it must succeed there without a
password prompt.

### No network in the initramfs

Ubuntu 26.04's initramfs is dracut's. It carries systemd-networkd and a
catch-all, `zzzz-dracut-default.network`, that runs DHCP on every interface,
so `ens18` asks the lab's DHCP server for an address before netplan's static
`10.0.30.40` applies. On `alexander`'s four boots before 2026-11-18 that was a lease from the pool, `.100` three times and then `.101`, read from its own journal. The address is dropped at switch-root,
seconds later, but the request has crossed the segment with the guest's MAC
and, as `fenrir`'s capture showed for its own, its hostname. The root disk is
local, so the initramfs needs no network at all. Leave it out, as `fenrir`
does ([`build-the-sensor-guest.md`](build-the-sensor-guest.md) §3) and as
dracut's own `no-network` profile does:

```bash
sudo tee /etc/dracut.conf.d/10-homelab-no-network.conf >/dev/null <<'CONF'
# alexander: no networking in the initramfs (build-the-lab-guest.md §2).
# The root disk is local. With systemd-networkd in the image, its catch-all
# DHCPs ens18 before netplan's static address applies.
# Same line as dracut's own dracut.conf.d/no-network profile.
omit_dracutmodules+=" net-lib systemd-networkd "
CONF
ls /var/run/reboot-required 2>/dev/null && echo 'reboot first'
k="$(uname -r)"
sudo cp -p "/boot/initrd.img-$k" "/boot/initrd.img-$k.pre-no-network"
sudo update-initramfs -u -k "$k"
sudo lsinitrd -m "/boot/initrd.img-$k" | grep -E 'net-lib|systemd-networkd'   # nothing
```

If `reboot first` prints, the running kernel may not be the one the next boot
uses. Reboot, then run the last four lines, so that the image rebuilt and
checked is the one the next boot uses. On 26.04, `update-initramfs` is
dracut's wrapper, and every later kernel is built with the file in place.

`update-initramfs` prints `dracut[E]: Module 'dyn-netconf' depends on module
'systemd-networkd', which can't be installed`, here and at every later
kernel. That is the omit working, not a failure. `dyn-netconf` comes with
`cloud-initramfs-dyn-netconf`, which the ISO installs, and all it does is
configure the network in the initramfs. The `lsinitrd` line is the check.

The copy is the way back. If the new image does not boot, open VM 140's
console in the Proxmox web UI (*Saruman → 140 → Console*). Reset the VM and
hold Esc to show GRUB's menu, which Ubuntu hides by default. Press `e` on the
first entry, add `.pre-no-network` to the end of the file name on the `initrd`
line, and boot with Ctrl-X. Then remove the dracut file and run
`sudo update-initramfs -u -k "$(uname -r)"` again.

Reboot, and check that nothing before switch-root asked for an address:

```bash
sudo journalctl -b -o short-iso | awk '/Switching root/{exit} {print}' | grep -cE 'DHCPv4|zzzz-dracut-default'   # 0
ip -4 -o addr show ens18 | awk '{print $4}'   # 10.0.30.40/24
```

Then delete the copy.

## 3. Docker, the agent, and the repository

```bash
sudo apt-get update && sudo apt-get install -y ca-certificates curl git make
sudo install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  | sudo tee /etc/apt/keyrings/docker.asc > /dev/null
sudo chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo install -d -m 0755 /etc/docker
echo '{ "features": { "containerd-snapshotter": false } }' | sudo tee /etc/docker/daemon.json
sudo apt-get update
sudo apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
sudo usermod -aG docker "$USER"
docker info --format '{{.Driver}}'   # overlay2
```

**`daemon.json` comes before Docker, on purpose**, for the reason
[`build-the-sensitive-tier-host.md`](build-the-sensitive-tier-host.md) §4
gives. A fresh Docker 29 stores images through containerd, and Alloy's
cAdvisor cannot read that store: it logs `unable to create containerd client`
and exports only the root cgroup, so there is no `container_memory_rss` or
any other per-container series for this host. `alexander` was built without
this step and has since been switched: `docker info` reports the driver
`overlay2`, and `/etc/docker/daemon.json` holds
`{ "features": { "containerd-snapshotter": false } }` (read 2026-12-22). No
record says when the switch was made. The memory limits in
`stacks/lab/compose.yaml` were sized from process RSS, read up to 2026-11-25,
while it was still on the containerd store, and have not been re-derived from
the per-container series since. `docker info --format '{{.Driver}}'` on
`alexander` says which store it is on now.

On a guest already running the containerd store, switching costs a
`make down`, a Docker restart and every image downloaded again. The named
volumes survive it:

```bash
cd ~/code/Gerrrt/HomeLab && make down STACK=lab
sudo install -d -m 0755 /etc/docker
echo '{ "features": { "containerd-snapshotter": false } }' | sudo tee /etc/docker/daemon.json
sudo systemctl restart docker
docker info --format '{{.Driver}}'   # overlay2
make up STACK=lab
```

Log out and back in so the group takes effect, then clone the repository. The
lab stack is deployed from a checkout **on this host** — `make render` writes
into the checkout it runs from, so rendering anywhere else produces a file no
container here mounts.

```bash
git clone https://github.com/Gerrrt/HomeLab.git ~/code/Gerrrt/HomeLab
```

You also need SOPS and age on this host for §4:

```bash
sudo apt-get install -y age
```

`sops` has no Ubuntu package. Take the **release binary, not the `.deb`**:
the release's `checksums.txt` covers the bare binaries and not the `.deb`, so
the binary is the one that can be verified. The version is `SOPS_VERSION` in
[`scripts/prepare-bloodhound-guest.sh`](../../scripts/prepare-bloodhound-guest.sh),
the one place it is kept:

```bash
V=<SOPS_VERSION, without a v>
curl -fsSLO https://github.com/getsops/sops/releases/download/v$V/sops-v$V.linux.amd64
curl -fsSL https://github.com/getsops/sops/releases/download/v$V/sops-v$V.checksums.txt \
  | grep " sops-v$V.linux.amd64$" | sha256sum -c -
sudo install -m 0755 sops-v$V.linux.amd64 /usr/local/bin/sops && rm sops-v$V.linux.amd64
```

## 4. Its own age key

**On `alexander`, never on the monitoring host.**

```bash
cd ~/code/Gerrrt/HomeLab
make secrets-init STACK=lab
make secrets-edit STACK=lab
```

`secrets-init` generates a keypair here and writes the public half into
`.sops.yaml`, into the rule that matches `secrets/lab.*` — which sits above the
catch-all precisely so this key cannot also decrypt the estate's SNMP
communities and Grafana admin password. Run on the monitoring host it would do
exactly that, so `bootstrap.sh` refuses when the key it would write is already a
recipient of another rule. If you see that refusal, you are on the wrong
machine.

`secrets/lab.example.yaml` is the authority for what `secrets-edit` wants;
its comments say where each value's other copy goes. On 2026-12-21 that is
`GRAFANA_ADMIN_PASSWORD`, the `INGEST_TOKEN_*` set (one per pushing host and
the reader, each at least 32 characters and no two equal, or
`render-config.sh` refuses them), and `PBS_ENCRYPTION_KEY`, which is set with
`sops set` and not in the editor
([`build-the-backup-guest.md`](build-the-backup-guest.md) §7). Generate the
password with `make gen-secret` and each token with `openssl rand -hex 32`.
**Not the estate's
password** — two Grafanas sharing one is one credential, and the whole reason
there are two is that the lab is the one assumed to be compromised.

Commit and push `.sops.yaml` and `secrets/lab.sops.yaml` from here; the
ciphertext belongs in the repository, the private key never does.

> [!WARNING]
> **If `secrets-edit` says `no identity matched any of the recipients`,** the
> file was encrypted to the estate's key rather than this host's. That was a
> real bug in the lab's `path_regex` — it matched nothing, so sops fell through
> to the catch-all — fixed on 2026-09-05, and
> `scripts/check_sops_rules.py` now fails CI on any rule that matches no file.
>
> Recover on this host. Nothing is lost: the file holds only the template's
> placeholder values, and it was never committed.
>
> ```bash
> cd ~/code/Gerrrt/HomeLab
> rm secrets/lab.sops.yaml
> git checkout .sops.yaml
> git pull
> make secrets-init STACK=lab
> make secrets-edit STACK=lab
> ```
>
> `git checkout .sops.yaml` discards the public key `secrets-init` wrote there
> so the pull applies cleanly; the re-run puts it back, into a rule that now
> matches. Your age private key in `~/.config/sops/age/keys.txt` is untouched
> throughout — `secrets-init` reuses an existing keypair rather than minting a
> second.
>
> Confirm the separation is real before moving on:
>
> ```bash
> python3 scripts/check_sops_rules.py
> ```
>
> `secrets/lab.sops.yaml` must resolve to the `secrets/lab...` rule, not to the
> catch-all.

## 5. The certificate

**On the monitoring host**, where the CA lives:

```bash
make certs ARGS="--host grafana-lab.matrix.elysium --ip 10.0.30.40 --dns grafana"
```

That writes into `certificates/` at the root of the checkout the stack is
deployed from — `/home/robo/code/Gerrrt/HomeLab/certificates/` on `prometheus`.
Three of the files there go to `alexander`:

| File | What it is |
| --- | --- |
| `ca.pem` | The lab CA. Prometheus verifies Grafana's leaf against it |
| `grafana-lab.matrix.elysium.pem` | The leaf you just issued |
| `grafana-lab.matrix.elysium-key.pem` | Its private key |

> [!CAUTION]
> **`ca-key.pem` is not on that list and must never go to another host.** It
> is the key that signs every certificate in the estate; a copy of it on a
> machine that sits on the segment built to hold attackers is a different
> class of problem from a leaked leaf. Its one copy is offline, on the medium
> that holds the age key ([`back-up-the-ca-key.md`](back-up-the-ca-key.md)),
> and nowhere else. Copy the three files by name. Do not `scp certificates/*`.

### Do it from Hicks, because the two hosts cannot reach each other

**`99 → 30` is closed.** An `scp` from `prometheus` to `alexander` does not
work — there is no rule that would carry it, and the only passes on that
interface are the two hypervisors' agent ports into the monitoring host,
`Saruman`'s and `gandalf`'s ([`network.md`](../network.md)). Hicks
reaches both segments, so the Mac is the only machine that can see both ends.

From the Mac. The first command matters because `certificates/` is gitignored,
so a fresh clone on `alexander` does not have it and `scp` would fail into a
directory that is not there:

```bash
ssh garnet@10.0.30.40 'mkdir -p code/Gerrrt/HomeLab/certificates && chmod 700 code/Gerrrt/HomeLab/certificates'

CERTS=/home/robo/code/Gerrrt/HomeLab/certificates
scp -3 -p \
  robo@10.0.99.20:$CERTS/ca.pem \
  robo@10.0.99.20:$CERTS/grafana-lab.matrix.elysium.pem \
  robo@10.0.99.20:$CERTS/grafana-lab.matrix.elysium-key.pem \
  garnet@10.0.30.40:code/Gerrrt/HomeLab/certificates/
```

`-3` routes the copy through the Mac without writing either file to its disk,
which is worth having for a private key. If your `scp` does not support it, do
it in two steps and `shred -u` the local copies afterwards — the key is the
whole point of the care.

`-p` preserves the mode. Check that it did, on `alexander`, because a default
umask would otherwise leave a private key world-readable:

```bash
ls -l ~/code/Gerrrt/HomeLab/certificates/
chmod 640 ~/code/Gerrrt/HomeLab/certificates/grafana-lab.matrix.elysium-key.pem
```

`0640` and owned by you is what the stack expects: Grafana runs as uid 472 and
gets your gid as a supplementary group (`group_add: ${RENDER_GID}` in
`compose.yaml`), which is how it reads the key without the key being readable
by everything on the host.

> [!WARNING]
> **Do not run `make certs ARGS=--ca` on `alexander`.** If the files are
> missing, `render-config.sh` stops and says to copy the leaf from the
> monitoring host, not to run that command. The point stands for anyone
> reaching for it anyway: it would mint a
> *second* certificate authority, and this stack's Prometheus verifies Grafana
> against the first one. Copy the leaf; do not issue a new root.

The `grafana` DNS SAN is not decoration: the `grafana` scrape job connects to
the compose service name and verifies against it.

## 6. Bring it up

```bash
make render STACK=lab
make up STACK=lab
```

Then open `https://10.0.30.40:3000` from Hicks. The existing 50 → 30 rule
already permits it — no new firewall rule anywhere, which is what ADR-0007
promised. Your browser will warn until you trust `certificates/ca.pem`; see
[`generate-certificates.md`](generate-certificates.md).

### Watch the leaf's expiry

The leaf from §5 is good for 825 days, and no estate probe can reach it. With
the stack up, mark this guest as the lab guest, on `alexander`:

```bash
sudo install -d -m 0755 /etc/homelab/lab-guest
```

Then install the reader from a checkout that can reach `alexander` over ssh,
`phoenix` for one. It prompts for the sudo password on `alexander`:

```bash
make install-agent-collectors AGENT=garnet@10.0.30.40 ARGS="--only lab-cert-expiry"
```

The directory is the installer's only way to tell this guest from the other
agent hosts, so the collector lands here and nowhere else. The timer reads the
leaf daily off `:9443` and `:3000`. The lab's rules for it, and how to renew,
are in [`generate-certificates.md`](generate-certificates.md#the-labs-leaf).
Check it with:

```bash
cat /var/lib/node_exporter/textfile_collector/cert-expiry-alexander.prom
```

Two `homelab_cert_checked` lines reading `1` are the pass.

## 7. Verify — including the thing that fails quietly

**Not `make validate` on this guest.** It checks every stack, not just this
one, and pulls every stack's images, about 38 GB; on 2026-11-13 that filled
`eden`'s OS disk. CI runs the full suite. If you must run it here, check
`df -h /` first.

The two log sources §0 is about, which is the check worth actually doing:

```bash
ls -l /var/log/auth.log /var/log/syslog
```

Both must exist and be `syslog:adm 0640`. If either is missing you are on a
journald-only install and Alloy will collect nothing from it while reporting
perfectly healthy.

Then confirm the agent is reading them, from the lab's own Grafana — Explore,
Loki datasource:

```logql
count by (job) (count_over_time({host="alexander"} [15m]))
```

Three jobs at minimum: `/var/log/auth.log`, `/var/log/syslog` and
`/var/log/journal`. **Two is the failure this runbook exists to prevent**, not a
quiet host.

And that the metrics path works:

```promql
up{instance="alexander"}
```

And that `sshd` still refuses passwords (§2). The drop-in outranks any later
edit of `sshd_config`, but only while it exists:

```bash
sudo sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|x11forwarding) '
```

All four must read `no`.

## 8. Write it down

The guest is not built until the documents say so, and the checks will tell you
if you forget:

- `docs/network.md` — a row in the ImaginationLAN table, and the note saying
  `Saruman` runs no guests is no longer true.
- `docs/architecture.md` — drop `**Not built yet**` from the `alexander` row.
  That marker is load-bearing: while it is there, `check_docs.py` requires the
  host to be **absent** from `network.md`, so adding the row without removing
  the marker fails and says the marker is stale.
- `docs/hardware.md` — removing the marker also raises the Alloy agent count,
  which fails the sentence there that states it. That is deliberate, and it is
  the moment that sentence should change.

  This bullet used to quote that sentence verbatim, and `check_docs.py` counted
  the quotation as a second claim of the same fact — so the runbook describing
  the failure became one more place to fix when it fired. Correctly: the check
  does not care whether prose is describing a number or asserting one.

`make check-docs` walks you through all three.
