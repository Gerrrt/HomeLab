# Runbook: Restore the observability stack

**Target:** the six Docker data volumes on `prometheus` (10.0.99.20), VLAN 99
**Time:** 10 minutes for one volume; 30 for the whole set on a rebuilt host
**You will need:** a backup set (here, or its copy on `oracle`), the age private
key, and the stack stopped — the restore script stops it for you

Nothing in the house breaks when this stack is down, and that is exactly what
makes it easy to lose. Metrics and logs re-accumulate, the dashboards are in
git, and the alert rules are in git, so for five of the six volumes the loss is
a hole in the record rather than a loss of function. The record is the thing
that tells you whether the incident in front of you has happened before, and it
is the one part of this repository that cannot be rebuilt from the repository.
`grafana-data` is different in kind again: it holds the users, the annotations,
the admin password and every dashboard edit made in the UI and never exported.
It is the only state here with no copy in git that matters.
`speedtest-data` is a record like the others — every result is also in
Prometheus — but a fresh one boots with the default login and with the
Prometheus integration off, so after restoring without it, redo §2's
speedtest step in [deploy-stack.md](deploy-stack.md).

> [!CAUTION]
> Restoring is destructive and its worst failure is silent. A stack brought back
> with a stale `grafana.db` shows the right dashboards over the right data and
> is wrong about who logged in, what was annotated, what is silenced and what
> the admin password is. Nothing will tell you. Read §4 before you start §2.

---

## 0. Before anything breaks

Three things must be true, and none of them is automatic.

**A current set exists.**

```bash
make backup                 # quiesce, archive, encrypt, verify
make backup ARGS=--list
```

The output lands in `backups/volumes/<STAMP>/`, which is gitignored. Each
archive is age-encrypted to the two keys of `.sops.yaml`'s backup rule, the
operator's on `desktop-02` and the offline medium's, and not to
`prometheus`'s own: this host writes the sets and cannot read them
([ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)). The
manifest records which keys those were. A set is complete only when it has a
`MANIFEST`; the backup writes that last, and a set without one is the wreckage
of a failed run.

The default stops the services for the length of the copy — about ninety seconds
— because a copy of a live store is not a backup. `--hot` skips the stop and
records `mode hot` in the manifest, and everything below treats such a set as
unproven, because it is.

**It lives somewhere other than the machine that made it.** A set on
`prometheus` protects against a bad upgrade and a mistyped command. It protects
against nothing that happens to `prometheus`, so the same run copies every
complete set to `oracle` — `atropos@10.0.99.30:backups/volumes/observability`
by default, `VOL_OFFHOST` in `/etc/default/homelab-timers` to change it — and
**fails if it cannot**. A set with no copy is reported as a failed job, not a
partial success, so the weekly timer's `ScheduledJobFailed` is also the alarm
for "the sets have stopped leaving this host". The daily `verify-backups` run
checks the far side as well: `oracle` hashes every archive it holds and the
answer must match the manifest, and the manifest is pulled back and compared
byte for byte, so a copy that stops existing, or rots there, is a failed job
the next morning. `oracle` holds ciphertext only. No key that opens it is
there, or on `prometheus`, and none must ever be put on either. `KEEP` bounds both sides, and `oracle` holds one set
more whenever the newest quiesced set here has aged past it.

The copy rides on the key exchange `backup-firewall` already needed —
[`restore-the-firewall.md`](restore-the-firewall.md) §0 — so on a rebuilt host
do that again first. The sets that predate the copy, or a stretch with `oracle`
switched off, are caught up by hand, and this never stops the stack:

```bash
make backup ARGS=--copy-only
```

`make backup ARGS=--list` shows both sides. If `verify-backups` reports a set
that *differs* on `oracle`, nothing removes it for you: look at it, remove that
one directory there, and run the copy again. Two things this does not change.
Off-host is not offsite — `oracle` is on the same shelf, mains and room, and a
fire takes both; the copy beyond it is the newest set on the offsite drive,
refreshed every ninety days
([ADR-0132](../adr/0132-carry-the-offsite-copy-on-the-spare-drive.md),
[`copy-the-backups-offsite.md`](copy-the-backups-offsite.md)), and that
runbook says how to put it back here first. And `oracle`'s disk is a
2016 laptop HDD carrying 32 static reallocated sectors, recorded as a baseline
in `scripts/render-smart-baselines.sh`; `SmartDriveBadSectorsGrowing` is what
watches it, and the daily far-side hash is what reads every archive it holds.

**The backup keys are backed up.** A volume archive you cannot decrypt is a
disk you cannot read. The sets open with the operator's key on `desktop-02`
or the second on the offline medium; see
[`back-up-the-age-key.md`](back-up-the-age-key.md).

And it has been dry-run restored at least once, with the operator's key
brought as [Bring the operator's key for one run](#bring-the-operators-key-for-one-run)
says:

```bash
SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make restore ARGS="--dry-run --from latest"
```

A set that has never been decrypted is a set you are hoping about.

---

## 1. Decide which failure you have

| Symptom | Likely cause | Go to |
| --- | --- | --- |
| Grafana loads, every panel empty, nothing older than this morning | The TSDB is gone — usually `make nuke` in the wrong window | §3 |
| Grafana will not start, or starts with no users and no saved dashboards | `grafana.db` damaged, most often after an upgrade migrated it | §2, `grafana-data` |
| Everything normal, every alert silence vanished | `alertmanager-data` lost | §2, `alertmanager-data` |
| Loki answers but returns nothing older than the last restart | `loki-data` lost or partly written | §2, `loki-data` |
| Duplicate log lines flooding Loki after a restart | `alloy-data` positions lost; Alloy re-read from the top | §2, `alloy-data` |
| The host's disk is gone, or the filesystem is read-only | Hardware | §3, after rebuilding the host |
| Files under `/var/lib/docker/volumes` deleted or encrypted | Ransomware, or a mis-aimed `rm -rf` | §3, from the copy on `oracle` — **not** from a set on this host |

Run `make ps` and `docker volume ls` before anything else. A stack that looks
like it lost its data is far more often a container that failed to start than a
volume that is gone, and the first five rows above cost one volume where §3
costs six.

Check the volume name carefully. This host has carried volumes under two compose
project prefixes, and `prometheus_grafana-data` is not
`observability_grafana-data`. The backup and restore scripts derive the prefix
from the `name:` key in `compose.yaml` rather than guessing it, which is why they
refuse to run against a volume that does not exist instead of quietly creating
an empty one.

Most of this table is not an emergency. Metrics and logs refill on their own, and
restoring them costs everything collected since the backup. Restore the volume
you lost, not the set it came in.

---

## 2. Restore one volume

The sets are encrypted to the operator's key and the offline medium's, not to
`prometheus`'s own ([ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)).
First bring the operator's key for this run, as
[Bring the operator's key for one run](#bring-the-operators-key-for-one-run)
says. Every command in this section then names it with `SOPS_AGE_KEY_FILE`.

Verify first, and read what it prints:

```bash
SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make restore ARGS="--dry-run --from 20260829T064124Z --only grafana-data"
```

That decrypts the archive, reads it end to end, checks it against the manifest's
SHA-256, and prints the live volume's current size beside the archive's. Nothing
is touched. If the two sizes are wildly different, stop and work out why before
going on.

Then, without `--dry-run`:

```bash
SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make restore ARGS="--from 20260829T064124Z --only grafana-data"
```

It stops the whole stack, writes a pre-restore snapshot of the current contents
to `backups/volumes/.pre-restore-<STAMP>/`, empties the volume and extracts the
archive into it. It asks you to type the stamp first; that is deliberate, and
there is no `--yes`. It then reports the owning uid it found against the one the
service needs, and it does not silently correct a mismatch — a volume restored
byte-for-byte that its service cannot write to is a restore that failed.

It leaves the stack **stopped**. Remove the key, bring the stack up yourself
and then run §4:

```bash
shred -u /dev/shm/operator-age-key.txt
```

```bash
make up
```

---

## 3. Restore the whole set

Same, without `--only`. On a rebuilt host, do it in this order:

0. Make `sshd` key-only first, before the host holds the age key
   ([Make `sshd` key-only](#make-sshd-key-only)).
   Then [trim what the laptop does not use](#trim-what-the-laptop-does-not-use).
1. If `prometheus` is what died, or is unreachable, take the set from `oracle`
   first. No key that opens it is there; bring one for the run as
   [Bring the operator's key for one run](#bring-the-operators-key-for-one-run)
   says, or the offline medium's
   ([`back-up-the-age-key.md`](back-up-the-age-key.md)):

   `oracle` answers backup keys through its gate, which lists and reads but
   never deletes ([ADR-0204](../adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)),
   so ask it in its own verbs. They work the same from any key on `atropos`.
   List the sets, newest last:

   ```bash
   ssh atropos@10.0.99.30 homelab-backup-gate list backups/volumes/observability
   ```

   Then fetch the one you chose, file by file, replacing `<STAMP>`:

   ```bash
   STAMP=<STAMP>; mkdir -p "backups/volumes/${STAMP}" && for f in $(ssh atropos@10.0.99.30 homelab-backup-gate list backups/volumes/observability "${STAMP}"); do ssh atropos@10.0.99.30 homelab-backup-gate get backups/volumes/observability "${STAMP}/${f}" > "backups/volumes/${STAMP}/${f}" || echo "FAILED: ${f}"; done; ls -l "backups/volumes/${STAMP}"
   ```

   No line may say `FAILED`, and the directory must hold a `MANIFEST`.

2. Put back `certificates/`, which is gitignored and so is not in the
   clone. `make render` refuses without the CA, the three leaves and the
   tier's root, and its error text names `make certs ARGS=--ca`, which on a
   rebuilt host would mint a second CA that nothing trusts. Instead:
   `ca-key.pem` from the offline medium, as
   [`back-up-the-ca-key.md`](back-up-the-ca-key.md#restoring-on-a-rebuilt-host)
   says, and `ca.pem` from wherever it was distributed; then re-issue the
   `grafana`, `speedtest` and `prometheus` leaves under it with the three
   `make certs ARGS="--host …"` lines render prints; and `tier-ca.pem`, the
   sensitive tier's public root, copied from `trinity`'s checkout
   ([`build-the-tier-ca.md`](build-the-tier-ca.md)).
3. Restore the host's own age key and run `make render`, or nothing will
   start. That key opens the stack's secrets, not the backups.
4. `SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make backup ARGS="--verify-only --decrypt --set <STAMP> --local-only"`
   — the set decrypts here with the key you brought, and `oracle` is not
   asked about it.
5. `SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make restore ARGS="--from <STAMP>"`
   — volumes that do not exist yet are created rather than replaced, so a
   bare host is a valid target.
6. `shred -u /dev/shm/operator-age-key.txt`, then `make up`.

> [!CAUTION]
> On a rebuilt host, restore **before** the first `make up`, not after. Starting
> Grafana once against an empty volume writes a fresh `grafana.db` that the
> restore then discards, which is merely wasteful. Starting Prometheus once and
> then restoring an older TSDB over it interleaves two sets of blocks, which is
> not.

Every service starts offline, Grafana included. Until the plugin declaration
was removed, `GF_INSTALL_PLUGINS` made Grafana crash-loop on a host with no
internet; *What it found* below has that history.

---

## 4. Verify

```bash
# 1. Did it come back at all?
make up && make ps

# 2. prometheus-data — ask for a value the running stack could not have
#    scraped since boot: an hour before the backup stamp.
curl -sG http://localhost:9090/api/v1/query \
  --data-urlencode 'query=count(up)' \
  --data-urlencode "time=$(date -u -d '<STAMP> -1 hour' +%s)" \
  | jq '.data.result | length'          # zero means that block did not come back

# 3. grafana-data — the dashboards are provisioned from git and prove nothing;
#    under unified storage they do not even appear in the legacy dashboard
#    table. What exists only in the volume is the user table. Read it straight
#    out of the database and skip the credential entirely:
docker run --network none --rm -v observability_grafana-data:/d:ro \
  "$(./scripts/image-for.sh archiver)" cat /d/grafana.db > /tmp/g.db
python3 -c "import sqlite3;print(sqlite3.connect('/tmp/g.db').execute(
  \"select login, created from user\").fetchall())"
#    The admin's `created` must PREDATE the restore. If it is today's date,
#    grafana.db did not come back and Grafana provisioned itself a fresh one.
#    This lab has no annotations, so the annotation timestamps some runbooks
#    suggest are a vacuous check here — the user table is the one that works.

# 4. alertmanager-data — silences live in the volume, not the config.
docker exec alertmanager amtool silence query --alertmanager.url=http://localhost:9093

# 5. loki-data — query the restored window, not the last five minutes.
curl -sG http://localhost:3100/loki/api/v1/query_range \
  --data-urlencode 'query={host=~".+"}' \
  --data-urlencode "start=<one hour before the stamp, in ns>" \
  --data-urlencode "end=<the stamp, in ns>" | jq '.data.result | length'
```

Then the assertions that must **fail**. These are the ones that catch a restore
which looks perfect and did nothing.

```bash
# 6a. Prometheus must have a GAP between the backup stamp and the restart.
#     Continuous data across that window means you are looking at fresh scrapes
#     and the restore quietly no-opped.
curl -sG http://localhost:9090/api/v1/query \
  --data-urlencode 'query=count(up)' \
  --data-urlencode "time=<the stamp, plus thirty minutes>" \
  | jq '.data.result | length'          # must be zero

# 6b. Alloy WILL re-ship, and this measures how much. Restoring alloy-data puts
#     the log positions back to their offsets at the stamp, so Alloy re-reads
#     every file from there and pushes the lines again — carrying their
#     ORIGINAL timestamps, so the duplicates land inside a window that closed
#     before the restore. Count that window per host, twice, ten minutes apart.
#     A climb is expected. It is not a failed restore; it is the cost of one,
#     and it tells you how far Alloy still has to catch up.
#
#     Measured during the 2026-08-29 rehearsal: about 4,600 duplicate lines
#     inside the hour before the stamp within four minutes of start-up.
#
#     The lines that must NOT climb are the ones carrying the ORIGINAL host
#     label. Those are the restored data. If that number moves, something is
#     writing into your restored history.

# 6c. Grafana's admin password must NOT be the one in the rendered .env.
#     Grafana applies GF_SECURITY_ADMIN_PASSWORD only when it creates the admin
#     user, so if the value in .env logs you in, grafana.db did not come back
#     and Grafana provisioned itself a fresh one.
```

> [!NOTE]
> Step 6 matters more than it looks, and 6c is weaker than it looks. A restore
> that puts back *something* leaves a stack that starts, serves dashboards and
> answers queries — because the dashboards, the rules and the datasources all
> come from git and never needed the volume at all. Everything visible works.
> The only evidence a volume came back is data that predates the restore, so
> check the age of what you are looking at, not that you are looking at
> something. And 6c proves nothing if the backed-up database was created with
> the password now in `.env`: identical values make the test vacuous while
> looking like it passed — and in this lab it IS the case, so 6c currently
> proves nothing at all. Use the `created` column on the admin row from step 3
> instead: a user created before the stamp cannot have been provisioned by the
> restart, and that check does not depend on the password differing or on any
> annotation existing.

---

## 5. Afterwards

- **Take a fresh backup now.** The restored volumes are the live ones, and the
  pre-restore snapshot is the only remaining copy of what you replaced. Keep it
  deliberately or delete it deliberately; it holds the same secrets as any other
  set and lives under the same rules.
- **Prometheus ages restored blocks from their own timestamps, not from today.**
  Thirty days of retention against a twenty-day-old set is ten days of history,
  shrinking.
- **Review the silences.** Anything created after the stamp is gone, and
  anything live at the stamp is suppressing again.
- If the cause was `make nuke`, the confirmation worked and someone typed it.
  Record it in [`roadmap.md`](../roadmap.md) if the design should have made that
  harder.
- **On a rebuilt `prometheus`, put the kernel audit rules back.** They are
  installed by hand and nothing alerts when they are missing
  ([ADR-0208](../adr/0208-audit-the-key-hosts-into-loki.md)), so a rebuilt host
  loses `HostCredentialTouched` silently. Run
  [`respond-to-a-security-alert.md`, *Install the audit rules*](respond-to-a-security-alert.md#install-the-audit-rules),
  ending in its `--check`.

---

## Make `sshd` key-only

[ADR-0128](../adr/0128-give-prometheus-a-key-only-sshd-and-no-host-firewall.md):
`prometheus` holds the CA key and the age key that opens its stack's secrets
(no longer the backups,
[ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)), and
`22` answers all of Hicks and VLAN 99 until [§Fence the host](#fence-the-host)
narrows it, so this drop-in is the control on `22` until then, and the second
one after. The installer's OpenSSH takes passwords, and cloud-init's
`50-cloud-init.conf` keeps it that way.

Keep `~/.ssh/authorized_keys` to the machines you administer the host from:
Hicks's workstations, and `trinity` if you log in from there. Install any that
is missing now, from that machine, while a password still works:

```bash
ssh-copy-id <you>@10.0.99.20
```

Then prove a fresh key login from each one. Each must succeed with no password
prompt; fix that machine's key first if it does not, because the next step
takes away the password it would otherwise fall back on:

```bash
ssh -o ControlPath=none -o PreferredAuthentications=publickey -o PasswordAuthentication=no <you>@10.0.99.20 true
```

Log in with a key and keep that session open while you do the rest, so a
mistake cannot lock you out. If one does, the laptop's own keyboard in the
rack still takes a password.

```bash
sudo tee /etc/ssh/sshd_config.d/10-prometheus.conf > /dev/null <<'EOF'
# Keys only (ADR-0128, restore-the-stack.md). Sorts ahead of
# 50-cloud-init.conf, and sshd keeps the first value it reads, so these win.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
X11Forwarding no
EOF
sudo sshd -t && sudo systemctl reload ssh
sudo sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|x11forwarding) '
```

All four read `no`. Then, from Hicks, in a new terminal, prove both halves.
`ControlPath=none` makes each probe open a fresh connection instead of riding
on the session you kept open:

```bash
ssh -o ControlPath=none -o PubkeyAuthentication=no -o PreferredAuthentications=password <you>@10.0.99.20 true
```

```bash
ssh -o ControlPath=none -o PreferredAuthentications=publickey -o PasswordAuthentication=no <you>@10.0.99.20 true
```

The first must fail with `Permission denied (publickey)`, and the second must
succeed.

---

## Fence the host

[ADR-0203](../adr/0203-fence-prometheus-with-an-nftables-table-of-its-own.md):
an nftables table of its own, `inet homelab_host`, that admits each port
only from the hosts that use it. The ruleset is
`systemd/host/homelab-host-firewall.nft`, and its header names each address
and why. It runs in **log mode** for a week first, refusing nothing, and
`HostFirewallRefused` fires for every packet that enforce mode would refuse.
Then **enforce mode** drops them.

Do this after [§Make `sshd` key-only](#make-sshd-key-only), from a Hicks
workstation that is in the ruleset's `admin` set (`desktop-02`, `laptop-02`).
Every command runs on `prometheus` unless the step says otherwise.

### 1. Install the files

The checkout must hold ADR-0203. Converge pulls `main` hourly, so check:

```bash
cd ~/code/Gerrrt/HomeLab
git log -1 --oneline
ls systemd/host/homelab-host-firewall.nft
```

Then install the host units. This asks for your `sudo` password. It installs
the firewall's unit and ruleset without starting them:

```bash
make install-host-units
./scripts/install-host-units.sh --check
```

The last line of the install says `installed homelab-host-firewall.service
and /etc/homelab/host-firewall.nft (inactive); not started here`. `--check`
must end with no `FAIL`. Its line for the firewall reads
`the installed host firewall matches systemd/host/ (inactive)`. Its last line
says that none of the running containers may swap.

Check that the ruleset parses in both modes. Neither command changes
anything:

```bash
sed 's/@VERDICT@/accept/' /etc/homelab/host-firewall.nft | sudo nft -c -f - && echo log-mode-parses
sed 's/@VERDICT@/drop/'   /etc/homelab/host-firewall.nft | sudo nft -c -f - && echo enforce-mode-parses
```

### 2. Start it in log mode

Log mode accepts everything, so it cannot lock you out:

```bash
cat /etc/default/homelab-host-firewall 2>/dev/null || echo "no file: MODE=log, the default"
sudo systemctl enable --now homelab-host-firewall
systemctl status homelab-host-firewall --no-pager | head -5
journalctl -u homelab-host-firewall -b --no-pager | tail -2
```

The status reads `active (exited)`, and the journal's last line is
`homelab_host loaded, MODE=log`. Then:

```bash
sudo nft list table inet homelab_host | grep -A1 'log prefix'
```

Both `log prefix` lines are followed by `accept`, not `drop`.

Then prove the logging, **from `oracle`**, which has no business with Grafana.
A phone on the trusted Wi-Fi cannot prove it: `morpheus` drops the phone
before `prometheus` sees it ([`network.md`](../network.md)).

```bash
curl -sk -o /dev/null -w '%{http_code}\n' https://10.0.99.20:3000/
```

It prints an HTTP status, not `000`, because log mode drops nothing but INVALID
packets. Within a minute the kernel on `prometheus` logs it:

```bash
journalctl -k --since "-5min" --no-pager | grep homelab-host-fw | grep 'SRC=10.0.99.30 '
```

A line `homelab-host-fw forward: ... SRC=10.0.99.30 ... DPT=3000` proves the
logging works. Within about 3 minutes `HostFirewallRefused` fires (warning) on
the wall and on ntfy, naming that address. That proves the alert works. Note
the time: this is the one firing to discount in step 3.

### 3. Leave it a week

Every `HostFirewallRefused` in that week is a packet enforce mode would drop.
For each, follow
[`respond-to-a-security-alert.md`](respond-to-a-security-alert.md#hostfirewallrefused):
an estate host on a port it uses goes into the ruleset by pull request; a
household device on Grafana goes in only if it should have it. To see the
week at once, in Grafana's Explore, Loki, over the last 7 days:

```logql
sum by (fw_chain, fw_src, fw_dport) (count_over_time({log_type="journal", transport="kernel"} |= "homelab-host-fw " | regexp `homelab-host-fw (?P<fw_chain>input|forward): .*SRC=(?P<fw_src>[0-9A-Fa-f.:]+) .*DPT=(?P<fw_dport>[0-9]+)` [7d]))
```

After a pull request changes the ruleset and converge has pulled it, load it:

```bash
cd ~/code/Gerrrt/HomeLab
make install-host-units
sudo systemctl restart homelab-host-firewall
```

Go on to step 4 once a whole week passes with no line from a host that
should be served. A quiet week counts only if step 2's line from `oracle` was
seen: without it, silence may mean the logging is broken. If it was never
proved, run that proof now. If it fails, fix it and start the week again.

### 4. Enforce, with a way back

Keep an SSH session to `prometheus` open for the whole step.

First, a timer that takes the table down in 10 minutes unless you cancel it.
If anything below shuts you out, wait 10 minutes and the host is open again.
It sets `MODE=log` too, because the unit stays enabled: with `enforce` left in
the file, the next reboot would shut you out again:

```bash
sudo systemd-run --on-active=10min --unit=homelab-host-firewall-undo /bin/sh -c 'echo MODE=log > /etc/default/homelab-host-firewall; systemctl stop homelab-host-firewall.service'
systemctl list-timers homelab-host-firewall-undo.timer --no-pager
```

Then switch the mode and reload:

```bash
echo 'MODE=enforce' | sudo tee /etc/default/homelab-host-firewall
sudo systemctl restart homelab-host-firewall
journalctl -u homelab-host-firewall -b --no-pager | tail -1
sudo nft list table inet homelab_host | grep -A1 'log prefix'
```

The journal line reads `homelab_host loaded, MODE=enforce`, and both `log
prefix` lines are now followed by `drop`.

Prove each path, each from where it starts:

1. **SSH, from `desktop-02` or `laptop-02`**, a fresh connection:
   `ssh -o ControlPath=none robo@10.0.99.20 true` succeeds.
2. **Grafana, from the same machine:** `https://10.0.99.20:3000` loads.
3. **The fence itself, from `oracle` and then from `trinity`:** neither may
   reach `sshd` or Grafana. Both ports print `refused`:

   ```bash
   for p in 22 3000; do timeout 5 bash -c "</dev/tcp/10.0.99.20/$p" 2>/dev/null && echo "$p OPEN" || echo "$p refused"; done
   ```

   `HostFirewallRefused` then fires for each address and port, as it should.
   Do not try the decoy's ports: they stay open, and a touch pages.
4. **The ingest proxy, from `trinity` and from `oracle`:**
   `curl -sk -o /dev/null -w '%{http_code}\n' https://10.0.99.20:9090/`
   prints `401`. The proxy answered and wanted a token, so the path is open.
5. **Every agent still arrives.** On `prometheus`, after 3 minutes:

   ```bash
   curl -sG localhost:9090/api/v1/query --data-urlencode 'query=time() - max by (job) (timestamp(up{job=~".+-alloy"}))' \
     | python3 -c 'import json,sys; [print(r["metric"]["job"], round(float(r["value"][1]))) for r in json.load(sys.stdin)["data"]["result"]]'
   ```

   Every job, `Saruman-alloy`, `gandalf-alloy`, `oracle-alloy` and
   `trinity-alloy` among them, shows a number under `120` seconds.
6. **`morpheus`'s syslog still arrives:** `FirewallLogsStopped` stays quiet,
   and in Explore `{host="morpheus", app="filterlog"}` has lines from the
   last minute.

If all six hold, cancel the way back:

```bash
sudo systemctl stop homelab-host-firewall-undo.timer
systemctl is-active homelab-host-firewall
```

It reads `active`. If any of them fails, remove the table at once and leave the
file in log mode, so that a reboot does not enforce again:

```bash
sudo systemctl stop homelab-host-firewall
echo 'MODE=log' | sudo tee /etc/default/homelab-host-firewall
sudo systemctl stop homelab-host-firewall-undo.timer
```

Read the `homelab-host-fw` lines for what was refused, fix the ruleset, and
`sudo systemctl start homelab-host-firewall` to go back to log mode before
trying again. If the timer fired instead, the same start is what is left to do.

**The way back at any time**, from the laptop's own keyboard in the rack if
SSH is shut: `sudo systemctl stop homelab-host-firewall`. That lasts until the
next boot, which loads the table again in the file's mode. To go back to log
mode: `echo 'MODE=log' | sudo tee /etc/default/homelab-host-firewall`, then
`sudo systemctl restart homelab-host-firewall`.

---

## Trim what the laptop does not use

The 2012 MacBook Pro boots with services and a driver that have no job here.
They were masked on 2026-11-23, and a rebuild does the same:

- `ModemManager`: there is no modem.
- `udisks2`: there is no removable media to mount.
- `multipathd` and its socket: there is one SATA disk and no SAN.
- `bolt`: there is no Thunderbolt device. The NIC is the USB `r8152` adapter,
  so this is safe. If a Thunderbolt adapter ever carries the network, unmask
  `bolt` first, or the adapter is never authorised.
- `b43`, with the `bcma` and `ssb` buses it loads: the BCM4331 Wi-Fi is unused,
  and `b43` has no firmware for it, so it only logs errors at boot.

```bash
sudo systemctl mask --now ModemManager.service udisks2.service multipathd.service multipathd.socket bolt.service
printf 'blacklist b43\nblacklist bcma\nblacklist ssb\n' | sudo tee /etc/modprobe.d/blacklist-b43-prometheus.conf
sudo modprobe -r b43 bcma ssb
lsmod | grep -E '^(b43|bcma|ssb) ' || echo none
```

Expect `none`, and `systemctl is-enabled` reading `masked` for each unit.
`systemctl unmask` undoes any of them.

---

## The media tier's state is a different set

`make restore` and everything above it read `backups/volumes/`, the sets of
the stack on this host. Jellyfin's, Audiobookshelf's and Navidrome's state on
`smaug` is pulled into `backups/nas/` by `make backup-nas` — one archive per service, all
from one ZFS snapshot rather than a stopped container, and copied to `oracle`
in the same run under `backups/nas` beside these sets
([ADR-0045](../adr/0045-pull-jellyfins-state-from-a-snapshot-over-ssh.md),
[ADR-0050](../adr/0050-add-audiobookshelf-to-the-media-tier-behind-a-fifth-hicks-pass.md)) —
and it is restored on `smaug`, by hand, per
[`build-the-nas.md`](build-the-nas.md) §6.3. Nothing in this runbook touches
it, and `make restore` cannot: the volumes it would write do not exist here.

## What is proven, and what is not

The whole-stack restore in §3 was performed on 2026-08-29. It is no longer a
hypothesis. The set was restored into a scratch project and the entire stack was
started on the result; §4 was run against it, including the negative assertions.

The copy on `oracle` has not been restored from. What is proven of it is what
the firewall's copy proves of itself: every archive there hashes to the
manifest's entry and the manifest is byte-identical, checked when it lands and
every morning after. A set that is byte-identical to one proven to decrypt is
proven to decrypt; the rehearsal from that side is still owed.

**What it established.**

- **The Prometheus TSDB restores and serves.** Every block was reported healthy,
  the WAL replayed in about a second, and instant queries returned series from a
  day and a week before the stamp.
- **There is a genuine gap after the stamp.** Queries at the stamp plus thirty
  minutes, one hour and three hours all returned nothing, which is the assertion
  that catches a restore that quietly did nothing. The restored stack was
  simultaneously scraping its own targets, so it was serving restored history
  and collecting new data with a clean seam between them.
- **`grafana.db` restores intact.** Compared table by table against the live
  database: users, datasources, orgs, annotations and preferences all matched,
  and the admin row's `created` was twelve days before the restore. A fresh
  provisioning would have stamped it that day.
- **Loki serves the restored store.** Label values came back, and a range query
  over an hour that closed before the stamp returned the lines in it.
- **`nflog` and `silences` come back** with their original modification times.
- **Ownership survives.** The volumes came back owned by 65534, 10001 and 472 —
  what Prometheus, Loki and Grafana need in order to write to them.

**What it found, which per-volume testing had not.**

- **Grafana would not start without internet access.** `GF_INSTALL_PLUGINS`
  made the background installer contact `grafana.com` on every start, and a
  failure there was fatal — Grafana crash-looped, even though both plugins were
  already present in the restored volume. On a host that has lost its uplink,
  which is a perfectly ordinary disaster, the restore succeeded and Grafana
  still would not come up. Neither plugin was used by any dashboard, and one of
  them was an Angular plugin this Grafana refuses to load anyway, so the
  declaration was removed rather than repaired. Grafana's own bundled apps ship
  inside the image and need no network, which is why an offline start works now
  — verified on both fresh and restored volumes.
- **Alloy replays, and now there is a number for it.** Restoring `alloy-data`
  put the log positions back to their offsets at the stamp, and Alloy re-read
  from there and re-shipped the lines with their original timestamps — about
  4,600 duplicates inside the hour before the stamp, within four minutes of
  start-up, after which the count held steady across three samples. The restored
  lines themselves never moved. Duplicates in Loki after a restore are expected
  behaviour, not a symptom.

**What is still not proven.** The rehearsal ran under a scratch project name
with an overlay, and it used `docker compose up -d` rather than `make up` —
`make up` renders config and hot-reloads, and takes no overlay. Restoring **in
place, over the live project, and then running `make up`** has still never been
done. That is a smaller gap than the one this closed, but it is not zero: it is
the difference between "the data restores and a stack runs on it" and "this
stack, on this host, comes back".

## Bring the operator's key for one run

`prometheus` holds a key that opens its own stack's secrets and nothing else.
The volume sets, the media tier's, the wiki's and the firewall and switch
exports are encrypted to two keys no host holds: the operator's, on
`desktop-02`, and the second, on the offline medium
([ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)). The
nightly verify checks them without a key. Anything that reads one, a restore,
`--prove` or the drill, needs a key brought for that run, and removed after it.

From PowerShell on `desktop-02`:

1. Send the key into memory on `prometheus`. `/dev/shm` is RAM, and
   `umask 077` makes the file readable by you alone:

   ```powershell
   Get-Content "$env:USERPROFILE\.config\sops\age\desktop-02.txt" | ssh robo@10.0.99.20 "umask 077 && tr -d '\r' > /dev/shm/operator-age-key.txt"
   ```

2. Check it arrived whole. This prints the key's public half, which must be
   the first `age1…` line of `.sops.yaml`'s backup rule:

   ```powershell
   ssh robo@10.0.99.20 "age-keygen -y /dev/shm/operator-age-key.txt"
   ```

3. Do the work in an ssh session on `prometheus`, naming the key with
   `SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt` on each command, as the
   sections above do.

4. Destroy the copy, and confirm it is gone. The second command must print
   `gone`:

   ```powershell
   ssh robo@10.0.99.20 "shred -u /dev/shm/operator-age-key.txt"
   ```

   ```powershell
   ssh robo@10.0.99.20 "test -e /dev/shm/operator-age-key.txt && echo STILL-THERE || echo gone"
   ```

A reboot of `prometheus` also clears `/dev/shm`. Never copy the key anywhere
else on the host, and never leave it there between runs: a key left on
`prometheus` undoes what ADR-0206 bought.

## The monthly restore drill

You run `make restore-drill` on `prometheus` once a month, with the operator's
key brought from `desktop-02` for that one run
([ADR-0176](../adr/0176-drill-a-restore-of-the-newest-set-every-month.md),
[ADR-0206](../adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)). It has
no timer: `prometheus` holds no key that opens the sets, so it cannot drill
them alone. The newest volume set is restored into scratch volumes named
`restore-drill_*`, read offline with the stack's own images, and removed. It
never boots the stack, stops it, or writes to a live volume.

**Run it**, from PowerShell on `desktop-02`, in this order:

1. Send the key into memory on `prometheus`. `/dev/shm` is RAM, so it never
   touches the disk, and `umask 077` makes it readable by you alone:

   ```powershell
   Get-Content "$env:USERPROFILE\.config\sops\age\desktop-02.txt" | ssh robo@10.0.99.20 "umask 077 && tr -d '\r' > /dev/shm/operator-age-key.txt"
   ```

2. Run the drill with it, then destroy the copy, whatever the drill's result:

   ```powershell
   ssh -t robo@10.0.99.20 "cd ~/code/Gerrrt/HomeLab && make restore-drill KEY=/dev/shm/operator-age-key.txt; shred -u /dev/shm/operator-age-key.txt"
   ```

3. Confirm the copy is gone. This must print `gone`:

   ```powershell
   ssh robo@10.0.99.20 "test -e /dev/shm/operator-age-key.txt && echo STILL-THERE || echo gone"
   ```

   If it prints `STILL-THERE`, run
   `ssh robo@10.0.99.20 "shred -u /dev/shm/operator-age-key.txt"` and check
   again.

If `desktop-02` is not to hand, the offline medium's key does the same job:
[`back-up-the-age-key.md`](back-up-the-age-key.md) says how to read it.

What it checks, each written to `restore-drill-checks.prom` as
`homelab_restore_drill_check{check=…}`:

| Check | Passes when |
| --- | --- |
| `set/manifest` | every archive's sha256 matches the set's `MANIFEST`, as `restore-volumes.sh` demands |
| `set/decrypts` | `backup-volumes.sh --verify-only --decrypt` passes on the set with the key brought for the run. The nightly verify cannot do this: it holds no key that opens a set |
| `host/space` | the docker volumes' filesystem has room for the archives' measured, decompressed size plus `RESTORE_DRILL_RESERVE_GB` (default 10) left free for the live stack |
| `<volume>/restored` | the archive decrypted and extracted into its scratch volume |
| `<volume>/nonempty` | files came back |
| `<volume>/predates` | no file is newer than the stamp plus an hour, so the data is the set's |
| `prometheus-data/blocks` | `promtool tsdb list` reads the TSDB and its newest block ends within three days before the stamp |
| `grafana-data/sqlite` | `grafana.db`, opened read-only by the host's Python, passes `PRAGMA quick_check`, and its oldest user was created before the stamp |
| `alertmanager-data/state` | `nflog` and `silences` are there |
| `host/cleanup` | every scratch volume was removed, checked before the result is recorded |

`RestoreDrillFailed` names a failed check as soon as it is recorded.
`RestoreDrillMissed` fires when no drill has passed in 36 days, which is the
reminder to run the next one.

**When it fails.** The drill printed a `FAIL` line for every failed check in
the window you ran it from. The scratch volumes are already gone. Then:

- `set/decrypts`: the set itself is bad, or the key brought is not one of
  its two. To see which archive fails, with the key still in `/dev/shm`:
  `SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make backup ARGS="--verify-only --decrypt --set <STAMP> --local-only"`.
  §0 says what to do about a set that will not decrypt.
- `host/space`: free room on the host, or the drill cannot run; nothing else
  is wrong.
- `set/manifest`: an archive is not the one the set was written with. Treat
  the set as tampered with or damaged, as `make verify-backups` would.
- `host/cleanup`: a scratch volume would not go. `docker volume ls --filter
  label=homelab.restore-drill=1` lists them; find what holds it and remove it.
- `prometheus-data/blocks` or `grafana-data/sqlite`: the backup is taking a
  volume that does not hold what the service needs. Restore the set into a
  scratch project by the rehearsal below and look at it before the next
  weekly backup rotates a good set away.
- *already exists*: a `restore-drill_*` volume was left by a drill that was
  killed. Look at it, `docker volume rm` it, and re-run.

Re-run it by the three steps above. `make restore-drill KEY=… ARGS="--set
<stamp>"` drills an older set as a diagnostic: it prints every check and
records nothing, so it cannot clear an alert the newest set raised. A drill
lock (`backups/volumes/.restore-drill.lock`) keeps two drills apart. A run
without `ARGS` also takes the `backups` lock, so it waits up to 30 minutes for
a backup that is running and then gives up; run it again after the backup.

**What it does not prove.** That the stack boots and serves on what came back:
the rehearsal below proved that once, on 2026-08-29, and the drill proves each
month that the data comes back and predates its set. Nor the copy on `oracle`,
or the sensitive tier's sets on `trinity`.

## Rehearsing a restore without touching the live stack

Both scripts honour `COMPOSE_PROJECT_NAME` the way compose itself does, so a set
can be restored into a scratch project and started beside the live one. Write
this overlay — `container_name` is not namespaced by project, so without it
every service collides with the running stack:

```yaml
services:
  prometheus: { container_name: rehearse-prometheus }
  alertmanager: { container_name: rehearse-alertmanager }
  loki: { container_name: rehearse-loki }
  caddy: { container_name: rehearse-ingest-proxy }
  ingest-relay: { container_name: rehearse-ingest-relay }
  snmp-exporter: { container_name: rehearse-snmp-exporter }
  blackbox-exporter: { container_name: rehearse-blackbox-exporter }
  opencanary: { container_name: rehearse-opencanary }
  speedtest-tracker: { container_name: rehearse-speedtest-tracker }
  grafana: { container_name: rehearse-grafana }
  docker-socket-proxy: { container_name: rehearse-docker-socket-proxy }
  alloy: { container_name: rehearse-alloy }
  renderer: { container_name: rehearse-renderer }
networks:
  observability:
    internal: true
```

`internal: true` is the safety argument, not a detail. Without it the rehearsal
Alertmanager sends to the real notification channels and pings the real
dead-man's-switch heartbeat, and the rehearsal snmp-exporter polls production
devices. It also means published ports do not route, so reach the services with
`docker exec` rather than from the host. Every service `up -d` starts needs a
line above; check the list against the `container_name:` lines in
`compose.yaml` before each rehearsal, because a service added since this was
written collides with its live twin.

`BIND_ADDR=127.0.0.1` in the export below is belt-and-braces on top of that. It
covers the rehearsal Grafana and speedtest-tracker. Alertmanager, Prometheus and
Loki are pinned to loopback in `compose.yaml` and ignore it (#70, #182).
`INGEST_BIND_ADDR=127.0.0.2` covers the ingest proxy, Alloy's syslog listener
and the decoy's ports. It must not be
`127.0.0.1`, where the rehearsal Prometheus and Loki already hold the same port
numbers, and it must not be left at its `10.0.99.20` default, which would put
a rehearsal proxy on the production address.

```bash
export COMPOSE_PROJECT_NAME=rehearse BIND_ADDR=127.0.0.1 INGEST_BIND_ADDR=127.0.0.2 \
  PROMETHEUS_PORT=19090 ALERTMANAGER_PORT=19093 LOKI_PORT=13100 \
  GRAFANA_PORT=13000 ALLOY_PORT=12346 SYSLOG_TLS_PORT=16514 \
  ALLOY_HOSTNAME=rehearse-alloy

SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt ./scripts/restore-volumes.sh --from <STAMP>
docker compose -f stacks/observability/compose.yaml -f rehearse.yaml up -d
# ... run section 4 against it with docker exec ...
docker compose -f stacks/observability/compose.yaml -f rehearse.yaml down --volumes
```

Bring the operator's key first, as
[Bring the operator's key for one run](#bring-the-operators-key-for-one-run)
says, and destroy it once the restore has run: without it the restore stops in
phase 1, because `prometheus`'s own key opens none of the sets.

Set `ALLOY_HOSTNAME` to something distinct. It is what lets you tell restored
log lines from ones the rehearsal stack produced, which is the whole of check 6b.

The cheap check, worth running whenever a set is written somewhere new:

```bash
SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make restore ARGS="--dry-run --from latest"
```

With the operator's key brought for the run, that proves the key decrypts
every file in the set, that each
stream survives its gzip CRC end to end, that each unpacks to a complete tar
holding the volume its filename claims, and that the set contains every
volume rather than all but one, which somebody noticed only later. It proves
nothing about whether the stack runs on the result — for that, rehearse.
