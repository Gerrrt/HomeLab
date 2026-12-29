# Handover: taking this estate over cold

**Target:** whoever is now responsible for this network and did not build it
**Time:** an hour to read, a day to verify
**You will need:** a machine on Hicks (VLAN 50) that the firewall lets through
— Grafana answers only the `Admin_Workstations` alias on `morpheus`, and the
UPS card only `desktop-02`, so use `desktop-02` or add your own machine to that
alias first — shell access to `prometheus` (10.0.99.20), and the age private
key — the last one is the item without which
none of the rest is worth starting

Every other document here assumes you already know what this estate is. This one
does not. It is written for a technical trustee or a paid MSP arriving with no
context: someone competent who has never seen this network, has no idea which of
the runbooks matters first, and needs to know what breaks on its own if nobody
touches anything.

It is an ordering of what already exists, not a replacement for any of it. Every
claim below links to the document that owns it, and that document is the
authority when the two disagree.

---

## This repository is the operator-facing one

[ADR-0011](../adr/0011-keep-the-wiki-internal.md) tiers the *household's*
documentation, each tier depending on strictly less than the one above it: a
printed break-glass card that depends on nothing, the Lemmiwinks wiki on
`oracle` that depends on the estate's own network and power, and a private
GitHub mirror of that wiki's raw Markdown that depends on the internet and a
repository grant.

**Those tiers are ADR-0011's design, and two are not in place.** The card has
not been printed, so it names nobody, and nobody holds a grant to the
private repository (Gerrrt/Lemmiwinks#391, #392). ADR-0011 calls the card
done; it is not. Until it is, the wiki is the household's only tier, and it
goes down with the estate.

None of those three is this. The wiki was built to let the family operate the
estate, and that audience cannot run pfSense and VLANs from a wiki page. **This
repository is the operator-facing one** — the configuration that actually runs,
and the reasoning behind it — and its reader is the technical second the card is
to name, or a paid MSP standing in for one. It is public, so it needs no
grant, and nothing in it requires the estate to be reachable.

So: read it here, not there. If the person in front of you is *not* technical,
the card is their document and none of this will help them.

The household's *data* recovery is a separate and newer question with its own
answer:
[ADR-0023](../adr/0023-keep-the-household-recovery-path-outside-the-estate.md)
constrains it rather than making anything highly available — nothing the
household needs in an emergency may have the estate on its only route. Its
copy outside the estate for the photographs, documents and budget was dropped
by [ADR-0122](../adr/0122-drop-the-household-copy.md): there is none, and a
loss of the house loses them. What is left of it is not built, and it falls
due on ADR-0022's triggers rather than on a date, so a successor inherits it
as a written constraint and not as a running system.

---

## What this estate is

A pfSense firewall called `morpheus` (an HP ProDesk 600 G4 Mini, rack U15) with
every segment terminating on it: six numbered VLANs plus an untagged
switch-management LAN, default deny between them, all trunked over one managed
switch called `neo`. Each host that runs services runs one compose stack from
[`stacks/`](../../stacks), and [`architecture.md`](../architecture.md#host-and-stack-mapping)
has the full table. The ones a successor meets first:

- `prometheus`, a 2012 MacBook Pro on the shelf at U10, runs
  `stacks/observability` — Prometheus, Alertmanager, Loki, Grafana,
  `snmp-exporter`, `blackbox-exporter` and a Grafana Alloy agent — and watches
  the estate two ways: Alloy agents push metrics and logs from the Linux hosts,
  and `snmp-exporter` polls the four devices that cannot run an agent
  (firewall, switch, UPS, iLO).
- `trinity` runs `stacks/sensitive`: the household's own data, photographs
  included, and AdGuard, the one DNS filter behind `morpheus`'s resolver.
- `smaug` runs `stacks/media`, the film, audiobook and music servers, and
  `oracle` runs `stacks/wiki` and holds the off-host copy of the backups.
- `Saruman` hosts the lab's guests: `alexander` runs `stacks/lab`, the lab's
  own observability, and `odin`, `fenrir`, `eden` and `garuda` run the SOC,
  the Zeek sensor, BloodHound and the analyst workstation. `gandalf` is the
  offensive range. Nothing in the lab writes to VLAN 99.

Four facts that reorder everything else:

| Fact | Consequence |
| --- | --- |
| `morpheus` routes every segment, serves DHCP on every tagged interface, and is the only resolver any DHCP scope hands out ([ADR-0010](../adr/0010-keep-the-resolver-on-the-gateway.md)) | When it is down the house has no network. Not degraded — none. DNS and gateway are deliberately one failure and never two |
| `neo` carries every VLAN | Rebooting it takes the whole house offline. Pick the window deliberately |
| Nothing in the house depends on the observability stack | It can be down for a week and the only loss is the record. See [`restore-the-stack.md`](restore-the-stack.md) |
| Hicks (VLAN 50) is the segment you administer from | Since 2026-09-02 it reaches management on an enumerated list of destinations rather than wholesale. It is not the only path in — ImaginationLAN has two host-scoped passes to the monitoring host, `10.0.99.20`. [`network.md`](../network.md#hicks--vlan-50--trusted) holds the list |

Topology and data flow: [`architecture.md`](../architecture.md). Device
inventory and what each segment may reach: [`network.md`](../network.md). Why
the split is shaped this way: [`security.md`](../security.md).

---

## Day one, in order

Work down this list. Each step is cheap, and each one tells you whether the step
below it is even meaningful.

### 1. Confirm you can decrypt

Everything else is downstream of this. On `prometheus`, from the deployment
checkout rather than a worktree — the units and the container mounts both carry
absolute paths:

```bash
ls -l ~/.config/sops/age/keys.txt
```

```bash
make render
```

`make render` decrypts the secrets and writes the runtime config. If it fails at
decryption, this host does not hold the key, and see
[§Where the secrets are](#where-the-secrets-are) before doing anything else.

### 2. Confirm the alert path still reaches *you*

This is the step most likely to be quietly false on the day you take over. Alerts
go to webhook URLs and a heartbeat ping URL that belong to whoever set them up —
an ntfy topic, a healthchecks.io account. None of it is in this repository, and
none of it changes hands automatically.

```bash
make secrets-edit
```

That opens the decrypted file in a hardened `$EDITOR` — hardened because a vim
or neovim with `undofile` set writes the plaintext into a permanent undodir that
`sops` does not shred, which is how three live SNMP communities once came to be
sitting on this host's unencrypted disk. Read every
`ALERTMANAGER_*_URL` key and `ALERTMANAGER_NTFY_TOKEN` — the external ntfy.sh
destinations as well as the webhooks — confirm you own each destination, and
re-point any you do not. Then prove the
path end to end with
[`verify-the-alert-path.md`](verify-the-alert-path.md) — including stopping
Alertmanager and watching the external check actually go red. A dead man's
switch nobody has seen trip is indistinguishable from one that does not work,
and this estate has already lived through a webhook that pointed at nothing for
the entire life of the stack.

### 3. Find out what the host is actually running

```bash
journalctl -u homelab-converge.service -n 20 --no-pager | grep homelab-deploy
```

The host fetches `main` hourly, verifies GitHub's signature, fast-forwards and
deploys itself. A docs-only merge lands within the hour; one that changes
anything a deploy runs waits four hours first (the
[code hold](converge-the-host.md#when-code-is-held)), and `DeployCodeHeld` says
so. It may also be
in report-only mode, in which case it fetches and records and applies nothing,
and every merge needs a manual `make up`. `DeployApplyDisabled` firing is what
says so. Full behaviour, and every refusal it can print, in
[`converge-the-host.md`](converge-the-host.md).

### 4. Confirm the scheduled jobs are installed and reporting

```bash
systemctl list-timers 'homelab-*'
```

```bash
make validate
```

`make validate` is the local suite, plus one check that is about *this host*:
whether the stack runs here while no `homelab-*` units are installed. It is not
all of CI: the hardened boots, the close-keyword check and
the re-fetch of vendored files run only there, and CI's lint counts a missing tool as a failure where a local run
skips it. It also pulls every stack's images, about 38 GB, so check `df -h /`
first. The
schedule covers convergence, the volume backups, the pull of the media tier's state
off `smaug`, the firewall export, the SNMP verification and the dashboard
drift check —
[`schedule-maintenance.md`](schedule-maintenance.md) has the table and the
staleness threshold on each.

### 5. Look at what is firing

Grafana on `https://10.0.99.20:3000`, from a machine in the
`Admin_Workstations` alias (see *You will need*), signed by the lab's own CA, so a browser
warns until you trust `certificates/ca.pem` — step 4 of
[`generate-certificates.md`](generate-certificates.md). Alertmanager binds to
loopback and has no login of its own: on `prometheus`, `docker exec alertmanager
amtool alert query --alertmanager.url=http://localhost:9093` lists what is
firing, and each dashboard's alert table shows the same from Prometheus.

### 6. Check the certificates and the backups

```bash
make certs ARGS=--list
```

```bash
make backup ARGS=--list
```

```bash
make backup-nas ARGS=--list
```

```bash
make backup-firewall ARGS=--list
```

An expired leaf and a misconfigured one look identical from the client side, and
a backup set is complete only when it has a `MANIFEST`.

### 7. Back up the age key to somewhere you control

Do not defer this past day one. [§Where the secrets
are](#where-the-secrets-are), then
[`back-up-the-age-key.md`](back-up-the-age-key.md).

---

## What fails soonest if nobody touches anything

Ordered by how quickly it bites, and by how loudly. The pattern worth noticing:
the loud failures are watched, and the quiet ones are the ones a successor
inherits without knowing.

| What | When | How you find out |
| --- | --- | --- |
| **Alert delivery to a destination you do not own** | Immediately, and silently | You do not. This is step 2 above, and it is the reason it is step 2 |
| **The external heartbeat watcher** — a free-tier cron-monitor on somebody else's account | Whenever that account lapses | Nothing here can tell you. A watcher on this host would fail with the thing it watches, which is why it is off-host and therefore outside anything this repository can check |
| **An offline copy of the age key stops working** | Whenever it happens | Nothing alerts. Checking a copy is optional and has no deadline ([ADR-0120](../adr/0120-drop-the-age-key-proof-deadline.md)); `make secrets-verify-backup KEY=…` checks one when you want to know ([`back-up-the-age-key.md`](back-up-the-age-key.md)) |
| **The offsite copy of the backup sets goes stale** | 90 days after the last visit that carried them | `OffsiteCopyStale`, routed to the normal alert channel. Before the first visit it is `ScheduledJobNeverRan` naming `offsite-copy` instead, which is the honest state of a copy nobody has made ([`copy-the-backups-offsite.md`](copy-the-backups-offsite.md)) |
| **The CA key backup goes unproven** | 90 days after the last proof, and immediately after a re-mint | `CaKeyBackupUnproven`, routed to the normal alert channel. The proof is a comparison of public keys against a copy on the offline medium, keyed on the key's fingerprint so a re-minted root starts at never ([`back-up-the-ca-key.md`](back-up-the-ca-key.md)) |
| **Grafana's leaf certificate** | 825 days from issue; the APC card's own certificate expires on its own clock | `TlsCertificateExpiringSoon` at 30 days, `TlsCertificateExpiryImminent` at 7 — read off the served handshake by `blackbox-exporter`, not off a file. Let it lapse and `up{job="grafana"}` goes to 0 as well |
| **The sensitive tier's certificates** on `trinity` | Two to seven days after step-ca stops answering Caddy, usually about five — every leaf there lives a week and is renewed automatically at about 56 hours left, so a leaf near renewal when the CA fails lasts only two more days ([ADR-0037](../adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)) | `TlsAcmeRenewalLate` at 48 hours left and `TlsAcmeRenewalStalled`, critical, at 36, read off the served handshake by `blackbox-exporter` for every target labelled `renewal: acme` (#718 and [#426](https://github.com/Gerrrt/HomeLab/issues/426)). Caddy renews at about 56 hours, so a healthy leaf never reaches either. The day-sized rules above leave these leaves out |
| **The UPS battery pack** | A pack was fitted 2026-08-28 and passed its self-test; packs are consumables and this one is on a biweekly test schedule | `UpsSelfTestFailed` and `UpsBatteryUnproven` key on the self-test result, which is the single honest signal this card emits — every charge, runtime and alarm value it reports was fabricated while the bay was empty. `UpsSelfTestScheduleOff` and `UpsSelfTestStale` watch the test schedule ([#249](https://github.com/Gerrrt/HomeLab/issues/249)). The card's *Last Battery Replacement* holds August 2026, the fit month: it stores a month and year only, and SNMP shows it with a filler day as `08/15/2026` |
| **Mains power to the monitoring path** | When a cut outlasts the UPS pack | The rack is on the UPS, and so is the MokerLink carrying `prometheus` and `oracle` (outlet group 3, [`hardware.md`](../hardware.md)); the laptops ride on their own cells. The path holds until the pack is empty, and `HostBatteryRuntimeLow` pages before the laptops' cells run out. Stated in [`security.md`](../security.md#threat-model) |
| **Container images going stale** | Continuously, once nobody merges | Dependabot proposes bumps and CI validates them, and convergence deploys a merge once its four-hour [code hold](converge-the-host.md#when-code-is-held) ends. An unattended estate simply stops receiving updates — nothing alerts on it |
| **The switch's HTTPS leaf certificate** | 2029-01-06 23:51 UTC, read off the switch on 2026-11-06 (issued 2026-10-05). The switch cannot renew it ([ADR-0041](../adr/0041-run-the-crs326-on-routeros-and-keep-neo-and-its-switch-lan.md)) | **Nothing pages on it, by decision.** There is no probe of the switch UI — the switch LAN is closed to VLAN 99 apart from SNMP from `prometheus` and Home Assistant's `api-ssl` ([ADR-0111](../adr/0111-read-the-switch-from-home-assistant-over-api-ssl.md)), and adding one was decided against on 2026-09-23 ([`swap-the-switch.md`](records/swap-the-switch.md)) — so no expiry rule sees this leaf. You find out when a browser on Hicks refuses `https://10.7.7.2/`. Reissue from the main checkout with `make certs ARGS="--host neo.matrix.elysium --ip 10.7.7.2 --force"`, then import it on the switch and bind `www-ssl` to it as [`swap-the-switch.md`](records/swap-the-switch.md) §1.4 does. Bind `api-ssl` to it too (`/ip/service/set api-ssl certificate=neo.matrix.elysium`) and rerun [`connect-the-switch-to-home-assistant.md`](connect-the-switch-to-home-assistant.md) §5, because Home Assistant does not verify the certificate and would not notice a lapsed one. In the diary at [`schedule-maintenance.md`](schedule-maintenance.md#what-runs-and-when) |

> [!CAUTION]
> The three entries at the top of that table are all failures of *notification*,
> and every one of them is silent from inside the estate — there is no dashboard
> on which they look wrong. If you verify nothing else on day one, verify that a
> real alert reaches a person who is still reading.

Three things belonged on this list until recently and no longer do. They are named
here because a successor reading the older issues will find them described as
outstanding and should not go looking for work that is already done. Nothing
scheduling the maintenance jobs was
[#77](https://github.com/Gerrrt/HomeLab/issues/77), closed — the timers in
[`schedule-maintenance.md`](schedule-maintenance.md) are that work. The empty UPS
bay was [#93](https://github.com/Gerrrt/HomeLab/issues/93), closed — a pack is
fitted and proven. The switch's previous SNMP community was an accepted
residual, [#84](https://github.com/Gerrrt/HomeLab/issues/84): the MokerLink
that was `neo` until 2026-11-05 would not persist a deletion from its community
table. The swap to the CRS326 ended it
([#444](https://github.com/Gerrrt/HomeLab/issues/444)) — the new switch has
no enabled v2c community, only an SNMPv3 user. RouterOS's default `public`
entry cannot be removed, so it is there and disabled.

---

## Where the secrets are

| What | Where | In git? |
| --- | --- | --- |
| The encrypted values | `secrets/*.sops.yaml`, one file per stack that has secrets (observability, sensitive, lab, soc, sensor, analyst, bloodhound and its `fimbulwinter` instance) plus `tofu` | Yes, as ciphertext. Key names are left in plaintext on purpose, so the required set is discoverable without a key |
| The public recipients | [`.sops.yaml`](../../.sops.yaml) | Yes. It can only encrypt |
| The list of every credential: where each is kept, what it grants and how it changes | [`controls/credentials.yaml`](../../controls/credentials.yaml), reviewed quarterly with [`review-the-credentials.md`](review-the-credentials.md) | Yes. It names credentials and holds none |
| **The private key** | `~/.config/sops/age/keys.txt` on `prometheus`, mode 600, plus one offline copy | **Never.** Nothing in this repository or any backup of it can recover the private half |
| **The estate CA's private key** | `certificates/ca-key.pem` on `prometheus`, mode 600, plus one offline copy on the same medium, proved with `make certs-verify-backup` ([`back-up-the-ca-key.md`](back-up-the-ca-key.md)) | **Never.** It was, once, and was purged; `certificates/` is gitignored and CI asserts it |
| **The backup sets** — the firewall export, the volume sets, the NAS set | `backups/` on `prometheus`; the same on `oracle`, hashed there every morning; and the newest of each kind on the offsite drive, which holds no key: opening it takes that drive and one of the two age keys, the second recipient's medium or the offline copy of the first ([ADR-0132](../adr/0132-carry-the-offsite-copy-on-the-spare-drive.md), [ADR-0048](../adr/0048-carry-the-estates-backup-sets-with-the-second-recipient.md), [`copy-the-backups-offsite.md`](copy-the-backups-offsite.md)) | **Never.** Ciphertext to the estate's age recipients everywhere it exists; `backups/` is gitignored and CI asserts it |

The observability file holds the Grafana admin login and renderer token, the
SNMP credentials — a community for pfSense, and an SNMPv3 user's two
passphrases for each of the APC card, the switch and the iLO — every
`ALERTMANAGER_*` URL and the ntfy token, the speedtest app key and the ingest
tokens the agents push with. The other files hold their own stacks' logins and
keys. Details in [`secrets/README.md`](../../secrets/README.md).

**What it does not hold**, and what you will therefore have to obtain from the
outgoing operator directly:

- The pfSense, switch (`neo`, the RouterOS admin), iLO and APC network-card
  **admin passwords**. None of them are in this repository in any form.
- Jellyfin's and Navidrome's admins on `smaug`, and TrueNAS's own web-UI
  admin. None is in this repository in any form — `stacks/media` has no
  secrets file by decision, and [`security.md`](../security.md) § Secrets
  says why. You do not need Jellyfin's: from a workstation on Hicks, *Forgot Password* on
  `http://10.0.40.30:8096` writes a PIN file into the container's config
  volume, the login page then takes the PIN, and the file is read from a
  TrueNAS shell:

  ```bash
  docker exec media-jellyfin sh -c 'cat /config/passwordreset*.json /config/data/passwordreset*.json 2>/dev/null'
  ```

  That flow only answers an address Jellyfin counts as local, which every
  RFC 1918 range is until its *LAN networks* setting says otherwise.
  Navidrome's is reset from the same TrueNAS shell, and prompts for the new
  password:

  ```bash
  docker exec -it media-navidrome navidrome user edit -u <name> --set-password -n
  ```

  TrueNAS's admin has no such path from here; get it from the outgoing
  operator.
- The internal CAs' private keys — there are two, and both live on
  `prometheus` with one offline copy each on the medium that holds the age
  key. `certificates/` is gitignored and host-local, so a clean clone has no
  CA at all. The estate's: [`back-up-the-ca-key.md`](back-up-the-ca-key.md)
  restores it from the copy, and `CaKeyBackupUnproven` says whether that copy
  was ever proved; failing that, reissuing is
  [`generate-certificates.md`](generate-certificates.md) step 1, and the cost
  is re-trusting the new `ca.pem` everywhere in that runbook's step 4 table.
  The sensitive tier's: its root key is cold on `prometheus` and its
  intermediate runs on `trinity`, so nothing stops until the intermediate
  needs re-minting; [`build-the-tier-ca.md`](build-the-tier-ca.md) covers
  both the rebuild and the re-root, and the re-root costs a re-trust on every
  household device.
- Access to whatever holds the alert webhooks and the heartbeat check.

### If you do not have the age key

Say so out loud before anything else. This is
[#106](https://github.com/Gerrrt/HomeLab/issues/106). Without the key every
encrypted value in this repository and its history is permanently undecryptable,
and the recovery path is re-deriving each credential from the device or service
it belongs to: the pfSense community and the three SNMPv3 users on hardware,
and every other value in the `secrets/*.sops.yaml` files — ingest tokens, alert
URLs, and each stack's own logins and keys.
[`controls/credentials.yaml`](../../controls/credentials.yaml) is the list.

Check first whether it is actually gone. The secrets may be encrypted to more
than one recipient — [ADR-0024](../adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md)
made a second one the design, and a second *copy* may exist that is not the one
you were handed. Ask the ciphertext, which needs no key to read:

```bash
./scripts/key-recipients.sh --list     # every key that can open the secrets
```

That reads the recipients out of `secrets/observability.sops.yaml` itself;
`--stack <name>` reads any other file's. The files themselves are the only list
that decides anything, and each stack's can differ. `.sops.yaml` says which keys *future*
encryptions will use, and the two can disagree — a key added there by hand
without a re-key opens nothing. Compare them if you want to know whether that
has happened:

```bash
grep -oE 'age1[a-z0-9]+' .sops.yaml    # what the repo advertises
```

If any recipient in the first list is one somebody else holds, the secrets are
recoverable and this is a phone call rather than a rotation. Since 2026-09-08
the design is that there is such a person: the **technical second** holds a
recipient of their own (the break-glass card that is to name them is not
printed yet)
([#294](https://github.com/Gerrrt/HomeLab/issues/294),
[`back-up-the-age-key.md`](back-up-the-age-key.md)). If the list has a key that
is not the one you were handed, that is theirs, and the call is to them.

**A handover is the moment to add yours.** ADR-0024 built the mechanism and
[#294](https://github.com/Gerrrt/HomeLab/issues/294) named the second holder;
a successor is a third. Generate the keypair
where *you* will keep it, and add its public half from a host that can already
decrypt — theirs, if the one you were handed is gone:

```bash
make secrets-add-recipient PUBKEY=age1...
```

That is not free — every extra recipient is another key that can leak, and
removing one later protects future values only, because the history stays
readable by it. ADR-0024 weighs both.

### If you do have it

Verify the copy, do not just look at it:

```bash
make secrets-verify-backup KEY=/path/to/the/copy
```

That command refuses to run against the live key by device and inode, blanks the
environment first, and warns if the copy sits in a git working tree or a synced
folder — because the obvious hand-typed `sops -d` equivalent passes even for a
completely unrelated keypair. Restoring onto a new host is a file copy and
nothing more; **do not run `make secrets-init` to restore**, as it generates a
new keypair whose public half matches nothing.

---

## What can be switched off, and what cannot

### Safe to stop

| Thing | What you lose |
| --- | --- |
| The whole observability stack (`make down`) | The record, and only the record. Nothing in the house depends on it, dashboards and alert rules are in git, and metrics and logs re-accumulate. `grafana-data` is the exception — users, annotations and any un-exported dashboard edit live only there |
| `stacks/lab` on `alexander` | The lab's own record: its metrics, logs and alert rules, and the ingest endpoint `odin`, `fenrir` and the lab guests push to, so their telemetry is lost while it is down. Nothing in the house depends on it |
| `stacks/media` | Film night, the audiobooks and the music, and the watch and listening positions and playlists if `/mnt/erebor/apps` goes with it. Nothing else depends on it, and [ADR-0008](../adr/0008-place-services-by-data-trust.md) already ruled the library replaceable |
| `homelab-converge.timer` | Automatic deployment. The host stays on whatever revision it is on until someone runs `make up`, which is exactly how it worked before |
| `dashboards-drift` | The daily proof that Grafana holds no uncommitted dashboard edit |
| Suricata on the terminal segments | Detection, not connectivity. It is alert-only — `Block Offenders` is off on both interfaces and stays off. [`enable-suricata.md`](enable-suricata.md) |
| `make screenshots` and the images under `docs/images/` | Nothing operational |

### Not safe to stop

| Thing | Why |
| --- | --- |
| `morpheus` | Routing, DHCP on every tagged interface, and the only resolver every client is given. Its loss cannot be worked around from the network, because the network is what it provides. [`restore-the-firewall.md`](restore-the-firewall.md) |
| `neo` | Every VLAN crosses it. A reboot is a whole-house outage, so schedule it rather than taking it |
| The external heartbeat watcher | Turning it off does not stop alerts — it stops anything noticing that alerts have stopped, which is the failure it exists for |
| `oracle` | It serves the wiki ([ADR-0011](../adr/0011-keep-the-wiki-internal.md)) and holds the only off-host copy of the firewall export. `make backup-firewall` **fails** if it cannot reach it, by design |
| The age key, and the proof that a copy of it decrypts | Above |
| The CA key's offline copy, and the proof that it is this key | Losing the key is a new root and a re-trust everywhere [`generate-certificates.md`](generate-certificates.md) §4 lists, due the next time a leaf is needed |

### Do not change without reading first

- **DHCP on the untagged LAN interface stays disabled.** Re-enabling it races the
  DHCP servers on every tagged interface and takes the house offline
  ([`network.md`](../network.md#lan)).
- **`homelab-backup-volumes.timer` has `RandomizedDelaySec=0` on purpose.** It
  quiesces the stack weekly, which stops the heartbeat for the length of the
  archive; a randomised start would make the expected gap unstateable against the
  external watcher's grace window.
- **`repeat_interval` on the heartbeat route is coupled to the external check's
  period and grace.** Change one and the other moves with it, or you get a check
  that alarms on a healthy stack — or never alarms at all.
- **Rule files reach Prometheus only on a reload.** Loki polls its rule directory
  and updates on its own, so Loki being current is not evidence that Prometheus
  is.

---

## Reading order

1. **This page**, then the [README](../../README.md) for the shape of the
   repository and `make help` for what it can do.
2. [`architecture.md`](../architecture.md) and [`network.md`](../network.md) —
   what is where, and what may reach what. `network.md`'s *Reaches* column is
   the current state; a rule count never was.
3. [`back-up-the-age-key.md`](back-up-the-age-key.md) — and do it, rather than
   reading it.
4. [`verify-the-alert-path.md`](verify-the-alert-path.md) — and prove it.
5. [`converge-the-host.md`](converge-the-host.md) and
   [`schedule-maintenance.md`](schedule-maintenance.md) — how the host deploys
   and maintains itself, and every way it refuses.
6. [`deploy-stack.md`](deploy-stack.md) and
   [`generate-certificates.md`](generate-certificates.md) — the first-deploy
   path, which is also the rebuild path.
7. [`restore-the-firewall.md`](restore-the-firewall.md) then
   [`restore-the-stack.md`](restore-the-stack.md) — in that order, because one
   of them is the house and the other is the record — and
   [`restore-the-sensitive-tier.md`](restore-the-sensitive-tier.md), because it
   is the household's own data.
8. [`security.md`](../security.md) — the threat model, and every residual accepted rather than fixed. Read these
   before concluding that something here is an oversight.
9. [`docs/adr/`](../adr) — when you want to know why, including the costs that
   were accepted knowingly. [`roadmap.md`](../roadmap.md) is the shape of
   what is outstanding, what gates it and why it is in that order; the
   tracking itself is in [Issues](https://github.com/Gerrrt/HomeLab/issues),
   and what happened, dated, is [`changelog.md`](../changelog.md).

The remaining runbooks, in [`docs/runbooks/`](../runbooks), are task-shaped
and are best read when you have the task. Know that these exist before you need
them: [`triage-a-critical-alert.md`](triage-a-critical-alert.md),
[`triage-a-warning.md`](triage-a-warning.md),
[`respond-to-a-security-alert.md`](respond-to-a-security-alert.md),
[`shut-down-on-the-ups.md`](shut-down-on-the-ups.md) and
[`patch-the-hosts.md`](patch-the-hosts.md).

---

## What this page does not cover

It does not replace the outgoing operator. Three things have no representation
in this repository at all — the device admin passwords, the account holding the
alert destinations, and the offline media: the one holding the age key's copy
and the CA key, and the one holding the second recipient and, from its first
visit onward, the newest of the backup sets — and a handover that does not
transfer those has not happened, however carefully it is documented here.
