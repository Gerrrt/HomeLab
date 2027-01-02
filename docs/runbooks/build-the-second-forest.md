# Runbook: Build the second forest, `ivalice.internal`

**Target:** `zodiark`, VMID 158 on `Saruman`, `10.0.30.58`, the only domain
controller of a forest of its own, and the forest trust between it and
`ad.matrix.elysium`
([ADR-0249](../adr/0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md),
[#2416](https://github.com/Gerrrt/HomeLab/issues/2416)).
**You will need:** the web UI of `morpheus`, root on `Saruman`, and shells on
`phoenix`, `odin` and `alexander`.

> **Not built yet.** The code is written and this page has not been followed.
> Three things in it are unproved until §7: that the trust can be made over
> Ansible's SSH logon, what Windows writes in event 4707, and the fields of a
> ticket asked for across the trust.

It is built by [`second-forest.yml`](../../ansible/second-forest.yml), which
reuses the lab domain's roles.
[`build-the-lab-domain.md`](build-the-lab-domain.md) explains what each one does.
Until §5 is done, `zodiark` is in the inventory and cannot answer, so:

- run `verify.yml` as `ansible-playbook verify.yml --limit lab_domain`;
- name the guests when you pin host keys: `scripts/lab-known-hosts.sh titan`, for
  example, after `titan` is rebuilt. Without a name it reads every guest in the
  inventory, stops at `zodiark` and keeps the old file.

The lab domain's Linux member, `ixion`, is not built yet either
([§5b](build-the-lab-domain.md#5b-the-linux-member)). If it still is not when you
reach §5, add `--limit lab_domain` to each `lab-domain.yml` below and
`--limit lab_domain:second_forest` to each `verify.yml`.

## 1. Three passwords, on `phoenix`

They must not be the lab domain's. With a password in common, one forest's hash
opens the other and no trust is needed. The playbook refuses to run if any match,
or if the weak one below is also an administrator's.

Generate the two nobody types. This replaces any earlier pair, so on a live
forest it loses the working password. Run it for a new one only:

```bash
(
  f=~/.config/proxmox/phoenix.env; umask 077
  sed -i '/^LAB_FOREST2_ADMIN_PASSWORD=/d; /^LAB_FOREST2_DSRM_PASSWORD=/d' "$f"
  printf "LAB_FOREST2_ADMIN_PASSWORD='%s'\nLAB_FOREST2_DSRM_PASSWORD='%s'\n" \
    "$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-20)"'Aa1!' \
    "$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-20)"'Aa1!' >> "$f"
)
```

The third is for the account to roast, and is meant to be crackable. Pick one a
word list would find, other than `LAB_WEAK_PASSWORD`, and long enough for
Windows' default policy (7 characters, three kinds):

```bash
(f=~/.config/proxmox/phoenix.env; umask 077; trap 'stty echo' EXIT INT TERM; printf 'weak password: '; stty -echo; read -r P; stty echo; echo; [ -n "$P" ] && { sed -i '/^LAB_FOREST2_WEAK_PASSWORD=/d' "$f"; printf "LAB_FOREST2_WEAK_PASSWORD='%s'\n" "$(printf '%s' "$P" | sed "s/'/'\\\\''/g")" >> "$f"; }; unset P)
```

The agents need `LAB_WAZUH_REGISTRATION_PASSWORD` and `LAB_WAZUH_ENROLLMENT_TOKEN`
there as well, as any rebuilt guest does
([`build-the-lab-domain.md`](build-the-lab-domain.md#run-it-from-phoenix)).

## 2. An identity and a reservation

1. On `phoenix`, make a MAC in Proxmox's range and a UUID. They go in no file of
   this repository:

   ```bash
   printf 'zodiark = { mac_address = "BC:24:11:%s", smbios_uuid = "%s" }\n' "$(openssl rand -hex 3 | tr a-f A-F | sed 's/../&:/g; s/:$//')" "$(cat /proc/sys/kernel/random/uuid)"
   ```

2. Put that line in `tofu/identities.auto.tfvars`, inside `guest_identities`,
   and escrow the file again
   ([`provision-lab-guests.md` §3](provision-lab-guests.md#3-escrow-the-passphrase-and-the-guest-identities-before-the-first-apply)).
3. On `morpheus`, *Services → DHCP Server → ImaginationLAN*, reserve
   `10.0.30.58` for that MAC. The guest boots on DHCP first, and the `base` tag
   then makes the same address static.

`phoenix` needs no new grant. `zodiark` joins the `lab-domain` pool, which has
both of its roles. If §4 or §5 is refused, see
[`provision-lab-guests.md` §2](provision-lab-guests.md#2-what-the-token-is-missing-on-saruman).

## 3. `odin` first, so that it is ready for the agents

`odin` hands the agent packages to a list of addresses, and `zodiark` is new on
it. The rules must be in place before the first trust is made. On `odin`, from
the checkout, on `main`:

```bash
make up STACK=soc
```

```bash
python3 scripts/wazuh5_ruleset.py load --container soc-wazuh-indexer
```

The second replays every case before it promotes anything. It must exit 0 and
say the detector runs 28 rules.

## 4. The guest

On `phoenix`, from the checkout:

```bash
set -a; . ~/.config/proxmox/phoenix.env; set +a; umask 077
tofu -chdir=tofu plan -target='module.guest["zodiark"]' -out=next.tfplan
```

**The plan adds one guest and changes and destroys nothing.** Anything else is a
stop. Then:

```bash
tofu -chdir=tofu apply next.tfplan && rm tofu/next.tfplan
```

As root on `Saruman`, set its boot order, after the lab domain's servers:

```bash
qm set 158 --startup order=5,up=120,down=90
```

Then add 158 to the `golem` backup job in *Datacenter → Backup*. The guest
carries the `backup` tag, so `GuestNotInBackupJob` fires an hour later if it is
not in the job
([`build-the-backup-guest.md` §8](build-the-backup-guest.md#8-the-backup-job)).

## 5. Configure it

On `phoenix`. One tag at a time, because on a new guest `--check` cannot see past
the forest that is not there yet:

```bash
set -a; . ~/.config/proxmox/phoenix.env; set +a
scripts/lab-known-hosts.sh zodiark     # the other six keep their keys
```

```bash
cd ansible
for t in base forest gpos audit sysmon soc exporter licence maq spooler roast trust; do
  ansible-playbook second-forest.yml --tags "$t" || break
done
```

```bash
ansible-playbook second-forest.yml      # again: changed=0
```

`roast` and `trust` are in the loop with their switches off, so they change
nothing. Then run the lab domain's playbook once. It has one new thing to do:
`bahamut` starts auditing writes to a trust's `trustAttributes`.

```bash
ansible-playbook lab-domain.yml --tags audit     # one change, on bahamut
ansible-playbook lab-domain.yml                  # changed=0
ansible-playbook verify.yml                      # every guest, both switches off
```

Start `carbuncle` and `siren` before the last two, as for any full run.

## 6. Watch it, and finish the record

1. In `stacks/lab/prometheus/prometheus.yaml`, uncomment `zodiark`'s target.
   Merge that, then on `alexander` run `make up STACK=lab`. `up{instance="zodiark"}`
   is 1, and `windows_eval_grace_days_remaining{instance="zodiark"}` has a value.
   That is **the second evaluation clock**: `LabWindowsEvaluationExpiring` warns
   when it is under 30 days.
2. Wazuh and Velociraptor both list `zodiark`.
3. In the same pull request, make the documents say it exists:
   - a row in `docs/network.md`'s ImaginationLAN table, in place of the bullet
     that reserves the address, and the guest counts that `check_docs.py` then asks for;
   - the *Not built yet* in `docs/architecture.md` and at the top of this page;
   - the diagram, where it is drawn as planned;
   - the lab overview dashboard and its README, which say *six* guests;
   - a building on the kingdom map
     ([*Adding a machine*](../../stacks/sensitive/README.md)). Until then the map
     names `zodiark` as not drawn.

## 7. The two switches

Each works like a weakness tag of the lab domain: on, look, off, look.

| Switch | Tag | What `present` makes | What `absent` restores |
| --- | --- | --- | --- |
| `forest_trust_state` | `trust` | a conditional forwarder on each side, then a two-way forest trust with SID filtering on | both ends of the trust, then both forwarders, removed |
| `second_forest_roast_state` | `roast` | `svc-ledger` in `ivalice.internal`, with an SPN and the weak password | the account deleted |

**On:**

```bash
ansible-playbook second-forest.yml --tags trust,roast -e forest_trust_state=present -e second_forest_roast_state=present
ansible-playbook verify.yml -e forest_trust_state=present -e second_forest_roast_state=present
```

**Off.** A plain run of `second-forest.yml` does this too:

```bash
ansible-playbook second-forest.yml --tags trust,roast
ansible-playbook verify.yml
```

`verify.yml` asks `leviathan` too. The change reaches it by replication, so
that step can wait up to ten minutes.

Wazuh must raise **homelab-100138** on `bahamut` and on `zodiark` when the trust
is made, and again when it is removed. If either is missing on the first run,
read the event itself on that DC (4706 or 4707, Security log). Correct the
decoder and its replay case to what Windows really wrote.

**If it goes wrong:**

- *Only one end has the trust.* `present` refuses to continue. Run the tag with
  the default, `absent`, then `present` again.
- *`zodiark` is off or gone, and `bahamut` still has the trust.* Each end comes
  down alone: `ansible-playbook second-forest.yml --tags trust --limit bahamut`.
- *Creating the trust is refused, although both passwords are right.* Then the
  SSH logon cannot do it (ADR-0249, *Not yet proved*). Run the tag with `absent`,
  and record the error on #2416. The fallback is to make each end on its own DC
  with a one-time password, which is a change to `roles/forest_trust`.

## 8. The exercise that finishes #2416

With both switches on, from `ragnarok`, as an ordinary user of
`ad.matrix.elysium`. Copy [`TEMPLATE.md`](../exercises/TEMPLATE.md) and write the
*Expected* column before the run.

| # | ATT&CK | What to do | What is expected |
| --- | --- | --- | --- |
| 1 | T1482 | List the trusts of `ad.matrix.elysium` over LDAP, and then `ivalice.internal`'s accounts that have an SPN | **No rule.** Reading the directory raises nothing here. Record whether Zeek on `fenrir` shows it |
| 2 | T1558.003 | Ask for a ticket for `svc-ledger` across the trust, and crack it offline | 100123 on `zodiark`, naming `svc-ledger` and the other forest's user. Nothing for the referral `bahamut` issues first. Note the encryption type: AES is expected |
| 3 | T1078.002 | Sign in to `zodiark` over SMB as `svc-ledger` | 100133 on `zodiark` |
| 4 | T1134.005 | As an administrator of `ivalice.internal`, present `bahamut` with a ticket that claims a privileged SID of `ad.matrix.elysium` | **Access refused:** SID filtering removes the claim. No rule names it. See whether `bahamut` logs event 4675 |

Steps 1 and 4 are where a gap is likely. An undetected step is a result: open an
issue for it and link it from the exercise file. If step 4 *succeeds*, switch the
trust off at once. The default did not hold, and ADR-0249 has to be looked at
again.

Afterwards:

- Switch both off and run a plain `verify.yml`.
- Step 4 needs `ivalice.internal`'s `krbtgt` key. Before the trust is next
  switched on, reset that account's password twice, or rebuild the forest (§9).
  Restoring `zodiark` from a backup is not enough: it brings back the same key.
- The pull request that adds the exercise finishes the issue.

## 9. Rebuild it when the evaluation runs out

`zodiark` cannot be rearmed, so it is replaced from a fresh template
([`build-the-lab-templates.md`](build-the-lab-templates.md)). Nothing on it is
worth keeping.

1. Take the trust down while both ends are up:
   `ansible-playbook second-forest.yml --tags trust`.
2. New Administrator and DSRM passwords, as in §1.
3. On `phoenix`: `tofu -chdir=tofu destroy -target='module.guest["zodiark"]'`.
   Read the plan. It destroys one guest.
4. On `odin`, remove the old agent, so that the new one can enrol by the same
   name:

   ```bash
   docker exec soc-wazuh-manager /var/ossec/bin/agent_control -l -j | python3 -c '
   import json, sys
   for a in json.load(sys.stdin)["data"]:
       if a.get("id") != "000" and str(a.get("name", "")).lower() == "zodiark":
           print(a["id"])' |
   while read -r id; do docker exec soc-wazuh-manager /var/ossec/bin/manage_agents -r "$id"; done
   ```

5. §4 and §5 again. The backup job keeps its place for 158.

**To remove the forest for good,** do steps 1, 3 and 4, then take 158 out of the
backup job, delete the reservation, and revert what the repository says about it.
Do not leave out step 1: a trust to a forest that no longer exists stays in
`bahamut`'s directory until something removes it.
