# Runbook: Build `trinity`, the host that runs `stacks/sensitive`

**Target:** the HP ProDesk 600 G4 DM, `trinity`, at `10.0.99.40` on
Winterfell (VLAN 99)
**Time:** an evening for §§1–9; the first logins and the forwarder are a
second sitting
**You will need:**

- A monitor and keyboard on the box for §§1–3.
- An Ubuntu Server 26.04 LTS installer stick.
- The 2 TB USB drive.
- A shell on `prometheus` with this repository's main checkout.
- The pfSense UI from Hicks.
- Your password manager, for four new entries: the root disk's recovery
  passphrase, the photo disk's recovery passphrase, the BIOS password and your
  login on the box.

This is [#404](https://github.com/Gerrrt/HomeLab/issues/404)'s procedure, and
it leans on four others rather than repeating them:

- [`build-the-tier-ca.md`](build-the-tier-ca.md) for the CA.
- [`add-a-host-override.md`](add-a-host-override.md) for the names.
- [`forward-dns-to-adguard.md`](forward-dns-to-adguard.md) for the forwarder.
- [`restore-the-sensitive-tier.md`](restore-the-sensitive-tier.md) for the
  backup and its proof.

The stack's own README,
[`stacks/sensitive/README.md`](../../stacks/sensitive/README.md), is the
acceptance list. Its *What `make validate` still does not prove* section is
what §9 below proves on the real host.

> [!IMPORTANT]
> **The box arrives here from #92's rehearsal, not from the seller.** pfSense
> is on it, Windows is gone, and Secure Boot and legacy boot are both off.
> **The I226 card stays fitted** in the second M.2 slot
> ([`hardware.md`](../hardware.md)). Ubuntu sees it as `enp1s0`, and nothing
> here configures it: it is there so that the day `trinity` becomes the
> firewall is a straight-through restore
> ([ADR-0034](../adr/0034-run-the-sensitive-tier-on-the-prodesk-and-make-it-the-spare-hardware.md),
> [`restore-the-firewall.md`](restore-the-firewall.md) §3). Everything below
> overwrites the rehearsal.

## 0. What is decided, and why

| | | |
| --- | --- | --- |
| OS | Ubuntu Server 26.04 LTS | The same release `prometheus` and `oracle` run since 2026-10-15; chosen when they were still on 24.04, for two more years of support. It builds its initramfs with dracut, which is what lets §4 use `systemd-cryptenroll`. Docker publishes packages for it (`resolute`) |
| Address | `10.0.99.40/24`, static, plus a Kea reservation | Chosen on 2026-09-09 and already in the stack's `.env.example` as `DNS_BIND_ADDR` |
| Root disk | LUKS2 under LVM; the key enrolled in the TPM against PCR 7 by `systemd-cryptenroll`; the installer's passphrase kept as recovery | [ADR-0054](../adr/0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md) |
| Photo disk | LUKS2 on the 2 TB USB drive, opened at boot by a keyfile on the root, plus a recovery passphrase | ADR-0054 |
| Immich's library | `/srv/immich`, the stack's `IMMICH_UPLOAD_LOCATION` default | [#132](https://github.com/Gerrrt/HomeLab/issues/132) |
| Secrets | `secrets/sensitive.sops.yaml`, encrypted to `trinity`'s own age key and the technical second's ([ADR-0024](../adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md), [#835](https://github.com/Gerrrt/HomeLab/issues/835)) | The `sensitive` rule in `.sops.yaml` |
| CA | The tier's own root, minted on `prometheus`; only the bundle travels | [ADR-0037](../adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md) |
| Telemetry | An Alloy agent, pushing to `10.0.99.20`, like `oracle` | The stack README |
| Wireless | Not configured | The box has an Intel Wireless-AC 9560 that pfSense had to be told to ignore. Linux drives it happily, which is exactly why netplan gets no Wi-Fi stanza |

**Who does what.** Anything that types a secret, answers a `sudo` prompt or
clicks in pfSense is the operator's. The rest can be done over SSH from
a Hicks workstation once §3 has authorised a key, including by a Claude Code
session there. Not from `prometheus`: its key is the one its unattended jobs
use, and `trinity` does not take it
([ADR-0150](../adr/0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md)).
Nothing in this runbook needs a secret to cross that SSH session.

## 1. Firmware, at the bench

Power on and press **F10**.

- **Advanced → Secure Boot Configuration:** Secure Boot **Enable**, legacy
  support **Disable**. HP asks for a four-digit confirmation code on the next
  boot, as it did during the rehearsal. Type it.
- **Security → TPM Embedded Security:** TPM device **Available**, TPM state
  **Enabled**. Do not clear it.
- **Advanced → Power-On Options → After Power Loss:** **Power On.** Without
  this, the box stays off after a power cut, and the TPM unlock in §4 saves
  nothing.
- **Security → Administrator Tools → Create BIOS Administrator Password.**
  Save it in the password manager. ADR-0054 relies on it: without it, anyone
  at the console can boot a signed live stick that measures the same PCR 7.
- Leave USB boot on for now. §2 needs it and turns it off at the end.

## 2. Install Ubuntu Server

**Unplug the 2 TB drive first.** The installer offers every disk it can see,
and that one is formatted in §5, not here.

- **Hostname `trinity`.** `render-config.sh` labels every metric and log line
  with it.
- **Your account is the first user, so uid `1000`.** Immich and Paperless-ngx
  run as `${RENDER_UID}`, the uid that runs `make up`. Nothing requires
  exactly 1000, but §5 chowns the library disk to whoever this is, so do not
  create a second login later and deploy from that one.
- **Static addressing on the onboard NIC** (`eno1`, the I219-LM). The
  installer defaults to DHCP, and on 2026-09-28 that default was kept by
  accident: Kea handed out `10.0.99.100`, the first address in the pool.
  Edit `eno1`, set IPv4 to *Manual*, and fill in:

  | | |
  | --- | --- |
  | Subnet | `10.0.99.0/24` |
  | Address | `10.0.99.40` |
  | Gateway | `10.0.99.1` |
  | Name servers | `10.0.99.1` — Unbound on the gateway ([ADR-0010](../adr/0010-keep-the-resolver-on-the-gateway.md)) |
  | Search domains | `matrix.elysium` |

  Leave the wireless interface (`wlp0s20f3`) and the I226 (`enp1s0`)
  unconfigured. If the box came up on DHCP anyway, *If something goes wrong*
  has the fix.
- **Storage: custom is not needed.** Choose *Use an entire disk* on the
  512 GB Timetec NVMe, tick **Set up this disk as an LVM group** and **Encrypt
  the LVM group with LUKS**, and give it a passphrase generated in the
  password manager. That passphrase is the recovery key for the life of the
  box. Skip the recovery-key option the installer offers beside it, which
  writes a key file you would then have to find a home for.
- **Give `ubuntu-lv` the whole volume group.** On the storage summary, edit
  `ubuntu-lv` and set it to the maximum. The guided layout leaves half the
  volume group unallocated, and `build-the-lab-guest.md` §2 records what that
  cost last time.
- **Install OpenSSH server.** Import no keys here; §3 does it. Skip every
  snap the installer offers, Docker included. 26.04 installs `snapd` and two
  base snaps regardless, which is harmless.

When it asks you to remove the stick, go back into **F10**: **Advanced →
Boot Options**, untick USB storage boot, and leave the NVMe first. Rack the
box on its tray at U16, its brick on PDU outlet 7
([`hardware.md`](../hardware.md)), and cable its onboard port to a port of
`neo` that is untagged Winterfell (PVID 99), the VLAN `prometheus` and
`oracle` are on. [`network.md`](../network.md) does not record which port
`trinity` uses; read it from `neo`'s forwarding table once the box is up, and
record it there.

## 3. First boot, the key, and the reservation

The first boot stops at the LUKS prompt. Type the passphrase once: §4 is
what makes this the last time.

From a Hicks workstation, in your own terminal:

```bash
ssh-copy-id <you>@10.0.99.40
ssh <you>@10.0.99.40 'hostname; id -u; ip -br link; lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT; mokutil --sb-state; ls /sys/class/tpm'
```

Expect:

- `trinity` and `1000`.
- `eno1` UP.
- A `crypto_LUKS` partition on `nvme0n1` with the volume group inside it.
- `SecureBoot enabled`.
- `tpm0`.

Anything else stops the build here. A disabled Secure Boot makes §4's seal
meaningless, and a missing TPM makes it impossible.

**SSH: keys only.** The installer's OpenSSH takes passwords, and cloud-init's
`50-cloud-init.conf` drop-in can keep it that way. The audit of 2026-11-13
found `trinity` answering `publickey,password`, with X11 forwarding on and 17
keys imported from GitHub in `authorized_keys`. Your account here is in
`sudo`, `docker` and `lxd`, so a guessed password is root on the host that
holds the household's data. `trinity` has no host firewall by decision
([`security.md`](../security.md)), so this drop-in is the control on `22`.

Keep `~/.ssh/authorized_keys` to the machines you administer it from:
Hicks's, put there by `ssh-copy-id` above, and the operator's laptop's, which
was kept by decision on 2026-11-20. Not `prometheus`'s: its key is its
unattended jobs', none of them logs in here, and it came off on 2026-11-30
(ADR-0150). Install the laptop's now, from the laptop, while a password still
works:

```bash
ssh-copy-id <you>@10.0.99.40
```

Delete every other line in the file, including any `gh:` import. Before
going further, prove a fresh key login from each machine; run this on
Hicks and on the laptop, and each must succeed with no password prompt:

```bash
ssh -o ControlPath=none -o PreferredAuthentications=publickey -o PasswordAuthentication=no <you>@10.0.99.40 true
```

If either fails, fix that machine's key first: the next step takes away the
password it would otherwise fall back on. Then log in with a key and keep that
session open while you do the rest, so a mistake cannot lock you out:

```bash
sudo tee /etc/ssh/sshd_config.d/10-trinity.conf > /dev/null <<'EOF'
# Keys only (build-the-sensitive-tier-host.md §3). Sorts ahead of
# 50-cloud-init.conf, and sshd keeps the first value it reads, so these win.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
X11Forwarding no
EOF
sudo sshd -t && sudo systemctl reload ssh
sudo sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|x11forwarding) '
```

All four read `no`. Then, from Hicks, in a new terminal, prove both
halves. `ControlPath=none` makes each probe open a fresh connection instead
of riding on the session you kept open:

```bash
ssh -o ControlPath=none -o PubkeyAuthentication=no -o PreferredAuthentications=password <you>@10.0.99.40 true
```

```bash
ssh -o ControlPath=none -o PreferredAuthentications=publickey -o PasswordAuthentication=no <you>@10.0.99.40 true
```

The first must fail with `Permission denied (publickey)`, and the second must
succeed. Run the second from Hicks too.

**Tell networkd to leave the other two interfaces alone.** 26.04's dracut
leaves a catch-all, `zzzz-dracut-default.network`, that runs DHCP on every
interface netplan does not name. That is the I226 (`enp1s0`) and the Wi-Fi
(`wlp0s20f3`), so a cable in the wrong port would quietly take a lease:

```bash
printf '[Match]\nName=enp1s0 wlp0s20f3\n\n[Link]\nUnmanaged=yes\n' | sudo tee /etc/systemd/network/10-trinity-unmanaged.network
sudo networkctl reload
networkctl list
```

Both show `unmanaged`, and `eno1` shows `configured`.

**The Kea reservation.** On `morpheus`: *Services → DHCP Server →
WINTERFELL*, add a static mapping with `eno1`'s MAC (the line above prints
it), `10.0.99.40`, hostname `trinity`, and description "Sensitive tier —
ADR-0034". The address is static on the host already; the reservation is what
stops Kea handing `.40` to anything else.

**Hicks's pass to the tier.** Hicks reaches Winterfell by a named list
([ADR-0031](../adr/0031-narrow-hicks-to-a-named-list-on-winterfell-and-leave-the-lab-open.md)),
and on 2026-09-27 that list had SSH to the whole segment but **no HTTPS to
`10.0.99.40`**. Every browser and phone reaches the tier on 443, so add it:

- *Firewall → Rules → HICKS*.
- Pass, TCP, source *HICKS subnets*, destination single host `10.0.99.40`,
  port HTTPS.
- Description "Allow HTTPS to trinity".
- Drag it **above** *Block access to Winterfell*, beside *Allow HTTPS to the
  wiki*.
- Save, then Apply.

## 4. Tooling, and the seal to the TPM

One block, pasted on `trinity`. It asks for your `sudo` password once:

```bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl git make age tpm2-tools smartmontools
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
pins="$(curl -fsSL https://raw.githubusercontent.com/Gerrrt/HomeLab/main/scripts/prepare-bloodhound-guest.sh)"
V="$(sed -n 's/^SOPS_VERSION=//p' <<<"$pins")"; SHA="$(sed -n 's/^SOPS_SHA256=//p' <<<"$pins")"
curl -fsSLo /tmp/sops "https://github.com/getsops/sops/releases/download/v$V/sops-v$V.linux.amd64"
echo "$SHA  /tmp/sops" | sha256sum -c - && sudo install -m 0755 /tmp/sops /usr/local/bin/sops
rm -f /tmp/sops
```

`sops`'s version and its sha256 are `SOPS_VERSION` and `SOPS_SHA256` in
[`scripts/prepare-bloodhound-guest.sh`](../../scripts/prepare-bloodhound-guest.sh),
the one place the repository keeps them; the block reads them from `main`.
A host already set up may run an older one: 3.9.4 and 3.13.3 read and edit
each other's files (measured 2026-12-22). The release binary is installed, not
the `.deb`, because the release's `checksums.txt` covers the binary only, and
`sha256sum -c` refuses a download that is not the pinned one.

**`daemon.json` comes before Docker, on purpose.** A fresh Docker 29 stores
images through containerd (`docker info` says `overlayfs`). The Alloy
agent's cAdvisor half cannot read that store, and logs `cannot unix dial
containerd` every few seconds with no per-container metrics. `prometheus` and
`oracle` were installed on older Docker and kept `overlay2`. On 2026-09-28 this
was found after the first `make up`; switching then cost a `make down`, a Docker
restart and every image downloaded again. The volumes survived it.
`docker info --format '{{.Driver}}'` must print `overlay2`.

Then the seal. Find the LUKS partition, rather than assuming `p3`, and
enrol the TPM into a keyslot of its own:

```bash
LUKS=$(sudo blkid -t TYPE=crypto_LUKS -o device | grep nvme)
echo "$LUKS"
sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=7 "$LUKS"
sudo sed -i '/^dm_crypt-0 /s/ luks$/ luks,tpm2-device=auto/' /etc/crypttab
echo 'add_dracutmodules+=" tpm2-tss "' | sudo tee /etc/dracut.conf.d/tpm2.conf
sudo update-initramfs -u -k all
```

`systemd-cryptenroll` asks for the LUKS passphrase. That is the only time it
is typed outside a recovery. On 26.04, `update-initramfs` is dracut's
wrapper, not initramfs-tools. The `tpm2-tss` line makes sure the TPM
libraries go into the image, rather than relying on dracut to notice them.
Then check all three halves:

```bash
sudo systemd-cryptenroll "$LUKS"
cat /etc/crypttab
sudo lsinitrd | grep -c -E 'tss2|systemd-cryptsetup'
```

1. The first lists two slots, `password` and `tpm2`.
2. The second ends `luks,tpm2-device=auto`. The installer names the mapping
   `dm_crypt-0`; if yours differs, the `sed` matched nothing, so edit that
   line to match.
3. The third prints a number above zero.

**Now prove it. This is the step the whole ADR rests on:**

```bash
sudo reboot
```

Do not touch the console. Within two minutes, `ssh <you>@10.0.99.40` from
a Hicks workstation must answer. If the box sits at the passphrase prompt instead,
type the passphrase, and read *If something goes wrong* before going further.
A box that needs the console after every reboot is ADR-0054's rejected
option, arrived at by accident.

The repository, as you, after logging in again so the docker group applies:

```bash
git clone https://github.com/Gerrrt/HomeLab.git ~/code/Gerrrt/HomeLab
docker ps > /dev/null && echo docker-ok
```

Deploy from this checkout: `make render` writes into the tree it runs from.

Then the two host units `trinity` takes from `systemd/host/`:

```bash
cd ~/code/Gerrrt/HomeLab
make install-host-units PROFILE=sensitive
```

The first puts `-m conntrack --ctstate INVALID -j DROP` at the head of
`DOCKER-USER`, after this and every later start of Docker. Without it, a
container's late RST or FIN leaves with its `172.16/12` address and lands in
`morpheus`'s block log
([ADR-0153](../adr/0153-drop-conntrack-invalid-packets-in-docker-user.md)).
The install prints `DOCKER-USER`, with that rule first.

The second, `docker-.scope.d/10-homelab-no-swap.conf`, denies swap to every
container. Compose asks for that too, but a `systemctl daemon-reload` undoes
compose's setting and not this one. With no container running yet, the install
skips its check of them. Run it once the stack is up, and its last line says
that none of the running containers may swap:

```bash
./scripts/install-host-units.sh --check
```

## 5. The photo disk

Plug in the 2 TB drive and find it by size and transport, not by letter:

```bash
lsblk -d -o NAME,SIZE,TRAN,MODEL
```

It is the `usb` row at about `1.8T`. Everything below destroys what is on it,
which is a games console's storage and nothing anyone wants. Set `DISK` to
that row's device and paste the block:

```bash
DISK=/dev/sdX
sudo wipefs -a "$DISK"
sudo parted -s "$DISK" mklabel gpt mkpart immich 0% 100%
sudo install -d -m 0700 /etc/cryptsetup-keys.d
sudo dd if=/dev/urandom of=/etc/cryptsetup-keys.d/immich.key bs=512 count=1 status=none
sudo chmod 0400 /etc/cryptsetup-keys.d/immich.key
sudo cryptsetup luksFormat --type luks2 --batch-mode \
  --key-file /etc/cryptsetup-keys.d/immich.key "${DISK}1"
sudo cryptsetup luksAddKey --key-file /etc/cryptsetup-keys.d/immich.key "${DISK}1"
```

`luksAddKey` prompts for a **new** passphrase. Generate it in the password
manager and file it beside the root disk's. It is what opens the photos on
any other Linux machine, with the keyfile gone, and the day it is needed is
the day `trinity`'s SSD has died.

Then open it at every boot, format it, and mount it behind the same guard
`odin`'s data disk has:

```bash
echo "immich UUID=$(sudo blkid -s UUID -o value "${DISK}1") /etc/cryptsetup-keys.d/immich.key luks,nofail,x-systemd.device-timeout=30s" \
  | sudo tee -a /etc/crypttab
sudo systemctl daemon-reload
sudo systemctl start systemd-cryptsetup@immich.service
sudo mkfs.ext4 -L immich /dev/mapper/immich
sudo mkdir -p /srv/immich
sudo chattr +i /srv/immich
echo "/dev/mapper/immich /srv/immich ext4 defaults,nofail,x-systemd.device-timeout=30s 0 2" \
  | sudo tee -a /etc/fstab
sudo systemctl daemon-reload && sudo mount /srv/immich
sudo chown "$(id -u):$(id -g)" /srv/immich
df -h /srv/immich
```

**`chattr +i` on the empty mountpoint is the guard.** With the disk unplugged
or locked, nothing can create a directory under `/srv/immich`. Docker then
refuses to start `immich-server` where it would otherwise write the library
onto the root SSD. `nofail` keeps the box bootable, and reachable, without
the drive.

Label the drive itself "trinity — photos, encrypted". Then reboot once more,
hands off again, and `df -h /srv/immich` must show about 1.8T on
`/dev/mapper/immich`. That proves the `crypttab` and `fstab` lines together,
before any photograph depends on them.

## 6. Its own age key, and the secrets

In your own terminal on `trinity`. None of this goes into a shared session.

```bash
cd ~/code/Gerrrt/HomeLab
make secrets-init STACK=sensitive
```

That writes `trinity`'s public key into `.sops.yaml`'s `sensitive` rule, over
the placeholder, and creates `secrets/sensitive.sops.yaml` from the example.
[`secrets/sensitive.example.yaml`](../../secrets/sensitive.example.yaml) says
what each key is for. The values:

| Key | Made with | Also kept in the password manager |
| --- | --- | --- |
| `STEPCA_PASSWORD` | `make gen-secret` | No. It lives in SOPS, and §7 carries it once |
| `ADGUARD_ADMIN_PASSWORD_HASH` | `make hash-password` — prompts for the password | **The password** |
| `IMMICH_DB_PASSWORD` | `make gen-secret` | No |
| `VAULTWARDEN_ADMIN_TOKEN` | the `vaultwarden hash --preset owasp` line in the stack README | **The token you typed** — the vault cannot hold its own admin token |
| `PAPERLESS_SECRET_KEY` | `make gen-secret` | No |
| `PAPERLESS_DBPASS` | `make gen-secret` | No |
| `PAPERLESS_ADMIN_PASSWORD` | `make gen-secret` | **Yes**, it is a login |
| `STIRLING_ADMIN_PASSWORD` | `make gen-secret` | **Yes**, it is a login, and a rebuild of the unbacked-up volume recreates the admin from it |
| `MQTT_HA_PASSWORD`, `MQTT_RING_PASSWORD` | `make gen-secret`, one each | No. The broker rebuilds its password file from them on every start; Home Assistant's is typed into its MQTT integration by [`connect-the-ring-alarm.md`](connect-the-ring-alarm.md) ([ADR-0104](../adr/0104-bring-the-ring-alarm-into-home-assistant-through-ring-mqtt.md)) |
| `GLANCE_MEALIE_TOKEN` | The API token of a Mealie user `glance`, made once Mealie is up, for the meal plan on Home — the clicks are beside the key in the example file ([ADR-0146](../adr/0146-let-glance-read-mealies-meal-plan-with-a-user-of-its-own.md)) | No. A new token is minted to replace it |
| `GLANCE_PROMETHEUS_TOKEN` | The estate's reader token, `INGEST_TOKEN_READER` in `secrets/observability.sops.yaml` | No. `secrets/observability.sops.yaml` holds the original |
| `HA_PROMETHEUS_AUTHORIZATION` | The same reader token, as the whole header value, `Bearer <token>`: Home Assistant's `!env_var` cannot concatenate | No. `secrets/observability.sops.yaml` holds the original |
| `WALL_HA_TOKEN` | A long-lived token of the non-admin Home Assistant user `wall`, minted in a private window while logged in as that user — the clicks are beside the key in the example file ([ADR-0119](../adr/0119-put-the-office-wall-dashboard-on-a-pi-5-on-hicks.md)) | No. A new token is minted to replace it |
| `HA_MEDIATV_MAC` | The LG TV's full wired MAC, lowercase and colon-separated, for Home Assistant's Wake-on-LAN call. Not a credential; it is here because `docs/security.md` withholds full MACs ([ADR-0097](../adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md)) | No |
| `GLANCE_MINIFLUX_FEVER_KEY` | The MD5 of `glance:<fever password>`, once Miniflux is up and its user `glance` exists — the steps are beside the key in the example file ([ADR-0098](../adr/0098-add-glance-as-the-operators-start-page-beside-homepage.md)) | The Fever password and the `glance` login, both generated |
| `GLANCE_TSP_SHEET_ID`, `GLANCE_GOOGLE_API_KEY` | The link-shared, values-only sheet of TSP and 529 prices and a Google API key restricted to the Sheets API, for the TSP and 529 widgets on Markets — the steps are beside them in the example file | The key is in the operator's Google Cloud project; the sheet in their Drive |
| `GLANCE_GITHUB_TOKEN` | A fine-grained GitHub token with no permissions, for the Maintenance page's releases list and Glance card; it lifts GitHub's limit from 60 requests an hour to 5,000 | On the operator's GitHub account, where it expires |
| `GLANCE_MARKETS`, `GLANCE_BOOKMARKS`, `GLANCE_VIDEO_TABS`, `GLANCE_REDDIT_TABS`, `GLANCE_TEAMS`, `GLANCE_PODCASTS` | The operator's own lists, one line of JSON each, in the shape `secrets/sensitive.example.yaml` gives ([ADR-0100](../adr/0100-grow-glance-into-a-homelab-page-and-keep-the-operators-lists-in-sops.md)). Not credentials | No |
| `NTFY_ALERTMANAGER_TOKEN` | the pinned image's `ntfy token generate` — the command is beside the key | No. The monitoring host's `ALERTMANAGER_NTFY_TOKEN` is the other copy |
| `NTFY_ALERTMANAGER_PASSWORD_HASH` | `make gen-secret`, then `make hash-password` on it | No — the password is thrown away; this user logs in by token |
| `NTFY_PHONE_PASSWORD_HASH` | `make hash-password` | **The password** — each phone's ntfy app logs in with it |
| `NTFY_READER_TOKEN` | the pinned image's `ntfy token generate`, as for `NTFY_ALERTMANAGER_TOKEN` | No. The Mac's `~/.config/ntfy/client.yml` is the other copy |
| `NTFY_READER_PASSWORD_HASH` | `make gen-secret`, then `make hash-password` on it | No — the password is thrown away; this user logs in by token |
| `NTFY_TOPIC_ALERTS`, `_URGENT`, `_SECURITY` | The channel's word, a dash and `openssl rand -hex 6`: `alerts-…`, `urgent-…`, `security-…` — the example file says why | No. The monitoring host's receiver URLs end in the same three |
| `MINIFLUX_DBPASS` | `make gen-secret` — never typed: it is spliced into a connection string | No |
| `MINIFLUX_ADMIN_PASSWORD` | `make gen-secret` | **Yes**, it is a login |
| `LINKDING_SUPERUSER_PASSWORD` | `make gen-secret` | **Yes**, it is a login, and the only thing guarding the list ([ADR-0061](../adr/0061-add-linkding-to-the-sensitive-tier-behind-one-factor.md)) |
| `ACTUAL_SERVER_PASSWORD` | `make gen-secret` | **Yes**, it is what each Actual client logs in with. §9's `make up` claims the server with it before Actual first starts |
| `WEALTHFOLIO_SECRET_KEY` | `openssl rand -base64 32` | **Yes**, and not because anyone types it: the database is encrypted under it, so a backup of Wealthfolio is unreadable without it ([ADR-0177](../adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md) §4) |
| `WEALTHFOLIO_PASSWORD_HASH` | The Vaultwarden hash command beside the key in the example file | **The password**, which the household signs in with; the hash is all SOPS holds |

```bash
make secrets-edit STACK=sensitive
```

Then put `trinity`'s age private key on the offline copy, beside the
estate's, as [`back-up-the-age-key.md`](back-up-the-age-key.md) describes, and
check it the same way:

```bash
make secrets-verify-backup STACK=sensitive KEY=/path/to/the/copy/keys.txt
```

**Get the two files into git.** `.sops.yaml` and
`secrets/sensitive.sops.yaml` hold a public key and ciphertext, and nothing
else. The checkout on `trinity` has no push credentials, so copy both to a
checkout that does (`scp` from a Hicks workstation, whose key `trinity`
takes; `prometheus`'s it does not, §3), open a PR, and check
the rule matches:

```bash
python3 scripts/check_sops_rules.py
```

`secrets/sensitive.sops.yaml` must resolve to the `secrets/sensitive...`
rule, not to the catch-all. Once it merges, fast-forward `trinity`'s
checkout. If git refuses because the two files are already there,
`git diff origin/main -- .sops.yaml` printing nothing is the proof they are
the same bytes. Move the local copies aside, pull, and delete them.

## 7. The CA

[`build-the-tier-ca.md`](build-the-tier-ca.md), as written, across the two
hosts. The one decision it leaves open is how `STEPCA_PASSWORD` crosses to
`prometheus`: paste it into a file in memory, never into an editor.

On `prometheus`, in the **main checkout**, because that is where the tree
lives from now on:

```bash
cat > /dev/shm/stepca-pw          # paste, Enter, Ctrl-D
make tier-ca ARGS="--mint --password-file /dev/shm/stepca-pw"
shred -u /dev/shm/stepca-pw
```

Keep the `root SHA256` line it prints. Add
`certificates/tier-ca/secrets/root_ca_key` to the offline copy, as that
runbook's step 2 says. §§3–4 of that runbook (the `scp`, the `--install`, the
fingerprint comparison and the `shred`) need no secret and no `sudo`.

## 8. The names, `bifrost`, and the one pass into Skids

Take the export first, from `prometheus`:

```bash
make backup-firewall
```

**Host overrides**, as [`add-a-host-override.md`](add-a-host-override.md)
describes. One entry, host `trinity`, domain `matrix.elysium`, address
`10.0.99.40`. The other names go under *Additional Names for this Host*:

`homeassistant`, `immich`, `paperless`, `vaultwarden`, `adguard`, `home`, `ntfy`,
`miniflux`, `memos`, `recipes`, `links`, `actual`, `pdf`, `wealthfolio`,
`start`, `wall`, `kingdom`

These are exactly the `Caddyfile`'s site names and the `caddy` service's
aliases in `compose.yaml`. A later service adds its name in all three places.

**`bifrost`'s reservation, before the rule**
([ADR-0035](../adr/0035-scope-the-99-to-20-rule-to-the-hue-bridge.md) step
4).

1. Find the bridge by its MAC, not its address: *Status → DHCP Leases*, the
   `ec:b5:fa:…` row, hostname `ecb5fa…`. Skids reserves nothing else, so it
   drifts. It was at `.104` on 2026-09-09 and at `.113` on 2026-09-28, with
   `.104` held by another device.
2. *Services → DHCP Server → SKIDS*, add a static mapping: that MAC,
   **`10.0.20.20`**, below the `.100–.200` pool so no lease can ever hold it,
   hostname `bifrost`.
3. Power-cycle the bridge, or wait for its hourly renewal; Kea moves it
   either way. Confirm it is on `.20` before writing the rule.

**The pass.**

- *Firewall → Rules → WINTERFELL*: Pass, TCP.
- Source single host `10.0.99.40`, destination single host `10.0.20.20`.
- Destination ports 80 and 443. Either a port alias holding both, or two
  rows. On 2026-09-28 it was two rows.
- Description "Home Assistant to the Hue bridge (ADR-0035)".
- Drag it **above** *Block access to Skids*, beside the two SNMP passes that
  already sit there.
- Save, then Apply.

**Then read the tripwire immediately**, from a Hicks workstation, before anything
has used the rule:

```bash
ssh admin@10.0.99.1 'pfctl -vsr' | grep -A2 -E 'Home Assistant to the Hue|Block access to Skids'
```

1. The pass must print on `igc0.99`, and before the Winterfell *Block access
   to Skids*.
2. [#223](https://github.com/Gerrrt/HomeLab/issues/223)'s tripwire counter
   on Skids must stay `0` after Home Assistant has paired in §10. The return
   traffic rides state, and a non-zero count means it does not.
3. `make check-firewall` still passes. The claims file states postures, not
   rule bodies, so the rule itself is recorded in `network.md`.

## 9. Bring it up, and prove what `make validate` cannot

On `trinity`:

```bash
cd ~/code/Gerrrt/HomeLab
make up STACK=sensitive
make ps STACK=sensitive
make check-container-health STACK=sensitive
```

All twenty-four services must be healthy, with the `ml` profile on as `.env.example` ships it.
Then the stack README's list, on the host it was written for:

- **The CA tree and ACME.** [`build-the-tier-ca.md`](build-the-tier-ca.md)
  §5, once for each of the seventeen names (the sixteen above and `trinity`): `certificate obtained` in Caddy's log,
  and `Verify return code: 0` against `certificates/tier-ca.pem`.
- **The library is on the USB disk.** `docker exec sensitive-immich-server df -h /data`
  shows the `/dev/mapper/immich` filesystem, not the root.
- **Home Assistant answers through Caddy.** `make up` ran
  `scripts/seed-ha-http.sh` before starting anything, and it printed
  `.storage/http written, trusting 172.28.99.2`. Since 2026.9 Home Assistant
  keeps its HTTP settings in its volume, and a fresh volume without them trusts
  no proxy. `scripts/seed-ha-http.sh --check` confirms it at any time. On
  2026-09-28, before the seed existed, this step needed a hand promotion; the
  stack README says why.
- **Actual was claimed before it started.** `make up` ran
  `scripts/seed-actual-password.sh` too, and on a fresh volume it printed
  `claimed with the SOPS password before first start`. After that it prints
  `already claimed, and the SOPS password logs in`. So nothing on Hicks ever
  saw Actual's "set a password" page.
  `scripts/seed-actual-password.sh --check` confirms it at any time.
- **Home Assistant keeps booting under its hardening.** It is healthy above;
  the `dhcp` integration's `CAP_NET_RAW` error is the one expected line.
- **AdGuard answers the prober and nobody else.** That is §11, step 1.
- **The limits.** Nothing to do today. After a month, re-derive them from
  `container_memory_rss` the way the stack README's 2026-11-21 pass did.

The agent, from a Hicks workstation, since `trinity` does not take
`prometheus`'s key (§0). `deploy-agent.sh` decrypts `trinity`'s agent token
only where the SOPS key is, so on Hicks export `INGEST_TOKEN` (the
`INGEST_TOKEN_TRINITY` value) and `INGEST_TOKEN_READER` from the password
manager first, as [`add-monitored-device.md`](add-monitored-device.md) says;
it refuses with that advice otherwise:

```bash
./scripts/deploy-agent.sh <you>@10.0.99.40
make install-agent-collectors AGENT=<you>@10.0.99.40 ARGS='--only patch-state'
make install-agent-collectors AGENT=<you>@10.0.99.40 ARGS='--only prune-images'
```

The first needs no privilege on `trinity`. The other two ask for your `sudo`
password there, which is why they are separate. They are named one by one
because the bare form also installs the agent `smart-state`, which writes the
same `smart-state-trinity.prom` as the sensitive profile's
`smart-state-sensitive` (§12): two timers would race on one file.
`patch-state` is what lets `RebootRequired` and the pending-update alerts see
`trinity`; the audit of 2026-11-13 found only `prune-images` installed, and
`apt-patch-state.prom` missing. Within a minute
`up{instance=~"trinity.*"}` is 1 in Prometheus.

## 10. Trust the root, then the first logins

Distribute `certificates/tier-ca.pem` as
[`build-the-tier-ca.md`](build-the-tier-ca.md) §6 says: the Mac's keychain
(*Always Trust*), which Chrome and Safari use, Firefox's own store if
it is used, and each phone. To get it onto an iPhone, rename it `.crt` and AirDrop it. On iOS, install the
profile **and then** enable it under *Settings → General → About →
Certificate Trust Settings*.

Then each service, from Hicks, and **a second factor at the first login of
every account that can carry one**. That is
[ADR-0022](../adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md)'s
floor, and recovery codes go in the password manager.

| Service | First login | Second factor |
| --- | --- | --- |
| `https://homeassistant.matrix.elysium` | Onboarding creates the owner | *Profile → Security → Multi-factor authentication* |
| `https://vaultwarden.matrix.elysium/admin` | The token from §6; invite each account; each registers at the vault | *Settings → Security → Two-step login*, per account |
| `https://paperless.matrix.elysium` | `admin` and the password from §6 | The profile's *Two-factor authentication* |
| `https://pdf.matrix.elysium` | `admin` and `STIRLING_ADMIN_PASSWORD` from §6 | The account settings' two-factor section; Stirling marks the seeded admin MFA-required |
| `https://immich.matrix.elysium` | The first sign-up is the admin | None. ADR-0022 records Immich as unable |
| `https://adguard.matrix.elysium` | The password behind §6's hash | None — likewise |
| `https://recipes.matrix.elysium` | `changeme@example.com` / `MyPassword`, Mealie's default admin: change both at once under *Profile*, then create the other account under *Admin → Users* | None. ADR-0060 records Mealie as unable |
| `https://links.matrix.elysium` | `admin` and the password from §6 | None. linkding has none, and ADR-0061 accepts that |
| `https://wealthfolio.matrix.elysium` | The password behind §6's hash. Then *Settings › General › Automatic updates* off, and no Connect sign-in, AI key, addon or custom price provider, per the stack README's Wealthfolio section | None. Wealthfolio has none short of OIDC, which waits on ADR-0022 |
| `https://actual.matrix.elysium` | *Use server* with that URL on each device, then the password from §6. No bank sync: import files | None. Actual has none short of OpenID, which ADR-0022 would have to decide |
| `https://ntfy.matrix.elysium` | User `phone` in the ntfy app on each phone, per the stack README's ntfy section; then the cutover in [`verify-the-alert-path.md`](verify-the-alert-path.md) | None. ntfy has none, and `phone` can only read alert text |
| `https://miniflux.matrix.elysium` | `admin` and the password from §6 | None. Miniflux has no TOTP, and its passkeys are not a second step ([ADR-0057](../adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md)) |
| `https://memos.matrix.elysium` | The first sign-up is the admin; then close registration at once, per the stack README's Memos section | None. [ADR-0059](../adr/0059-add-memos-to-the-sensitive-tier-for-notes-and-keep-documentation-in-docs.md) records Memos as unable |

Home Assistant's Hue integration is added **by address**, `10.0.20.20`,
pressing the bridge's button when asked. That is the first traffic §8's pass
carries. Read the tripwire again afterwards.

## 11. The forwarder

[`forward-dns-to-adguard.md`](forward-dns-to-adguard.md) from its step 1,
with **AdGuard as the only forwarder**
([ADR-0055](../adr/0055-forward-to-adguard-alone.md)): with the public resolvers
beside it, 38 of 60 blocked names leaked. From then on, AdGuard being down
means the house has no outside names, so `AdGuardNotAnswering` pages.
Step 4 takes AdGuard down to prove that page arrives. Do not silence it, and
pick ten minutes nobody needs the internet.

## 12. Backups, and the copy off the host

`make backup STACK=sensitive` copies each set to
`atropos@10.0.99.30:backups/volumes/sensitive`, so `trinity` needs a key
`oracle` accepts. On `trinity`:

```bash
ssh-keygen -t ed25519 -N '' -C "trinity backups" -f ~/.ssh/id_ed25519
cat ~/.ssh/id_ed25519.pub
```

Append that one line to `~atropos/.ssh/authorized_keys` on `oracle`. Then
accept the host key once, and take the first set:

```bash
ssh atropos@10.0.99.30 true
make backup STACK=sensitive
make backup STACK=sensitive ARGS=--list
make restore STACK=sensitive ARGS="--dry-run --from latest"
```

Both sides must be listed, and the dry run must pass. Sixteen volumes are
archived. Five are skipped by name: `immich-model-cache`, `adguard-work`,
`ntfy-data`, `stirling-pdf-configs` and `ring-mqtt-data` (`backup-volumes.sh`
gives each one's reason). Skipping `adguard-work` and `ntfy-data` is what keeps
AdGuard answering the house's DNS, and ntfy delivering, while the rest of the
stack is stopped. On
2026-09-28, 150 of 150 lookups through `morpheus` succeeded during a backup.
[`restore-the-sensitive-tier.md`](restore-the-sensitive-tier.md) §0 is the
rest of what must be true.

Then put it on its timer. This is the sensitive profile of `install-timers.sh`,
a nightly run at 04:30 whose outcome reaches the estate's staleness alerts as
`backup-sensitive`
([`schedule-maintenance.md`](schedule-maintenance.md#on-trinity-the-sensitive-profile)).

**First, the convergence prerequisites.** The same install adds
`converge-sensitive`, the hourly convergence of the tier onto `main`
([#533](https://github.com/Gerrrt/HomeLab/issues/533)), and the installer
primes it by running it once — and applying is the default. So before the
command below, import GitHub's signing key and put `HOMELAB_CONVERGE_APPLY=0`
in `/etc/default/homelab-timers`:
[`converge-the-host.md`](converge-the-host.md#on-trinity) §On trinity steps
1–3. Its steps 5 and 6 come after: watching it, then letting it act.

From this checkout:

```bash
make install-timers PROFILE=sensitive
systemctl list-timers 'homelab-*'
```

The installer does not run it, because a run stops the tier. Run it once while
you watch, then read the outcome:

```bash
sudo systemctl start homelab-backup-sensitive.service
cat /var/lib/node_exporter/textfile_collector/backup-sensitive.prom
```

`homelab_job_last_exit_code` must be `0`, and `ARGS=--list` must show the new
set on both sides.

The same install adds `backup-library`, Immich's library copied to `oracle`
nightly at 05:15
([ADR-0064](../adr/0064-copy-immichs-library-to-oracle-until-the-off-estate-copy-exists.md)).
It stops nothing, so the installer primes it. Read `backup-library.prom` the
same way, and prove the set against the database:

```bash
make backup-library ARGS=--prove
```

And `verify-backups-sensitive`, nightly at 06:30, which re-reads every set of
both kinds here and checks `oracle`'s copies against their MANIFESTs
([#856](https://github.com/Gerrrt/HomeLab/issues/856)). It stops nothing, so
the installer primes it too. `verify-backups-sensitive.prom` must read exit
code `0`.

And `smart-state-sensitive`, daily at 08:30, which reads SMART from the NVMe
as root. It needs `smartmontools` from step 4. The
installer primes it, so read what it found straight away:

```bash
cat /var/lib/node_exporter/textfile_collector/smart-state-sensitive.prom
grep -E '^homelab_smart_(devices|healthy)' /var/lib/node_exporter/textfile_collector/smart-state-trinity.prom
```

The job's exit code must be `0`, and `homelab_smart_healthy` must carry a row
for `nvme0n1`. The photo disk has none: its enclosure passes no SMART through
(`docs/hardware.md`), so `homelab_smart_devices` counts it and nothing else
is read from it. Any other disk plugged in, such as the spare WD Elements,
gets a row of its own while it is attached.

Then the kernel audit rules
([ADR-0208](../adr/0208-audit-the-key-hosts-into-loki.md)). They are installed
by hand and nothing alerts when a host lacks them, so a build that skips this
leaves `HostCredentialTouched` silent on `trinity`. Run
[`respond-to-a-security-alert.md`, *Install the audit rules*](respond-to-a-security-alert.md#install-the-audit-rules), the
`trinity` line, ending in its `--check`.

## 13. Before the first real photo, document or vault item

These four are the gate on the data, not on the containers, and each is
written in a document that already exists. The gate was passed with most of it
open: Immich's first real photographs arrived on 2026-09-28, and the stack
README's warning records it. All four are done, the last by 2026-11-21. There was a fifth, the
off-estate copy, and
[ADR-0122](../adr/0122-drop-the-household-copy.md) dropped it: ADR-0064's
copy to `oracle` is the library's only copy off the host. ADR-0022's
TOTP floor is met: Home Assistant's owner since 2026-09-28, Stirling-PDF's
admin since 2026-09-29, and Vaultwarden and Paperless-ngx by 2026-10-02.

1. **The Immich restore rehearsal.** Upstream's database-before-first-start
   order, as the stack README's Immich section describes. Done on 2026-09-28
   against the real library, and on 2026-09-29 from a library set off
   `oracle` ([`restore-the-sensitive-tier.md` § Restore Immich](restore-the-sensitive-tier.md#restore-immich)).
2. **The second recipient on the `sensitive` rule**
   ([ADR-0024](../adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md)).
   Run `make secrets-add-recipient STACK=sensitive PUBKEY=age1…`, then one
   more `make backup STACK=sensitive`, so a set exists that the second key
   opens. Done on 2026-10-03
   ([#866](https://github.com/Gerrrt/HomeLab/pull/866)); every nightly set
   since is encrypted to both.
3. **ADR-0022's decision recorded.** Either an identity provider, or the
   deferral re-accepted with reasons. Done on 2026-10-02: re-accepted, by
   [ADR-0075](../adr/0075-re-accept-the-sso-deferral-once-the-tier-holds-real-data.md).
4. **ADR-0023's *Independent* test.** The household's own credentials open
   from the other person's device, without the operator present. Done by
   2026-11-21, by ADR-0023's recommended route: the household's credentials
   live in hosted Bitwarden and this Vaultwarden keeps the operator's. The
   other person opened them from their own device, signed in to their own
   account, without the operator, and #404 closed.

## 14. Write it down

- [`hardware.md`](../hardware.md): the Compute row, and the USB drive's entry
  saying encrypted `ext4`.
- [`network.md`](../network.md): `trinity` in Winterfell's table,
  `bifrost`'s reservation, the Skids pass in force, and the Hicks pass
  counted in the named list.
- [`architecture.md`](../architecture.md) and the stack README: not "not
  built".
- `blackbox-dns.yaml`: the forwarder runbook's two targets.
- The issue: #129–#135 close by hand once §9–§11 verify (their PRs said
  `Refs`), and #404 closes on §13.

## Deploy a later service

For a service authored after this build, onto the running host. Miniflux, Memos and Mealie
([ADR-0060](../adr/0060-add-mealie-to-the-sensitive-tier-as-recipes.md),
`recipes`) arrived this way. The service's PR has already added its name in the
`Caddyfile`, in the `caddy` aliases and in §8's list. This section covers the
parts only the host and the firewall can do.

1. **The name.** In pfSense, open `trinity`'s host override and add the new
   name under *Additional Names for this Host*, as
   [`add-a-host-override.md`](add-a-host-override.md) describes. Then
   `make backup-firewall`. From Hicks, `dig +short recipes.matrix.elysium`
   must answer `10.0.99.40`.
2. **The containers.** On `trinity`:

   ```bash
   cd ~/code/Gerrrt/HomeLab
   make converge STACK=sensitive
   make check-container-health STACK=sensitive
   ```

   Once the converge timer applies, the merge is deployed on its own, after the
   four-hour [code hold](converge-the-host.md#when-code-is-held) and the quiet window,
   and this is only the way not to wait for the next run. It does not skip the
   hold; `make converge-release STACK=sensitive` does. While the timer is
   report-only this is the deploy. Either way it is `make converge`, not
   `git pull`: the same fetch,
   verified, and it runs `make up STACK=sensitive` on what it moved to
   ([`converge-the-host.md`](converge-the-host.md#on-trinity)).

   Caddy is recreated, because its aliases changed. Its log must show
   `certificate obtained` for the new name, and
   [`build-the-tier-ca.md`](build-the-tier-ca.md) §5's `openssl` check must
   say `Verify return code: 0`.
3. **The first login**, from Hicks, as the service's row in §10's table says,
   before anyone else is told the address. For Mealie, until the default admin
   is renamed and re-passworded, anyone on Hicks can log in with it.
4. **Sign-up is closed.** For Mealie:

   ```bash
   docker exec sensitive-mealie curl -s -o /dev/null -w '%{http_code}\n' \
     -H 'Content-Type: application/json' -X POST \
     http://localhost:9000/api/users/register \
     -d '{"email":"nobody@matrix.elysium","username":"nobody","fullName":"x","password":"x","passwordConfirm":"x","group":"x","household":"x"}'
   ```

   `403`. A `201` is an account someone else could have made.
5. **A backup that includes it.** Run `make backup STACK=sensitive`, then
   `ARGS=--list`. The new volume is in the set, and its sentinel is present.
   The nightly timer takes it from then on.
6. **The records.** The service's roadmap entry and the `architecture.md` row
   say *deployed* with the date, with a dated line in the changelog. The issue
   closes.

## If something goes wrong

| Symptom | Cause | Fix |
| --- | --- | --- |
| The box waits at the LUKS prompt after §4's reboot | `crypttab` lacks `tpm2-device=auto`, the initramfs lacks the TPM libraries, or PCR 7 changed between enrolment and boot | Type the passphrase. Re-run §4's three checks. If all three pass, re-enrol: `sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 "$LUKS"` |
| It asks for the passphrase after a BIOS update or a Secure Boot change | PCR 7 moved — the designed failure (ADR-0054) | Type it, then re-enrol as above |
| The box came up on `10.0.99.1xx`, not `.40` | The installer's network screen was left on DHCP | At the console: write `/etc/netplan/50-cloud-init.yaml` with `eno1` static as in §2, add `network: {config: disabled}` to `/etc/cloud/cloud.cfg.d/99-disable-network-config.cfg`, **delete** `/etc/netplan/00-installer-config.yaml` (it still says DHCP, and netplan merges both), then `sudo netplan try` and press Enter |
| `mokutil --sb-state` says disabled | §1's Secure Boot setting did not survive, or HP's code was not typed | Fix it in F10, then re-bind. A seal made with Secure Boot off unseals with it off |
| `/srv/immich` is empty after a reboot and `df` shows the root | The drive was unplugged or the `crypttab` line is wrong; `chattr` held | `systemctl status systemd-cryptsetup@immich`, fix, `sudo mount /srv/immich`. Immich refuses to start meanwhile, which is the point |
| `make render` stops with *do NOT run `make certs ARGS=--ca` here* | `certificates/tier-ca.pem` is missing | §7 is not done |
| A browser on Hicks times out on `https://*.matrix.elysium` | §3's Hicks pass is missing or below the block | Check *Firewall → Rules → HICKS* order |
| Home Assistant cannot find the bridge | The pass is below *Block access to Skids*, or `bifrost` is not on `.20` | `pfctl -vsr` as in §8; the reservation |
| `homeassistant.matrix.elysium` answers `400: Bad Request` | `.storage/http` does not trust Caddy: the volume was started by something other than `make up`, or its store was changed | `scripts/seed-ha-http.sh --check` says which. Then stop Home Assistant, run `scripts/seed-ha-http.sh --force`, and start it again |
| Caddy fails to start: *Address already in use* | Something took `172.28.99.2` (fixed since 2026-09-28 by the network's `ip_range`) | `make down STACK=sensitive`, then `make up`. If it recurs, check the `ip_range` is still in `compose.yaml` |
| The Alloy agent logs `cannot unix dial containerd` and no container metrics arrive | Docker is on the containerd image store | §4's `daemon.json`, then `make down`, restart Docker, `make up` (the images download again), and `deploy-agent.sh` again |
| The house loses outside DNS while `trinity` is fine | AdGuard stopped. Only the backup used to do that, and it no longer does | `make ps STACK=sensitive`; `AdGuardNotAnswering` pages at five minutes. The workaround is in `forward-dns-to-adguard.md` step 4 |
| `make backup` fails on the copy | `oracle`'s `authorized_keys`, or `oracle` is off | §12. The set is still on `trinity`; `ARGS=--copy-only` catches up |
