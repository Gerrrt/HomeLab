# Runbook: Run a scratch investigation on `diabolos`, then destroy it

**Target:** `diabolos`, a guest on `Saruman`, ImaginationLAN (VLAN 30), that
exists only for the length of one investigation
**Time:** about an hour to build and five minutes to destroy. The investigation
in between is yours.
**You will need:** a shell on `Saruman`, an Ubuntu Server ISO and a browser
on Hicks

**Before this:** nothing. `stacks/scratch` does not depend on `odin` being up.

This builds and destroys the guest that
[ADR-0071](../adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)
calls for: soc's shape of stack in a store that is meant to be filled with
noise and deleted. Its Wazuh is 5.0 while soc's is 4.14
([ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md)),
so where 5.0 differs, this runbook says so rather than pointing at soc's. **The build and the teardown are one runbook on purpose.** A guest
whose destruction lives in a different document is a guest that stays.

Most steps are identical to [`build-the-soc-guest.md`](build-the-soc-guest.md).
Where one is, this runbook points there rather than carrying a second copy that
drifts. What follows covers only where `diabolos` differs, and every difference
is one of three things:

- it is tagged;
- nothing on it is committed;
- nothing on it is kept.

---

## 1. Create the VM, tagged

On `Saruman`:

```bash
qm create 161 \
  --name diabolos \
  --tags disposable \
  --ostype l26 \
  --cpu host --cores 4 --sockets 1 \
  --memory 16384 --balloon 0 \
  --scsihw virtio-scsi-single \
  --scsi0 large_data:32,discard=on,iothread=1,ssd=1 \
  --scsi1 large_data:96,discard=on,iothread=1,ssd=1 \
  --net0 virtio,bridge=vmbr0 \
  --agent enabled=1 \
  --onboot 0 \
  --ide2 local:iso/ubuntu-26.04.1-live-server-amd64.iso,media=cdrom \
  --boot order='scsi0;ide2'
```

The numbers are `odin`'s, and soc's §1 explains each flag, except the root
disk: 32 GiB here, 48 on `odin`, and nothing records why. Two flags differ,
and they differ on purpose:

- **`--tags disposable` is the lifecycle.** `collect-guest-state.sh` reads it
  from `qm config 161` on its next run and reports
  `homelab_guest_disposable` along with the guest's creation time.
  `DisposableGuestOutlived` fires a fortnight from now if this guest still
  exists. Do not leave the tag off to save yourself the reminder. The reminder
  is the design.
- **`--onboot 0`.** `odin` comes back after a hypervisor reboot because a SIEM
  that stays down is a gap. This guest staying down is fine.

Check that the tag landed and that the estate can see it:

```bash
qm config 161 | grep -E '^(tags|meta):'
sudo /usr/local/bin/homelab-collect-guest-state --print | grep 'vmid="161"'
```

The first command prints `tags: disposable` and a `meta:` line with `ctime=`.
The second prints `homelab_guest_disposable{...} 1` and a
`homelab_guest_created_timestamp_seconds` line. If `ctime` is missing, the alert
cannot measure this guest's age. Say so in the case notes and destroy the guest
by hand.

## 2. Ubuntu, the data disk, Docker and the kernel setting

Follow soc's §2 to §4 with these values:

| | |
| --- | --- |
| Hostname | `diabolos` |
| Address | `10.0.30.61/24` |
| Gateway, DNS | `10.0.30.1` |
| Data disk mountpoint | `/srv/scratch-data` (`SCRATCH_DATA_DIR`), labelled `scratch-data` |

Apply the same `chattr +i` guard on the empty mountpoint. Skip soc's `id -u`
check: uid 1000 is a Wazuh 4.x need, and `render-config.sh` applies it only to
that stack, not to 5.0's. Set the same `vm.max_map_count`.

The data directories are **not** soc's. Wazuh 5.0's images run as uid and gid
`101`, and 5.0 has no `manager-tmp`. Make these three, one command each:

```zsh
sudo install -d -m 0750 -o 101 -g 101 /srv/scratch-data/indexer
```

```zsh
sudo install -d -m 0750 -o 101 -g 101 /srv/scratch-data/manager-queue
```

```zsh
sudo install -d -m 0700 -o root -g root /srv/scratch-data/velociraptor
```

Check them. This prints three lines: `101 101` twice, then `0 0`:

```zsh
stat -c '%u %g %n' /srv/scratch-data/indexer /srv/scratch-data/manager-queue /srv/scratch-data/velociraptor
```

Then make the Velociraptor config directory root's:

```zsh
sudo chown root:root ~/code/Gerrrt/HomeLab/stacks/scratch/velociraptor/etc
```

## 3. Its own age key, which is never committed

Run this on `diabolos`:

```bash
cd ~/code/Gerrrt/HomeLab
make secrets-init STACK=scratch
```

`bootstrap.sh` writes this guest's public key over
`REPLACE_WITH_SCRATCH_AGE_PUBLIC_KEY` in `.sops.yaml`. **That edit stays in this
checkout.** Do not commit it, and do not push from this guest.

There are no hashes to make: Wazuh 5.0 takes plain passwords as a Docker
secret and stores them itself on its first start. Make five passwords, one at a
time, and add one symbol from `. , _ + : @ % ^ = ~ -` to the end of each,
because `gen-secret` makes letters and digits only and 5.0 wants a symbol too:

```zsh
make gen-secret
```

Then fill in the six values: those five, and
`VELOCIRAPTOR_INITIAL_ADMIN_PASSWORD`, a sixth `make gen-secret` that needs no
symbol, since Wazuh's rule does not bind it:

```zsh
make secrets-edit STACK=scratch
```

Use **fresh values**, never `odin`'s.
[`secrets/scratch.example.yaml`](../../secrets/scratch.example.yaml) lists the
keys and 5.0's rule: 12 to 64 characters, letters, digits and those symbols
only, with an upper-case letter, a lower-case letter, a digit and a symbol. **No
`!`.** `make render` in §4 checks each one and stops on the first it would
refuse, naming the key and never the value.

Run the two checks:

```bash
git status --short
python3 scripts/check_sops_rules.py
```

- `git status` shows `.sops.yaml` modified and **no** `secrets/scratch.sops.yaml`,
  because `.gitignore` keeps it out.
- `check_sops_rules.py` passes.

**Do not back this key up.** Every other age key in this repository has a
proved off-box copy (ADR-0024). This one is meant to die with the guest.

## 4. Certificates, then up

Run these one at a time, from `~/code/Gerrrt/HomeLab`:

```zsh
make render STACK=scratch
```

```zsh
docker compose -f stacks/scratch/compose.yaml --profile certs run --rm wazuh.certs
```

```zsh
ls -l stacks/scratch/wazuh/certs
```

The listing shows eleven `.pem` files, every one `root 101` and
`-rw-r-----`: `root-ca.pem`, `admin.pem` and `admin-key.pem`, and a
certificate and key each for `wazuh.indexer`, `wazuh.manager-remoted`,
`wazuh.manager-apid` and `wazuh.dashboard`. The manager's two pairs are new in
5.0, one for the agent listener and one for the API, and it does not start
without them. **No `root-ca.key`.** The CA's key is in `stacks/scratch/wazuh/ca/`
and the mint refuses to finish if it ever lands beside the leafs.

```zsh
make up STACK=scratch
```

```zsh
make ps STACK=scratch
```

The first start is slow, as soc's §8 describes: the indexer sets up its
security index and the manager its own templates, and every service reports
`healthy` after a few minutes. Velociraptor fetches its client release, as in
soc's. There is no `chmod 0444` on `root-ca.pem` here: that is for soc's Alloy,
and this stack has no Alloy.

Container names are prefixed `scratch-`, so `docker logs scratch-wazuh-indexer`
is the first place to look.

## 5. No index template, and deliberately no retention

**Do not apply soc's template.** It is written for 4.14's `wazuh-alerts-*`
indices, and 5.0 writes findings to indices of its own, with templates it
installs itself and zero replicas already, which is what a single node wants.

Check that the cluster is green:

```zsh
docker compose -f stacks/scratch/compose.yaml exec -T wazuh.indexer curl -sk --cert /usr/share/wazuh-indexer/config/certs/admin.pem --key /usr/share/wazuh-indexer/config/certs/admin-key.pem https://localhost:9200/_cluster/health
```

It prints a line of JSON with `"status":"green"`. An empty 5.0 install already
holds about a hundred primary shards (102 when it was measured, ADR-0219),
which on this 2 GiB heap is twice the 25 per GiB that ADR-0030 holds `odin` to.
A weekend's investigation will not notice. A store kept longer would.

**Do not apply `ism-wazuh-alerts.json`.** This store has no retention policy;
teardown is the retention policy.

### Load the lab's detections

A fresh 5.0 raises only its stock rules. soc's detections are Sigma rules in
`stacks/scratch/wazuh/ruleset/`, and they go into the indexer once it is
healthy ([the stack's README](../../stacks/scratch/README.md#the-labs-detections-on-50)
has what each file is). From the repository root:

```zsh
python3 scripts/wazuh5_ruleset.py load
```

It prints a `created` line for the integration, the decoder and each of the
14 rules, an `ok` line for each of the 49 replay cases, then
`promoted 17 changes from test` and `detector homelab: created with 14 rules`,
and exits 0. A `FAIL` line names a case the indexer did not raise as expected:
the run stops before the custom space, so nothing half-tested goes live. Keep
the output for the case notes and stop there, because the investigation would
be relying on a rule that does not fire.

Run it a second time. It prints `nothing to promote` twice and
`detector homelab: already runs the 14 custom rules`.

## 6. The investigation

Open the dashboard at `https://10.0.30.61` and Velociraptor at
`https://10.0.30.61:8889` from Hicks.

- **The dashboard login** is `admin` with this guest's
  `WAZUH_INDEXER_ADMIN_PASSWORD`.
- **Wazuh agents** enrol against `10.0.30.61` with the password the manager
  generated on its first start. A 4.x agent uses 1514 and 1515 with that
  password. Print it:

  ```zsh
  docker compose -f stacks/scratch/compose.yaml exec -T wazuh.manager cat /etc/wazuh-manager/authd.pass
  ```

  A 5.0 agent connects on 1517 and enrols with a token instead, made in the
  dashboard. Either way it is this guest's, so no agent enrolled here can ever
  report to `odin`.
- **Velociraptor clients** are built from this guest's own config and pinned to
  this guest's own CA, for the same reason.
- **What it detects** is stock 5.0 and the lab's own rules loaded in step 5.
  Their findings are in the dashboard's Security Analytics, or in the
  `wazuh-findings-v5-*` indices, each named by `wazuh.rule.sigma_id`
  (`homelab-…` for the lab's).
- **The sample does not run here.** This guest is the store; the range is where
  things detonate (ADR-0014, ADR-0017).

Write the case notes somewhere that outlives the guest, starting now.

## 7. Export what the case needs

Nothing on `diabolos` survives step 8. Before destroying it, copy off whatever
the case needs, such as a Velociraptor collection export, a dashboard report or
saved searches, and put it where the case notes are. A file that only exists on
this guest after this step is gone after the next one.

## 8. Destroy it

On `Saruman`:

```bash
qm stop 161
qm destroy 161 --purge
```

`--purge` also removes the guest from backup jobs and HA. The guest, both disks,
the age key, `secrets/scratch.sops.yaml`, both CAs (Wazuh's and Velociraptor's)
and every indexed event go together. **Nothing in git changes**, and there is nothing to commit or revert.

## 9. Check it is gone

```bash
qm list | grep -w 161 || echo gone
```

On the next collector run, `homelab_guest_disposable{vmid="161"}` stops being
reported, and `DisposableGuestOutlived`, if it had fired, resolves. A
`DisposableGuestOutlived` that is still firing after this step means the guest
was not destroyed. Do not silence the alert. Destroy the guest.

If the investigation turns out not to be disposable after all, and its store
is now something to keep, **removing the tag is a decision, not a fix for a
reminder.** At that point it is a second durable SIEM, so build it the way
`odin` was built and write the ADR.
