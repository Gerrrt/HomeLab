# Runbook: Move the SOC agents to Wazuh 5.0

**Target:** the six lab-domain guests (VMIDs 150 to 155) and `garuda`, all
reporting to `odin` (`10.0.30.60`)
**Time:** about forty minutes. Each agent stops for well under a minute while
it upgrades
**You will need:** a shell on `odin` as its first user, a shell on `phoenix`,
a shell on `garuda`, and the lab's Wazuh dashboard in a browser on Hicks
**Before this:** `odin` runs Wazuh 5.0 ([ADR-0233](../adr/0233-cut-odin-over-to-wazuh-5.md),
2026-12-25), and you no longer need to roll it back to 4.14

This carries out phase 5 of
[ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md):
the agents move from 4.14 on `1514` to 5.0 on `1517`. Until they do, the 5.0
manager does not run the Windows guests' event logs through its detections,
because 4.14 agents send Windows events in a form 5.0 no longer decodes. Keep
the time between the cutover and this page short.

**There is no way back for an agent.** A 5.0 agent cannot connect to a 4.14
manager. Rolling `odin` back after this page means reinstalling the 4.14
agent on all seven. Run it only once you are sure `odin` stays on 5.0.

What each agent needs:

- **The 5.0 package, installed over the 4.14 one.** It keeps the agent's ID,
  key and `ossec.conf`, so nothing enrols again. The address does not change,
  and the agent finds `1517` by itself.
- **The manager's CA,** which a 5.0 agent verifies the manager against. The
  package upgrade does not bring it. Without it the agent still connects, but
  verifies nothing, and every later upgrade refuses to run. It comes from
  `wazuh-agent-auth --certs-only` and an enrolment token made with
  `--no-credential`. That token holds only the manager's address and its CA's
  pin. It can't enrol anything on its own, so it isn't a secret.

`roles/soc_agents` does both on the six, and `verify.yml` checks for the CA.
`garuda` is done by hand in §4, as its runbook does its upgrades.

Every command below is one line. Run them one at a time and read each result
before the next. The pull request is not merged until §6: §1 to §5 run from
its branch, `claude/soc-agents-wazuh5-1798339443`.

---

## 1. odin: stage the 5.0 packages

```zsh
cd ~/code/Gerrrt/HomeLab && git fetch origin claude/soc-agents-wazuh5-1798339443 && git switch claude/soc-agents-wazuh5-1798339443
```

```zsh
sudo scripts/stage-agent-msis.sh
```

The last line lists `wazuh-agent-5.0.0.msi` and `wazuh-agent_5.0.0_amd64.deb`
among the four. The script refuses either one if its hash does not match the
pin.

## 2. odin: make the enrolment token

```zsh
docker exec soc-wazuh-manager /var/wazuh-manager/bin/wazuh-manager-authd --create-enrollment-token --address 10.0.30.60 --no-credential --ttl 7d --description phase-5-agents
```

The token is the one line on standard output. The lines about it (`id`,
`endpoint 10.0.30.60`, `expires`, `pin`, `credential no`) go to standard
error. Copy the token. The manager shows it only once, so if you lose it,
make another. It expires in seven days.

If the command answers `ERROR 9025`, `10.0.30.60` is not in the manager's
certificate. `stacks/soc/wazuh/certs.yml` puts it there, so the certificates
on `odin` are not the ones it describes.

## 3. phoenix: the six Windows guests

Save the token in `phoenix.env`. Paste it at the prompt:

```zsh
(f=~/.config/proxmox/phoenix.env; umask 077; printf 'token: '; read -r T; [ -n "$T" ] && { sed -i '/^LAB_WAZUH_ENROLLMENT_TOKEN=/d' "$f"; printf "LAB_WAZUH_ENROLLMENT_TOKEN='%s'\n" "$T" >> "$f"; }; unset T)
```

```zsh
cd ~/code/Gerrrt/HomeLab && git fetch origin claude/soc-agents-wazuh5-1798339443 && git switch claude/soc-agents-wazuh5-1798339443
```

```zsh
cd ansible && . ~/.venvs/ansible/bin/activate && set -a && . ~/.config/proxmox/phoenix.env && set +a
```

Preview first. Check mode reports, on each of the six, that it would install
Wazuh 5.0.0 and the manager's CA, and nothing else:

```zsh
ansible-playbook lab-domain.yml --tags soc --check --diff
```

```zsh
ansible-playbook lab-domain.yml --tags soc
```

Again. It must report `changed=0` on all six:

```zsh
ansible-playbook lab-domain.yml --tags soc
```

```zsh
ansible-playbook verify.yml
```

`verify.yml` passes on all six, including `Wazuh agent holds the manager CA`
and `no staged installer in C:\ProgramData\lab`.

If the role stops at `The agent holds the manager's CA`, the message carries
what `wazuh-agent-auth` printed. The agent was started again, still on 5.0
without its CA. Fix the cause and run the role again: it retries only the CA.

## 4. garuda: its agent by hand

The hash is `wazuh_agent_deb_sha256` in `stacks/soc/linux-agents.yaml` on the
branch, here as of 2026-12-26.

```zsh
cd "$(mktemp -d)" && curl -fsSO http://10.0.30.60:8448/wazuh-agent_5.0.0_amd64.deb
```

```zsh
echo "fd42696db8287c95f284d092d6377552d87079fdd248a22016602863d573919b  wazuh-agent_5.0.0_amd64.deb" | sha256sum -c -
```

It must print `OK`. Then install it over 4.14, keeping `ossec.conf`:

```zsh
sudo DEBIAN_FRONTEND=noninteractive dpkg --force-confold -i wazuh-agent_5.0.0_amd64.deb
```

Write the token to a file in your home directory. Paste it between the
quotes:

```zsh
printf '%s\n' 'PASTE-THE-TOKEN-HERE' > ~/agent.token
```

`wazuh-agent-auth` refuses while the agent runs:

```zsh
sudo systemctl stop wazuh-agent
```

```zsh
sudo /var/ossec/bin/wazuh-agent-auth --token-file ~/agent.token --certs-only
```

The output includes `anchor installed`. It also says that
`<agent><manager><endpoint>` isn't configured. That is expected for an agent
upgraded from 4.14: it uses `<client><server><address>` on `1517`.

```zsh
sudo systemctl start wazuh-agent && rm ~/agent.token
```

```zsh
sudo grep -i 'verification' /var/ossec/logs/ossec.log | tail -n 3
```

Read the times: lines from before `wazuh-agent-auth` ran still say
`TLS verification is DISABLED`. None after it may.

**The 5.0 agent enrols again, and needs the password to do it.** The 4.14 key
does not carry over: on 2026-12-27 `garuda`'s log said `Enrollment rejected by
the manager: invalid_request: Invalid client authentication` every 30 seconds,
after `No authentication password provided`. `build-the-analyst-workstation.md`
§12 deletes `authd.pass` once an agent has enrolled, so it has nothing to send.
Write it again from standard input. The password is
`LAB_WAZUH_REGISTRATION_PASSWORD` in `phoenix`'s
`~/.config/proxmox/phoenix.env`: paste it, press Enter, then Ctrl-D.

```zsh
sudo sh -c 'umask 027; cat > /var/ossec/etc/authd.pass && chgrp wazuh /var/ossec/etc/authd.pass'
```

```zsh
sudo systemctl restart wazuh-agent && sleep 40 && sudo tail -n 8 /var/ossec/logs/ossec.log
```

It must say `Using password specified on file` and then `Valid key received`.
The agent keeps that key, so the password goes again:

```zsh
sudo rm /var/ossec/etc/authd.pass
```

## 5. Check from the dashboard

In the Wazuh dashboard, **Agents management** > **Summary** lists seven
agents, all active and all on version 5.0.0: `bahamut`, `carbuncle`,
`garuda`, `leviathan`, `ramuh`, `siren` and `titan`.

In the lab's Grafana, `homelab_wazuh_agents{status="active"}` is 7 after the
collector's next run, every five minutes, and `WazuhAgentsNotConnected` is
quiet.

To see that the Windows logs are analysed again, sign in to one of the six
with a wrong password once, then open **Threat Hunting** for that agent over
the last fifteen minutes. The failed logon (event 4625) is there.

## 6. Merge

Read the pull request's diff, add `human-read`, and merge it. Then on `odin`:

```zsh
git switch main && git pull --ff-only
```

and on `phoenix`, from `~/code/Gerrrt/HomeLab`:

```zsh
git switch main && git pull --ff-only
```

Delete the token from `phoenix.env`. It is needed again only for an agent
without the CA, and a fresh one can be made then:

```zsh
sed -i '/^LAB_WAZUH_ENROLLMENT_TOKEN=/d' ~/.config/proxmox/phoenix.env
```

Phase 6 follows: 4.14's volumes, directories, rollback certificates and the
snapshot are removed, and `#1176` closes.
