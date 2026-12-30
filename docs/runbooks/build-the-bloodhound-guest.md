# Runbook: Build `eden`, the BloodHound CE guest

**Target:** `eden`, a guest on `Saruman` on ImaginationLAN (VLAN 30), running
[`stacks/bloodhound`](../../stacks/bloodhound).

**Time:** about an evening. §1–§3 take under an hour, because the OS comes
from a template rather than an installer.

**You will need:** `phoenix` with the toolchain
([`provision-lab-guests.md`](provision-lab-guests.md)), root on `Saruman`, the
Ubuntu template `901`
([ADR-0074](../adr/0074-build-the-lab-templates-with-packer-from-phoenix.md)),
a shell on `prometheus` for §4's certificate, the Mac on Hicks to carry it to
`eden`, and `alexander`.

**Before this:** the domain ([#414](https://github.com/Gerrrt/HomeLab/issues/414),
built 2026-09-25) and its population
([#449](https://github.com/Gerrrt/HomeLab/issues/449)). Ingesting an empty
domain proves the plumbing and nothing else. The paths get interesting once
the weaknesses of #449 are applied.

This builds what
[ADR-0081](../adr/0081-run-bloodhound-ce-on-a-saruman-guest.md) decided for
[#451](https://github.com/Gerrrt/HomeLab/issues/451): BloodHound CE on a guest
of its own, off between sessions, backed up by nothing. It follows
[`build-the-soc-guest.md`](build-the-soc-guest.md) and
[`build-the-sensor-guest.md`](build-the-sensor-guest.md). Where a step is the
same, this runbook points there and does not keep a second copy that drifts.

---

## 0. What is decided, and why

| | Decision | Why this and not the obvious alternative |
| --- | --- | --- |
| Name | `eden` | Continues the segment's summons |
| Address | `10.0.30.41/24` | Every `.x0` is taken. It sits in `alexander`'s decade, beside the other lab guest that serves a UI to a human |
| VMID | `141` | The last octet, legible from `qm list` |
| Tags | `on-demand` | Off between sessions, and `HypervisorGuestStopped` knows it ([ADR-0079](../adr/0079-tag-on-demand-guests-and-leave-them-out-of-the-stopped-guest-alert.md)) |
| `onboot` | `0` | For the same reason. A `Saruman` reboot does not bring it back, and should not |
| vCPU / RAM | 4 / 8 GiB | The stack's limits add up to about 6.1 GiB: BloodHound's 3, Postgres's 2, Alloy's 1, and 64 MiB each for the UI's Caddy and the socket proxy. The rest is the kernel, Docker and page cache |
| OS disk | 48 GB on `local-lvm` | `phoenix`'s choice of `local-lvm`: an OS disk does almost no I/O, and `large_data` is already allocated past its size (ADR-0081). ADR-0081 sized it at 32; the hand-built guest was grown to 48, and the rebuild under #1443 keeps 48 |
| Data disk | 32 GB on `large_data` | Postgres holds the graph too (ADR-0081), and its random reads are what the SSDs are for. A domain of tens of objects is megabytes of graph |
| Backup | **None** | The graph is one collection run from rebuilt, and the guest is rebuilt from this repository. It stays out of `golem`'s job |
| Firewall | `firewall=0`, and no rule on `morpheus` | The upload, the browser and the Alloy push are all intra-segment or already allowed (ADR-0081) |

## 1. Create the VM, from the template

The guest is a **full clone of template `901`**, Packer's Ubuntu
26.04 ([ADR-0074](../adr/0074-build-the-lab-templates-with-packer-from-phoenix.md)),
not an ISO install. A clone needs no console, and it starts from an image that
has already passed `scripts/packer-smoke.sh`. It also inherits the template's
shape, which differs from `alexander`'s and `odin`'s: q35 and OVMF, with an EFI
disk, and the guest agent already installed.

Check the room first, on `Saruman`, against both numbers ADR-0081 states. `pvesm status`
gives what is written, and the `lvs` sum gives what is allocated:

```bash
pvesm status | grep -E 'large_data|local-lvm'
lvs --noheadings --units g -o lv_size,pool_lv large_data \
  | awk '$2=="large_data"{s+=$1} END{print s " GiB allocated"}'
```

On 2026-10-06 that was 28.7% written and 920 GiB allocated of 876. This guest
adds 32 to the allocation. If the written figure is past half, stop and ask
why before adding anything.

The guest is declared in [`tofu/`](../../tofu/README.md) (`guests.tf`,
`bloodhound`), and made from `phoenix` like every pipeline guest
([`provision-lab-guests.md`](provision-lab-guests.md)). The declaration is §0's
table:

- the OS disk, the EFI disk and the cloud-init drive on `local-lvm`, the HDD
  mirror, without the template's `ssd=1`, as ADR-0081 decides;
- a 32 GiB data disk on `large_data`, as `scsi1`;
- `10.0.30.41/24` with the gateway and nameserver `10.0.30.1`;
- `firewall=0` on `net0`, its MAC pinned;
- tags `bloodhound` and `on-demand`, `onboot` off, and the `bloodhound` pool.

The search domain is not set, so Proxmox fills it from the host,
`Isengard.Lab`. That is harmless, but it was not chosen.

Three things have to be in place first:

1. **The pool grant**, as root on `Saruman`, once: the `/pool/bloodhound` line
   in [`provision-lab-guests.md` §2](provision-lab-guests.md#2-what-the-token-is-missing-on-saruman).
2. **`eden`'s MAC in `tofu/identities.auto.tfvars`** on `phoenix`, under
   `eden`, then escrowed with
   [`provision-lab-guests.md` §3](provision-lab-guests.md)'s command. A first
   build takes any free `BC:24:11` address; a rebuild keeps the one it had.
3. **`garnet`'s key on `phoenix`.** The guest's user is `garnet`, and it takes
   two keys: `phoenix`'s, which every pipeline guest has, and Hicks's, from
   `garnet`'s `authorized_keys` on `alexander`. That file holds several keys
   ([`build-the-lab-guest.md`](build-the-lab-guest.md) §2), so take the line
   whose fingerprint matches `ssh-keygen -lf ~/.ssh/id_ed25519.pub` on Hicks.
   Read the file on `Saruman`, and put that line on `phoenix` as
   `~/.config/proxmox/eden-garnet.pub` (`var.eden_operator_key_file`):

   ```bash
   qm guest exec 140 -- cat /home/garnet/.ssh/authorized_keys \
     | python3 -c 'import json,sys;print(json.load(sys.stdin)["out-data"],end="")' \
     | grep ssh-ed25519
   ```

**If `eden` exists already** (VMID 141 is in `qm list` on `Saruman`), it is
in the state: the hand-built guest was imported and replaced on 2026-11-12
under [#1443](https://github.com/Gerrrt/HomeLab/issues/1443), and the first
untargeted plan after it, on 2026-11-16, said *No changes*. The commands
below then only refresh it: the plan should say *No changes*, and anything
else is a stop. To rebuild it on purpose, use *Rebuild: replace it* below.

For a first build, on `phoenix`:

```bash
cd ~/code/Gerrrt/HomeLab
umask 077; set -a; . ~/.config/proxmox/phoenix.env; set +a
tofu -chdir=tofu plan -target='module.guest["eden"]' -out=eden.tfplan
tofu -chdir=tofu apply eden.tfplan && rm tofu/eden.tfplan
```

The plan should add the guest and the `bloodhound` pool, and nothing else.
Proxmox warns that the sum of thin volumes exceeds the pool. That is the
allocation ADR-0081 accepts, and the warning is expected.

### Rebuild: replace it

A replace destroys both disks, the graph and the guest's age key with them.
ADR-0081 accepts that: the graph is one collection run from rebuilt, and the
key is replaced by issuing new values.

```bash
tofu -chdir=tofu plan -replace='module.guest["eden"].proxmox_virtual_environment_vm.this' \
  -target='module.guest["eden"]' -out=eden.tfplan
tofu -chdir=tofu apply eden.tfplan && rm tofu/eden.tfplan
```

The plan should replace `eden` and nothing else. Then continue from §2. At
§3, the guest is new and so is its key: follow §11 for the `.sops.yaml` rule
and the secrets file.

## 2. First boot, and the data disk

The apply has already started the guest: the provider starts a guest when it
creates it, so there is no `qm start` here (on a running VM it errors).

[`scripts/prepare-bloodhound-guest.sh`](../../scripts/prepare-bloodhound-guest.sh)
is this section's data disk and §3's installs as one file, written for
[`build-fimbulwinter.md`](build-fimbulwinter.md) §4 and run there the same
way. It does not do the initramfs drop-in below. The steps here are what it
runs.

**Cloud-init's first boot leaves the guest on DHCP. Reboot once.** Its netplan
renames the NIC to `eth0` by MAC, and on the first boot the rename fails with
`[busy]` because the interface is already up. The guest then keeps a DHCP
lease (`10.0.30.103` on the first build) with the right config written but not
applied. `cloud-init status --long` shows the rename error. Once
`cloud-init status` says `done`:

```bash
qm reboot 141
qm guest exec 141 -- ip -br addr show eth0    # 10.0.30.41/24
```

The hostname comes from the VM's name, so it is `eden`. Every log line this
guest ships is labelled with it.

**The data disk** is `odin`'s § *The data disk*, with `bloodhound-data` for
`soc-data`, on the 32G `sdb`. That includes the `chattr +i` guard on the empty
mountpoint. Then create the two directories, owned by the uids the services
run as:

```bash
sudo install -d -m 0700 -o 999   -g 999   /srv/bloodhound-data/postgres
sudo install -d -m 0750 -o 0     -g 0     /srv/bloodhound-data/work
df -h /srv/bloodhound-data
```

These modes are what the directories have until the first `up`, not after
it. Each is the root of a named volume, and when a volume is first mounted
empty, Docker copies the image's directory, mode included, onto it. So after
§6, `postgres` is `1777` (the `postgres` image's `/var/lib/postgresql`) and
`work` is `0755`. That is expected. The data itself is in
`postgres/18/docker`, which Postgres creates `0700`, and it is checked there:

```bash
sudo stat -c '%a %u %n' /srv/bloodhound-data/postgres/18/docker    # 700 999
```

`qm guest cmd 141 get-fsinfo` on `Saruman` should list `/` and
`/srv/bloodhound-data`.

### No network in the initramfs

Ubuntu 26.04's initramfs is dracut's. It carries systemd-networkd and a
catch-all, `zzzz-dracut-default.network`, that runs DHCP on every interface,
so the NIC asks the lab's DHCP server for an address before the static `.41`
applies. `eden` leased `.106` from the pool on both of its boots on
2026-11-16, and `.101` on 2026-11-18. Template `901` leaves networking out of
the initramfs since `packer/ubuntu/no-initramfs-network.sh`, so a clone of a
template built after that needs only the check below. A clone of an older
`901`, `eden` as built, needs the drop-in the hand-installed guests carry
([`build-the-lab-guest.md`](build-the-lab-guest.md) §2):

```bash
sudo tee /etc/dracut.conf.d/10-homelab-no-network.conf >/dev/null <<'CONF'
# eden: no networking in the initramfs (build-the-bloodhound-guest.md §2).
# The root disk is local. With systemd-networkd in the image, its catch-all
# DHCPs the NIC before the static address applies.
# Same line as dracut's own dracut.conf.d/no-network profile.
omit_dracutmodules+=" net-lib systemd-networkd "
CONF
ls /var/run/reboot-required 2>/dev/null && echo 'reboot first'
k="$(uname -r)"
sudo cp -p "/boot/initrd.img-$k" "/boot/initrd.img-$k.pre-no-network"
sudo update-initramfs -u -k "$k"
sudo lsinitrd -m "/boot/initrd.img-$k" | grep -E 'net-lib|systemd-networkd'   # nothing
```

If `reboot first` prints, reboot, then run the last four lines. The
`dracut[E]` line for `dyn-netconf` is the omit working, as `alexander`'s §2
says. If the new image does not boot, open VM 141's console in the Proxmox web
UI, hold Esc for GRUB's menu, press `e`, add `.pre-no-network` to the end of
the `initrd` line's file name, and boot with Ctrl-X.

Either way, reboot and check that nothing before switch-root asked for an
address. The initramfs calls the NIC `ens18`; the running system calls it
`eth0`:

```bash
sudo journalctl -b -o short-iso | awk '/Switching root/{exit} {print}' | grep -cE 'DHCPv4|zzzz-dracut-default'   # 0
ip -4 -o addr show eth0 | awk '{print $4}'   # 10.0.30.41/24
```

Then delete the copy, if you made one.

## 3. Docker, the repository, and its own key

Install Docker, `age`, `git` and `make` as `alexander`'s §3 describes, and add
`garnet` to the `docker` group.

**Check the image store before going on.** §3 there writes `daemon.json` before
Docker is installed, because on Docker's containerd store Alloy's cAdvisor
exports only the root cgroup and no container here has a memory series:

```bash
docker info --format '{{.Driver}}'   # overlay2
```

`eden` was built before that step existed, read `overlayfs`, and was switched
on 2026-12-30. On a guest that still reads `overlayfs`, follow the switch in
[`build-the-sensor-guest.md`](build-the-sensor-guest.md) §4 with
`STACK=bloodhound`. BloodHound is down until its images are downloaded again,
so not during a collection or an upload. The named volumes and
`/srv/bloodhound-data` survive. With the stack up, all five containers must be
named:

```bash
curl -s http://127.0.0.1:12345/api/v0/component/prometheus.exporter.cadvisor.dockermetrics/metrics \
  | grep '^container_memory_rss' | grep -o '[{,]name="[^"]*"'
```

A `name=""` beside them is the whole guest.

**`sops` is the release binary, not the `.deb`.** The release's
`checksums.txt` covers the bare binaries and not the `.deb`, so the binary is
the one that can be verified. Its version and sha256 are `SOPS_VERSION` and
`SOPS_SHA256` in `scripts/prepare-bloodhound-guest.sh`, the one place they are
kept, and this reads them from `main`:

```bash
pins="$(curl -fsSL https://raw.githubusercontent.com/Gerrrt/HomeLab/main/scripts/prepare-bloodhound-guest.sh)"
V="$(sed -n 's/^SOPS_VERSION=//p' <<<"$pins")"; SHA="$(sed -n 's/^SOPS_SHA256=//p' <<<"$pins")"
curl -fsSLo /tmp/sops "https://github.com/getsops/sops/releases/download/v$V/sops-v$V.linux.amd64"
echo "$SHA  /tmp/sops" | sha256sum -c - && sudo install -m 0755 /tmp/sops /usr/local/bin/sops
rm -f /tmp/sops
```

Clone the repository as `garnet` to `~/code/Gerrrt/HomeLab`. **Do not run
`make validate` in this checkout.** It pulls every stack's images, about 38 GB,
and on 2026-11-13 that filled `eden`'s OS disk to 100%:
rsyslog lost its writes until the images were pruned. The checkout is here
for `secrets-init`, `secrets-edit` and `make up`. CI runs the full suite.
`make validate` on `phoenix` is partial: `phoenix` has no Docker by design,
so the checks that run an image are skipped there and a green run does not
prove them. If it has been run here, `docker image prune -a` takes the disk
back, but it keeps only images a container still uses: after §6's `make up`,
the stack's five; before it, or after a `make down`, none, and the next
`make up` pulls them again.

Then, **on `eden`**:

```bash
cd ~/code/Gerrrt/HomeLab
make secrets-init STACK=bloodhound
```

That writes `eden`'s public key over `REPLACE_WITH_BLOODHOUND_AGE_PUBLIC_KEY`
in the `bloodhound` rule of `.sops.yaml`. Check that the file resolves to that
rule and not to the catch-all:

```bash
scripts/check_sops_rules.py | grep bloodhound
```

`secrets-init` also says to back the key up off the machine. **Do not.**
ADR-0081 gives this key no backup on purpose: everything it opens is
re-issuable. Losing it means replacing it, and § 11 is how.

Fill the three values that are made here.
[`secrets/bloodhound.example.yaml`](../../secrets/bloodhound.example.yaml)
says how each is made, and the admin password's symbol is the one that gets
forgotten:

```bash
make gen-secret ARGS='--count 2'
openssl rand -base64 32
make secrets-edit STACK=bloodhound
```

Leave `INGEST_TOKEN` for §5.

## 4. The certificate

As `alexander`'s §5, with a different leaf. **On `prometheus`**, where the CA
lives:

```bash
make certs ARGS="--host bloodhound.matrix.elysium --ip 10.0.30.41 --dns bloodhound"
```

Three files go to `eden`: `ca.pem`, `bloodhound.matrix.elysium.pem` and
`bloodhound.matrix.elysium-key.pem`. The CA is what this guest's Alloy
verifies the metrics port against: BloodHound serves that port on the same
leaf, and the `bloodhound` DNS SAN is the name the scrape checks.
**Never `ca-key.pem`.**

From the Mac, since `99 → 30` is closed:

```bash
ssh garnet@10.0.30.41 'mkdir -p code/Gerrrt/HomeLab/certificates && chmod 700 code/Gerrrt/HomeLab/certificates'
```

```bash
CERTS=/home/robo/code/Gerrrt/HomeLab/certificates
scp -3 -p \
  robo@10.0.99.20:$CERTS/ca.pem \
  robo@10.0.99.20:$CERTS/bloodhound.matrix.elysium.pem \
  robo@10.0.99.20:$CERTS/bloodhound.matrix.elysium-key.pem \
  garnet@10.0.30.41:code/Gerrrt/HomeLab/certificates/
```

On `eden`, the key must be `0640` and yours. BloodHound runs as root with no
capabilities, so it cannot read past permission bits. It reads the key
through your gid (`group_add: ${RENDER_GID}`), the way Grafana does:

```bash
chmod 640 ~/code/Gerrrt/HomeLab/certificates/bloodhound.matrix.elysium-key.pem
```

> [!WARNING]
> **Do not run `make certs ARGS=--ca` on `eden`.** If the files are missing,
> `render-config.sh` stops and tells you not to. It would mint a second CA that
> no browser on Hicks trusts.

## 5. Its token at the lab's ingest proxy

`eden`'s Alloy pushes to `alexander`, and since
[#834](https://github.com/Gerrrt/HomeLab/issues/834) every client pushes with
its own token. The lab's half of this goes in **the same pull request** as
`eden`'s `.sops.yaml` key, in the order golem's did
([#896](https://github.com/Gerrrt/HomeLab/pull/896)).
`stacks/lab/compose.yaml` requires every token it names, so merging the name
before the value is in `secrets/lab.sops.yaml` fails `alexander`'s next
render.

1. **On `alexander`**, generate it and add it as `INGEST_TOKEN_EDEN`:

   ```bash
   openssl rand -hex 32
   make secrets-edit STACK=lab
   ```

2. **In the same branch**, add `INGEST_TOKEN_EDEN` in the places golem's
   was added:
   - the `ingest_auth` map in `stacks/lab/Caddyfile`, as `eden agent` with
     the next two ports (`9105 3105` on the first build), and the client list
     in its header comment;
   - a `bound_metrics "eden"` and a `bound_logs "eden"` block on those two
     ports in `stacks/lab/ingest-relay/relay.alloy` (ADR-0149);
   - the `caddy` service's environment in `stacks/lab/compose.yaml`;
   - `COMPOSE_VARS` in `scripts/render-config.sh`;
   - `scripts/seed-validation-env.sh`;
   - `secrets/lab.example.yaml`, with where its other copy goes;
   - its entry in `controls/credentials.yaml`.

   Then update the client count in `stacks/lab/README.md`.
3. **On `eden`**, set `INGEST_TOKEN` to the same value with
   `make secrets-edit STACK=bloodhound`.
4. Once merged, `make up STACK=lab` on `alexander`.

## 6. Bring it up

On `eden`:

```bash
make up STACK=bloodhound
docker compose -f stacks/bloodhound/compose.yaml ps
```

All five must be up: `app-db` and `caddy` `healthy`, and `bloodhound`,
`docker-socket-proxy` and `alloy` `running`. `bloodhound` has no health check;
ADR-0081 and its compose comment say why. `caddy` is the UI's fence on `8443`:
it answers Hicks's `10.0.50.0/24` and returns `403` to the rest of VLAN 30
([#1428](https://github.com/Gerrrt/HomeLab/issues/1428),
[`stacks/bloodhound/README.md`](../../stacks/bloodhound/README.md)).

**Three things in this stack were reasoned, not booted, when it was written.**
Check each one now:

- **BloodHound as root with no capabilities**, writing only to `work/`, and
  reading the image's root-only SharpHound files:

  ```bash
  docker logs bloodhound-app 2>&1 | grep -iE 'permission|denied|read-only' || echo clean
  ```

  If it fails, find out **what** it wants before changing the user. As
  `nobody`, the first start on 2026-10-07 could not read the image's 0600
  SharpHound files, which is why this is root now. The compose comment has
  the reasoning.
- **The graph in Postgres.** BloodHound's start log names the graph driver
  it opened. It must be `pg`, and `docker logs bloodhound-app` must show no
  `neo4j` connection attempts:

  ```bash
  docker logs bloodhound-app 2>&1 | grep -iE 'graph|driver|neo4j' | head
  ```

- **The metrics scrape, over TLS.** The image is distroless, so nothing in it
  can `curl` its own port. Alloy's UI on `127.0.0.1:12345` shows
  `prometheus.scrape.bloodhound`'s last scrape and error. A certificate error
  there means the leaf lacks the `bloodhound` SAN. §7's `up{job="bloodhound"}`
  is the same answer from `alexander`.

**Report patch state**, so a held security update or a pending reboot reaches
someone while the guest runs. The lab's `SecurityUpdatesPending`,
`RebootRequired` and `PatchStateStopped` read `apt-patch-state.prom`, and a
guest without the timer is invisible to all three. Until 2026-11-19 this step
was missing: the guest reported until its rebuild on 2026-11-13, from a timer
put there by hand, and not after. `make up` has created the textfile
directory. From the checkout on Hicks, logged in as `garnet`; the installer
asks for its sudo password once:

```bash
make install-agent-collectors AGENT=garnet@10.0.30.41 ARGS='--only patch-state'
```

It must end with `apt-patch-state.prom written, mode 644`. The timer is
`Persistent=true`, so a run missed while the guest was off happens at its next
boot. `PatchStateStopped` names `eden` as on-demand and leaves it out while
none of its node metrics arrive (ADR-0079's reasoning), so shutting it down is
not an alert; a dead collector on a running `eden` still is.

**Prune unused images**, weekly, as the other Docker hosts do. The audit of
2026-12-29 found this guest without the timer, holding seven linter images no
container used. Run it after `make up`, never before: it starts one run at
once, and that run deletes every image no container uses.

```bash
make install-agent-collectors AGENT=garnet@10.0.30.41 ARGS='--only prune-images'
```

It must end with `last run succeeded`.

**Join its patch ring.** `scripts/configure-patching.sh` puts `eden` on ring 1,
and a rebuilt guest has none of it until the script installs it again, as
[`patch-the-hosts.md`](patch-the-hosts.md) describes (`--install`, then
`--check`).

Then shut it down cleanly. That is what "off between sessions" means, and the
first session should start from it:

```bash
sudo poweroff
```

## 7. Verify, and the proof that closes #451

Start the guest from `Saruman` with `qm start 141`, and wait for `make up`'s
containers to come back. They have `restart: unless-stopped`.

1. **The UI, over TLS.** From the Mac, open `https://10.0.30.41:8443/`. The
   certificate must verify against the estate's CA, which Hicks already
   trusts for the two Grafanas. Log in as `admin` with
   `BLOODHOUND_ADMIN_PASSWORD`, then change the password in the UI at once
   and keep the new one in your password manager, not in the repository.
   `BLOODHOUND_ADMIN_PASSWORD` only creates `admin` on the first start
   (`bhe_recreate_default_admin` is `false`), so it is a bootstrap value:
   it sits in `.env` and in the container's environment, which anyone in
   the `docker` group can read, and must not stay the live login.
2. **A collection, ingested.** Download SharpHound from the UI, under
   *Download Collectors*, so its version is the one the server's schema
   expects. The UI answers Hicks only (`403` from VLAN 30, §6), so download it
   on a Hicks workstation and carry it to `carbuncle`: `scp` it through
   `phoenix` to `Administrator@10.0.30.54` (phoenix's `~/.ssh/id_ed25519`
   reaches every guest as the built-in Administrator; `carbuncle` is VMID 154).
   Run it there as an ordinary domain user:

   ```powershell
   .\SharpHound.exe -c All --domain ad.matrix.elysium --zipfilename eden-first.zip
   ```

   The user is any of the population (#449), say `AD\acooper`. Its password is
   printed on `phoenix`, never stored — but `population-credentials.yml` reads
   `ansible.cfg` and the `LAB_POPULATION_SEED` it derives the password from
   from the checkout's `ansible/` directory, so run it from there with the
   proxmox env exported, as `ansible/README.md` sets up:

   ```bash
   set -a; . ~/.config/proxmox/phoenix.env; set +a
   cd ansible
   ansible-playbook population-credentials.yml -e population_only=acooper
   ```

   The earlier repo-root shell will not find the playbook. Sign in at
   `carbuncle`'s console (Proxmox, VMID 154): RDP is off on all six guests, so
   a domain user has no remote session to use.

   Three things the first run (2026-11-16) hit, so a later one need not:

   - **Defender quarantines SharpHound through AMSI**, as it loads, not on
     disk — so a folder exclusion does not help; a process exclusion for
     `SharpHound.exe`, or turning real-time protection off for the run in the
     Windows Security UI, does. `AD\acooper` is an ordinary user and cannot
     change Defender: make the change elevated as the endpoint's local
     administrator `labadmin`, then run SharpHound back in `acooper`'s own
     session. Once the `laps_base` tag has run, `labadmin`'s password is LAPS's: read
     it on `bahamut` with `Get-LapsADPassword -Identity carbuncle -AsPlainText`,
     and expect LAPS to reset it 24 hours after you use it. Before that, on the
     two hand-built endpoints it is the one typed at Windows setup, not
     `LAB_ENDPOINT_ADMIN_PASSWORD`. Tamper Protection
     means this is a UI action, not a `Set-MpPreference` one. **Leave the
     detection in place**: SharpHound caught on a workstation, logged against
     the user, is the event the SOC side of the lab exists to raise (#266),
     not something to clear. Afterwards undo exactly what you changed —
     re-enable real-time protection, and if you added the process exclusion,
     remove it, because re-enabling protection does not clear an exclusion.
   - **The network collectors do not work here by default.**
     `bloodhound-ce-python` and `netexec` authenticate, but both DCs enforce
     LDAP signing and have no LDAPS certificate (the lab runs no AD CS,
     [ADR-0145](../adr/0145-run-no-ad-cs-in-the-lab-domain-so-no-ldaps-or-pkinit.md)), so
     neither can collect: signing refuses plain LDAP, and `636` has no cert.
     SharpHound on a domain host is the path, because the Windows LDAP client
     signs and seals over `389` natively. Signing is lifted only by the
     `unsigned_ldap` switch
     ([ADR-0141](../adr/0141-switch-three-of-the-dcs-shipped-defaults-and-keep-dsheuristics.md),
     `build-the-lab-domain.md` §5a). While it is present the Linux collectors
     work, but the graph that answers "no path with every switch off" is
     SharpHound's, collected with it absent.
   - **Getting the zip to the UI.** `carbuncle`'s own browser cannot upload
     (Hicks only, above), and RDP is off, so pull the zip off `carbuncle` from
     `phoenix` with `scp` as the built-in Administrator — `acooper` has no SSH
     key, phoenix's `~/.ssh/id_ed25519` does — then carry it to a Hicks
     workstation and upload it there. From the checkout root on `phoenix`:

     ```bash
     scp -i ~/.ssh/id_ed25519 -o UserKnownHostsFile=ansible/.known_hosts \
       Administrator@10.0.30.54:'C:/Users/acooper/eden-first.zip' .
     ```

   Upload the zip under *Administration → File Ingest*. The job must finish
   **Complete**, not *Partially Complete*. Then delete every copy of the zip:
   it is a map of the domain's weaknesses, and the audit counts none outside
   `/srv/bloodhound-data`.
3. **A graph with edges in it.** In *Explore*, search
   `DOMAIN ADMINS@AD.MATRIX.ELYSIUM` and open *Members*. Then run the
   pre-built query *Shortest paths to Domain Admins*. Before #449's
   weaknesses, a short path through the Tier 0 groups is the expected answer.
   After them, the answer is the point of the exercise.
4. **It reaches `alexander`, and nothing reaches VLAN 99.**
   - In the lab's Grafana, `up{job="bloodhound", instance="eden"}` must read
     1, and `{host="eden"}` in Loki must return container logs.
   - In the estate's Prometheus, `{host="eden"}` must be empty, and
     `homelab_guest_on_demand{vmid="141"}`, which is the hypervisor's fact
     about the guest, must read 1.
5. **Off is not an alert.** `qm shutdown 141`. An hour later,
   `HypervisorGuestStopped` must not have fired for VMID 141.
6. **Nothing was backed up.** On `golem`, `proxmox-backup-client snapshot
   list` shows no `vm/141`.

## 8. Saved queries, if they ever matter

ADR-0081 backs up nothing, and the one thing on this guest that a collection
run does not rebuild is the custom queries saved in the UI. If those become
worth keeping, export them, not the volume. *Explore → Cypher → Saved
Queries* exports each one as JSON, and the JSON is small enough to commit
under `stacks/bloodhound/` as a file the next build imports. That is a
decision for the day it happens, and ADR-0081 lists it as a reason to reopen.

## 9. Write it down

On the same day, in one pull request with §5's lab changes:

- `.sops.yaml` with `eden`'s key, and the new `secrets/bloodhound.sops.yaml`.
- In `docs/architecture.md`, drop **Not built yet** from `eden`'s row and
  count it in `Saruman`'s.
- In `docs/network.md`, give `eden` a row in the VLAN 30 table and rewrite its
  note in the past tense. `scripts/check_docs.py` fails until both are done.
  The Alloy-agent count in `docs/hardware.md` rises by one in the same run.
- A `docs/changelog.md` entry with §7's results.
- In `docs/roadmap.md`, remove #451's entry: a closed issue's entry leaves,
  and anything worth keeping goes to the changelog. That closes the automation
  milestone.
- The pull request's description says "Closes #451." as its own sentence.

## 10. Take it out

1. Remove `eden` from `tofu/guests.tf` and its line from
   `identities.auto.tfvars` (and the escrow). Then on `phoenix`,
   `tofu -chdir=tofu apply`. The plan should destroy the guest and the
   `bloodhound` pool, and nothing else.
2. Remove the `bloodhound` rule from `.sops.yaml`, then
   `secrets/bloodhound.sops.yaml`. On `alexander`, remove `INGEST_TOKEN_EDEN`
   from every place §5 added it, the map line's two ports and the relay's
   two `eden` blocks included.
3. Remove `stacks/bloodhound/`, its Dependabot entry and its line in
   `ABSENT_BINARIES`. Then let `scripts/check_docs.py` say which sentences are
   left.
4. Revoke the leaf on `prometheus` by deleting its two files. The estate's CA
   has no CRL, so the leaf stays valid until it expires. Nothing trusts it for
   anything but `bloodhound.matrix.elysium`.

## 11. Lost the guest, or its key

The key has no backup (ADR-0081), so a rebuilt `eden` cannot open the
committed `secrets/bloodhound.sops.yaml`. **`make secrets-init` will not fix
that on its own.** It writes a key only over the
`REPLACE_WITH_BLOODHOUND_AGE_PUBLIC_KEY` placeholder. Finding a different real
key in the rule, it warns, suggests `secrets-add-recipient` from a host that
can still decrypt, and changes nothing. No such host exists, so the rule and
the file are reset instead, on the new guest, after §1–§3's install steps:

```bash
cd ~/code/Gerrrt/HomeLab
sed -i '/path_regex: secrets\/bloodhound/,/age1/ s|age1[a-z0-9]*|REPLACE_WITH_BLOODHOUND_AGE_PUBLIC_KEY|' .sops.yaml
git diff .sops.yaml    # exactly one line: the bloodhound rule's recipient
rm secrets/bloodhound.sops.yaml
make secrets-init STACK=bloodhound
```

**Check the `git diff` before going on.** The `sed` is scoped to the lines
from the `bloodhound` rule's `path_regex` to its key, and must change that
line only. An unscoped `s|age1…|` replaces every rule's key, which was caught
testing this section. If the diff shows more than one line,
`git checkout .sops.yaml` and make the edit by hand.

Then refill the file as §3 says, with new values. `INGEST_TOKEN` is the one
value that is not new: take `INGEST_TOKEN_EDEN` from `secrets/lab.sops.yaml`
on `alexander`, as §5 does. Or rotate it on both guests in the same pull
request.

**The old data does not survive new secrets.** Postgres sets its password only
when it initialises an empty data directory, so a surviving
`/srv/bloodhound-data/postgres` still expects the old one. Empty it and collect
again. ADR-0081 accepts that cost, a collection run:

```bash
docker compose -f stacks/bloodhound/compose.yaml down
sudo find /srv/bloodhound-data/postgres /srv/bloodhound-data/work -mindepth 1 -delete
```

Commit `.sops.yaml` and the new `secrets/bloodhound.sops.yaml` through a pull
request, then continue from §4.
