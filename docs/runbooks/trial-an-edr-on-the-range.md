# Runbook: Trial Elastic Defend on the range

**Target:** one 30-day Elastic Defend campaign against the range's Defender-on
Windows targets `grendel` and `fafnir`, run from a self-hosted Elastic server
`garm` on `gandalf`'s routeless `vmbr1`, then a recorded verdict to keep, buy
or drop ([ADR-0246](../adr/0246-trial-elastic-defend-on-the-range-for-one-campaign.md),
[#2417](https://github.com/Gerrrt/HomeLab/issues/2417)):

| Name | VMID | Template | OS | `vmbr1` address |
| --- | --- | --- | --- | --- |
| `garm` | 106 | 901 | Ubuntu 26.04 LTS | `172.30.30.106` |

`garm` is the Elastic stack (Elasticsearch, Kibana, Fleet Server) and a local
artifact mirror. `grendel` (103) and `fafnir` (104) run the Elastic Agent with
the Defend integration; you read their alerts in Kibana from `ragnarok`, never
in Wazuh ([ADR-0215](../adr/0215-add-defender-on-windows-targets-on-gandalfs-no-egress-bridge.md)).
`garm` is the hound at Hel's gate, beside the range's other Norse names.

Commands are single lines, written for zsh; run each where its heading says.
Nothing here gives a target a route off `vmbr1`: the endpoints take their
protection artifacts from the mirror on `garm`, not the internet. `garm` itself
reaches the internet **only** during the one build window in §3, on `vmbr0`,
and is sealed back onto `vmbr1` before a single target agent enrols.

> This is a trial. Whatever §9's verdict, `grendel` and `fafnir` are always
> rolled back to Defender-on (ADR-0215's state); only on *drop* or *buy* is
> `garm` destroyed as well. Read ADR-0246 first: it fixes the verdict rule
> before the run, so the result cannot move the goalposts.

## 0. What is decided, and why

| What | Value | Why |
| --- | --- | --- |
| Server | `garm` (106, from 901) on `gandalf` | ADR-0246. One guest runs the whole single-node stack |
| Bridge | `vmbr1` in the sealed state, `vmbr0` for §3 only | No egress for the targets; `garm` needs the internet once, to install (ADR-0014) |
| Address | `172.30.30.106`, static via cloud-init, **no gateway** | An Ubuntu clone honours the cloud-init network, so unlike the Windows targets there is no in-guest step; no gateway keeps it off any route out |
| Size | 4 cores, 12 GiB, 100 GiB on `range` | An estimate: Elastic publishes no single-node minimum. §1 measures it with the other on-demand guests off |
| Power | On demand, tagged `edr`, `range`, `on-demand`; not `on_boot`, not backed up | A trial fixture, re-clonable, gone at teardown (ADR-0017) |
| Pool | None | The range uses no pool; `gandalf`'s token holds no pool grant (ADR-0116) |
| Stack | Elastic packages on the guest, **no `stacks/` entry** | A 30-day trial adds nothing to CI, the image pins or the CVE tracking (ADR-0242) |
| Targets | `grendel` (Win 11) and `fafnir` (Server 2025), Defender controlled per §6 | The exception to ADR-0215 that ADR-0246 sets, rolled back at teardown |

`garm` is declared in [`tofu/guests.tf`](../../tofu/guests.tf) as a fifth
`range_guest`, sitting on `vmbr1` through the per-guest `bridge` field that the
web target `nidhogg` (105, #2414) added to that module. `ragnarok`,
`fimbulwinter` and `gjallarhorn` stay on `vmbr0`; `garm` and `nidhogg` are the
two range guests on the range bridge.

## 1. Preflight — the five gates

**Do not start the 30-day trial until all five pass.** They are cheap and they
stop a wasted trial. Run 1–3 now; 4 and 5 come after the agents enrol (§6), and
§7 will not start the clock until every one is green.

1. **The plan creates `garm` and nothing else.** On `phoenix`, with the env
   loaded (§2):

   ```zsh
   tofu -chdir=tofu plan -target='module.range_guest["garm"]' -out=garm.tfplan
   ```

   It must **create one VM**. `module.range_guest["ragnarok"]`,
   `["fimbulwinter"]`, `["gjallarhorn"]` and `["nidhogg"]`, and every
   `module.range_target`, must not appear. `garm` reuses the module's existing
   per-guest `bridge`, so the other range guests stay as they are and none may
   show as changed. If the plan would replace 130, 131, 132, 105, 103 or 104,
   **stop**.
2. **Free the memory.** `garm` wants 12 GiB. Power off `gjallarhorn`, `nidhogg`
   (if built) and the three Linux targets (100–102) for the trial, and confirm
   `gandalf` has the room, as root in `gandalf`'s **Shell**:

   ```zsh
   free -g && qm list | awk '$3=="running"'
   ```

3. **No default route, once sealed (§5).** Proved in §5; it is gate three and
   is repeated here so the list is whole.
4. **Agents healthy, artifacts from the mirror.** Proved in §6.
5. **EICAR on Basic.** Proved in §6, before the trial turns the paid
   protections on.

## 2. The guest, from `phoenix`

1. Add `garm`'s line to `tofu/identities.auto.tfvars`, beside the other range
   guests, with the MAC the example gives it (`BC:24:11:00:00:6A`, the VMID in
   hex). No SMBIOS UUID: a trial guest carries no bought activation. Then
   escrow the file again into `TOFU_GUEST_IDENTITIES`
   ([`provision-lab-guests.md`](provision-lab-guests.md)).
2. Load the env, `phoenix.env` first:

   ```zsh
   cd ~/code/Gerrrt/HomeLab && umask 077 && set -a && . ~/.config/proxmox/phoenix.env && . ~/.config/proxmox/gandalf.env && set +a
   ```

3. Build `garm`, then move it **onto `vmbr0` for the install window** so it can
   reach Elastic's package and artifact hosts. The sealed state in `tofu/` is
   `vmbr1`; rather than edit the tree (and risk committing the override), create
   the guest as declared and move its NIC by hand.

   Apply the plan gate one (§1) already produced. It creates VM 106 on `vmbr1`
   with no DHCP, so the guest comes up with its static `172.30.30.106` and no
   route — which is why the NIC move and the lease below are both needed:

   ```zsh
   tofu -chdir=tofu apply garm.tfplan && rm tofu/garm.tfplan
   ```

   Now move the NIC to `vmbr0`, as root in `gandalf`'s **Shell**, keeping the
   same `virtio=<MAC>`:

   ```zsh
   cur=$(qm config 106 | sed -n 's/^net0: //p'); qm set 106 --net0 "$(printf '%s' "$cur" | sed 's/bridge=vmbr1/bridge=vmbr0/')"
   ```

   Change only the bridge, exactly as
   [`build-the-range-targets.md`](build-the-range-targets.md) §4 warns: a value
   without the MAC makes Proxmox mint a new one, which the next `tofu plan`
   reads as drift.

   cloud-init has already written the static `172.30.30.106`/no-gateway config
   (that is `garm`'s **sealed** `vmbr1` address, per `tofu/`), so on `vmbr0` it
   has no lease and no way to the internet. Add a temporary DHCP drop-in for the
   build window, as root in `gandalf`'s **Shell**:

   ```zsh
   qm guest exec 106 -- bash -lc "printf 'network:\n  version: 2\n  ethernets:\n    eth0:\n      dhcp4: true\n' >/etc/netplan/99-build-dhcp.yaml && chmod 600 /etc/netplan/99-build-dhcp.yaml && netplan apply"
   ```

   Then read the lease and confirm it answers, from `phoenix`:

   ```zsh
   ssh gerrrt@<garm-vmbr0-lease> 'hostnamectl --static && ip -4 addr show dev eth0 | grep inet'
   ```

   §5 removes this drop-in and restores the static/no-route config when it seals
   `garm` back onto `vmbr1`.

## 3. Install the Elastic stack, on `garm`, in the build window

All of §3 and §4 happen while `garm` is on `vmbr0`. Everything the trial needs
from the internet is pulled now; after §5 there is no route out.

1. **Check the facts ADR-0246 left open, on the live pages**, before you build
   around them: the current single-node memory guidance, whether Windows 11
   26H2 and Server 2025 are in Elastic Defend's support matrix at this version,
   the Platinum/Enterprise position, and that the offline-artifact flow is
   unchanged. Note the Elastic version you are installing; every later step
   pins to it.
2. **Install Elasticsearch, Kibana and Fleet Server** from Elastic's packages,
   following Elastic's *Install a self-managed Elastic Stack* tutorial for the
   version from step 1. Single node, on `garm`. Standing up Fleet Server itself
   needs a **service token** and the Elasticsearch CA fingerprint; generate them
   as the tutorial shows. What the **agents** enrol with is different and comes
   later: a per-policy **enrolment token** and the **Fleet Server CA**, both
   issued once the policies exist (§4) and used in §6 — do not hand agents the
   service token.
3. **Add the artifact mirror.** Install nginx on `garm` and set it up as the
   offline endpoint-artifact server from Elastic's *Configure offline endpoints
   and air-gapped environments*: download the endpoint global artifacts for your
   exact Elastic Endpoint version with the documented script, serve them under
   `downloads/endpoint`, and keep the `ETag` rewrite the doc's nginx example
   shows — without it the endpoints never refresh artifacts.
4. **Add the Fleet package registry and prebuilt rules for offline use**, per
   Elastic's air-gapped guidance: host the Elastic Package Registry image,
   point Kibana at it (`xpack.fleet.registryUrl`, `xpack.fleet.isAirGapped:
   true`), and install the prebuilt detection rules now, while there is
   internet.
5. **Stage the Windows agent installer** onto `garm` (or onto `ragnarok`), so
   §6 can deliver it to the targets over `vmbr1` with no internet.

## 4. The Defend policy, and `garm`'s firewall

Still on `vmbr0`.

1. In Kibana, add the **Elastic Defend** integration. Create two agent
   policies, `range-win11` and `range-server`. On `range-win11`, set **Register
   as antivirus = Enabled** explicitly — *not* *Sync with malware protection
   level*, which deregisters whenever malware protection is in Detect (that is
   round 1) and would let Defender wake back up mid-measurement. `range-server`
   needs no registration setting: Server has no Security Center hand-off and §6
   removes Defender there by hand.
2. On each policy's Defend integration, set the malware, ransomware, memory and
   behaviour protections to **Detect** for round 1 (§8). Leave them able to move
   to Prevent for round 2.
3. Point each policy's endpoint artifacts at the mirror on `garm`: set
   `advanced.artifacts.global.base_url` for `windows` (and `linux`/`mac`,
   harmlessly) to `garm`'s nginx URL. This is what lets the sealed targets
   update with the paid protections on.
4. **`garm`'s host firewall** (nftables), so that once it is on `vmbr1` it
   answers only the range:
   - `sshd` and Kibana (`5601`) from `ragnarok` (`172.30.30.10`) only;
   - Fleet (`8220`), Elasticsearch (`9200`) and the mirror (`80`/`443`) from
     `172.30.30.103` and `.104` only;
   - everything else dropped. It holds no estate credential and needs no estate
     reach.

## 5. Seal `garm` onto `vmbr1`

1. Move the NIC back, as root in `gandalf`'s **Shell**, keeping the MAC:

   ```zsh
   cur=$(qm config 106 | sed -n 's/^net0: //p'); qm set 106 --net0 "$(printf '%s' "$cur" | sed 's/bridge=vmbr0/bridge=vmbr1/')"
   qm config 106 | grep '^net0:'
   ```

   The line must carry the same `virtio=<MAC>` with `bridge=vmbr1`.
2. Remove the build-window DHCP drop-in and give `garm` its static `vmbr1`
   address in-guest (no DHCP on `vmbr1`, and no gateway), as root in `gandalf`'s
   **Shell**:

   ```zsh
   qm guest exec 106 -- bash -lc "rm -f /etc/netplan/99-build-dhcp.yaml; ip addr flush dev eth0; ip addr add 172.30.30.106/24 dev eth0"
   ```

   With `99-build-dhcp.yaml` gone, cloud-init's static/no-gateway config is the
   only netplan file again; confirm it survives a reboot (it sets the address
   and **no routes**, matching `tofu/`'s declared state).
3. **Gate three — no default route.** On `garm`:

   ```zsh
   qm guest exec 106 -- ip route
   ```

   No `default` line. A `tofu plan` now must show no change for `garm` (its NIC
   is back on `vmbr1` and its address matches). If a `default` route is present,
   `garm` has a way out and the trial does not start until it is gone.

## 6. Enrol the targets, and the two remaining gates

`grendel` and `fafnir` are on `vmbr1`; bring them up and revert them to `clean`
first, so the campaign starts from a known state
([`build-the-range-targets.md`](build-the-range-targets.md)).

1. **Defender, per ADR-0246's exception.** Snapshot each target `clean` if not
   already, then:
   - `grendel` (Win 11): its `range-win11` policy has **Register as antivirus =
     Enabled** (§4), so enrolling the agent puts Defender into passive/disabled
     mode through Security Center — and keeps it there in round 1's Detect mode,
     not only in Prevent. Confirm Defender is disabled before each round.
   - `fafnir` (Server 2025): Server has no Security Center hand-off, so remove
     Defender by hand, as root in `gandalf`'s **Shell**:

     ```zsh
     qm guest exec 104 -- powershell -NoProfile -Command "Uninstall-WindowsFeature Windows-Defender -Restart"
     ```

2. **Install and enrol the agent** on each target from the staged installer,
   against Fleet on `garm` (`https://172.30.30.106:8220`), with that policy's
   **enrolment token** (Fleet → the `range-win11` / `range-server` policy) and
   the **Fleet Server CA** (`--certificate-authorities`, as the CA is
   self-signed) — not the §3 service token. Run it in-guest with
   `qm guest exec`, as the targets have no other path to `garm`.
3. **Gate four — agents healthy, artifacts from the mirror.** In Kibana (from
   `ragnarok`), both agents show **Healthy**, and each endpoint's artifact
   manifest version matches what the mirror serves. A target that cannot reach
   the mirror shows a stale or empty manifest — fix the firewall or the
   `base_url` before going on.
4. **Gate five — EICAR on Basic.** Before starting the trial (still Basic
   licence, malware protection only), set malware protection to **Prevent** on
   both policies, drop the EICAR test string on each target, and confirm Elastic
   both **quarantines** it and raises an alert in Kibana. This proves the agent,
   the policy and the alert path end to end on the free tier. Then set malware
   protection back to **Detect** for round 1 (§4, §8): Detect alerts but does
   not quarantine, so the quarantine check has to run in Prevent.

## 7. Start the trial

Only once all five gates (§1, §5, §6) are green. Start the 30-day trial from
Kibana, on `ragnarok`: **Stack Management → License Management → Start trial**.

Record the start date: the behavioural, memory and ransomware protections, and
the campaign, have 30 days. Note that the trial can be started **once per major
version** on a cluster, so do not start it until you are ready to run.

## 8. The campaign — one chain, two rounds

The chain is the same eight steps on both targets. Name each step by its ATT&CK
ID and describe the activity, never the payload
([`../exercises/README.md`](../exercises/README.md)). Build loaders on
`devbox-win` and deliver them over `vmbr1` (RDP from `ragnarok`, or a share), as
the Defender runbook does.

| # | ATT&CK ID | Technique |
| --- | --- | --- |
| 1 | T1204.002 | Malicious-file execution (the loader) |
| 2 | T1059.001 | PowerShell |
| 3 | T1562.001 | Impair defences: AMSI or ETW tampering |
| 4 | T1055 | Process injection |
| 5 | T1003.001 | LSASS memory access |
| 6 | T1547.001 | Run-key persistence |
| 7 | T1053.005 | Scheduled task |
| 8 | T1021.002 | Lateral movement, `grendel` → `fafnir` (SMB) |

- **Round 1 — Detect.** Policies in Detect (§4). Run each step plainly, once per
  target. For each: did Elastic alert, how long after, and which rule.
- **Round 2 — Prevent.** Move the policies to Prevent. Run each step again, then
  retry it with your evasion changes. For each: blocked, alerted-only, or
  silent — and what the evasion changed.

Fill the sheet below (copy it into the exercise record in §10). Zeek on `fenrir`
and Suricata on `morpheus` are blind to `vmbr1` by design; record that, do not
leave it blank.

```text
| # | ATT&CK | Target  | Round   | Mode    | Result (alert/block/silent) | Delay | Rule / notes |
| - | ------ | ------- | ------- | ------- | --------------------------- | ----- | ------------ |
| 1 | T1204.002 | grendel | 1 | Detect  |                             |       |              |
| 1 | T1204.002 | grendel | 2 | Prevent |                             |       |              |
| … |        |         |         |         |                             |       |              |
```

## 9. Verdict, and teardown

Decide against ADR-0246's fixed rule: **drop** (little beyond Defender),
**keep on Basic** (telemetry and malware prevention earn the guest), or **buy**
(paid protections caught what Defender missed and the cost is acceptable — an
Enterprise quote or a cloud tier, since self-managed Platinum is closed to new
customers; a buy is a new row in `docs/roadmap.md`'s *Everything still to buy*).

**Teardown — restore the targets to ADR-0215's state on every verdict**
(*keep*, *drop* or *buy* alike):

1. Roll `grendel` and `fafnir` back to their `clean` snapshots, as root in
   `gandalf`'s **Shell**. This takes the campaign's agents off the targets and
   makes Defender the control again:

   ```zsh
   qm rollback 103 clean && qm rollback 104 clean
   ```

2. **Prove Defender is on again** on each, which is the state ADR-0215 requires:

   ```zsh
   qm guest exec 103 -- powershell -NoProfile -Command "Get-MpComputerStatus | Select-Object RealTimeProtectionEnabled"
   ```

   `fafnir`'s rollback restores the removed feature with the snapshot; confirm
   the same way.
3. **On *drop* or *buy* only — remove `garm`.** Destroy it, from `phoenix`:

   ```zsh
   tofu -chdir=tofu destroy -target='module.range_guest["garm"]'
   ```

   Then remove `garm` from `tofu/guests.tf`, its line in
   `identities.auto.tfvars`, and its planned rows in the current-state docs, in
   the same pull request as the verdict. Nothing is lost: `garm` re-clones from
   901.

**On a keep:** steps 1–2 still run (the targets go back to Defender-on); leave
`garm` in `tofu/` (drop the *planned* notes), and open a follow-up to give it a
`stacks/` home, a backup decision and a licence past the trial — none of which a
trial guest should carry. Whether the targets then keep an agent or stay
Defender-only is that follow-up's call, not left open here.

## 10. Write it down

- A new record `docs/exercises/YYYY-MM-DD-elastic-defend-trial.md` from
  [`../exercises/TEMPLATE.md`](../exercises/TEMPLATE.md), with §8's filled sheet
  and the Zeek/Suricata rows marked blind by design, plus its index row.
- The verdict as a short ADR, and a `docs/changelog.d/` entry.
- Remove [#2417](https://github.com/Gerrrt/HomeLab/issues/2417) from
  `docs/roadmap.md`; on drop or buy, the guest's current-state rows go too.
- If this runbook was followed with any step changed, add a *Ran* note saying
  what differed, the way the other range runbooks do.
