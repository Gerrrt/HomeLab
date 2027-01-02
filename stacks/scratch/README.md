# Scratch stack

[![host: diabolos](https://img.shields.io/badge/host-diabolos-30363d?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
[![VLAN 30: ImaginationLAN](https://img.shields.io/badge/VLAN%2030-ImaginationLAN-2ea043?style=plastic)](../../docs/network.md#imaginationlan--vlan-30--lab)
![status: disposable](https://img.shields.io/badge/status-disposable-8b949e?style=plastic)
[![Wazuh](https://img.shields.io/badge/Wazuh-3595F7?style=plastic)](https://wazuh.com)
[![Velociraptor](https://img.shields.io/badge/Velociraptor-4b7b4b?style=plastic)](https://docs.velociraptor.app)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-2496ED?style=plastic&logo=docker&logoColor=white)](https://docs.docker.com/compose/)

A **disposable** sibling of [`stacks/soc`](../soc/README.md), for the investigation
that wants a store it can fill with noise, query hard and then delete:
detonating a sample, or working one question over a weekend. It runs on
`diabolos` (`10.0.30.61`, VMID 161, ImaginationLAN / VLAN 30), a guest on
`Saruman` that is **expected to be destroyed**.

**The guest does not exist most of the time.** It is built for one
investigation and torn down at the end of it.
[`run-a-scratch-investigation.md`] covers both halves, and [ADR-0071] is the
decision. Like `stacks/soc` and `stacks/sensor`, this directory was authored
before its host and is CI-validated without one.

```bash
make up STACK=scratch    # from the repository root, on diabolos
```

## The lifecycle, made visible

A throwaway that quietly stays up for four months is `odin` with worse
retention and nobody watching it ([#438]). So "disposable" is not a promise made
in this directory. It is a fact on the hypervisor, and the estate reads it:

1. The guest is created with the Proxmox tag `disposable`.
2. [`collect-guest-state.sh`](../../scripts/collect-guest-state.sh) on `Saruman`
   reports that tag and the guest's creation time from `qm config`.
3. **`DisposableGuestOutlived`** fires when a disposable guest is more than a
   fortnight old, **running or stopped**. Still existing is what gets noticed.

**`qm destroy 161 --purge` is this stack's retention policy.** Nothing in git
changes when an investigation starts or ends.

## Services

| Service | Image | Port | Purpose |
| --- | --- | --- | --- |
| `wazuh.indexer` | `wazuh/wazuh-indexer` 5.0 | *internal* (9200) | OpenSearch: the store, and in 5.0 where the rules run. A 2 GiB heap, the one `odin` had until ADR-0118, and no delete policy |
| `wazuh.manager` | `wazuh/wazuh-manager` 5.0 | 1514, 1515, 1517 | For the agents of whatever is under investigation: 4.x agents on 1514 and 1515, 5.0 agents on 1517. A 4.x agent enrols on 1515 with the password the manager generates on its first start, this guest's own; a 5.0 agent enrols on 1517 with a token made in the dashboard |
| `wazuh.dashboard` | `wazuh/wazuh-dashboard` 5.0 | *internal*, through caddy's 443 | Query it hard. Read-only root filesystem |
| `velociraptor` | `ghcr.io/velocidex/velociraptor-server` | 8000; 8889 through caddy | Collection from the endpoints involved, with a CA that dies with the guest |
| `velociraptor-ca` | `caddy` | *none* (one-shot) | soc's: copies this guest's Velociraptor CA certificate for `caddy` to verify the GUI against ([ADR-0183](../../docs/adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md)) |
| `caddy` | `caddy` | 443, 8889 (https) | soc's #1139 fence: the two UIs answer Hicks's `10.0.50.0/24` only, so a detonated sample cannot reach the SIEM's or the DFIR tool's login ([#1428](https://github.com/Gerrrt/HomeLab/issues/1428)) |
| `wazuh.certs` | `wazuh/wazuh-indexer` 5.0 | — | Behind the `certs` profile: mints this guest's CA and leafs with the vendored 5.0 tool, offline, once per incarnation |

## Wazuh here is 5.0, and soc's is 4.14

Scratch is where the SOC's move to Wazuh 5.0 is proved before `odin` takes it
([ADR-0219]). 5.0 is a re-platform, not an upgrade: new paths
(`/etc/wazuh-manager`), new config, the rules move into the indexer as Sigma,
and Filebeat and the cert-generator image are gone. So for Wazuh, scratch no
longer mounts soc's configuration. It runs the 5.0 images' defaults with this
guest's credentials and certificates. soc's detections come across as Sigma
rules in [`stacks/soc/wazuh/ruleset/`](../soc/wazuh/ruleset), loaded into the indexer after it
starts (below), so a scratch investigation sees what `odin` would raise.

Velociraptor is unchanged: its image and digest are soc's, and its
`init.vql` is soc's, mounted (`compose.yaml`, DIFFERENCE 1). Dependabot opens a
PR for each stack's directory, so merge a Velociraptor bump together with its
twin. Wazuh's major is held in `.github/dependabot.yml` for both stacks: the
next one is a decision, not a bump.

What belongs to this guest alone:

- `wazuh/certs/` and `wazuh/ca/`: its own CA and leafs, gitignored. The CA's
  key stays in `wazuh/ca/` and never in a container.
- `wazuh/credentials/`: templates for the three Docker secrets 5.0 reads its
  passwords from. `render-config.sh` fills them from
  `secrets/scratch.sops.yaml` into `.rendered/`, gitignored.
- `wazuh/certs.yml` and `wazuh/certs-tool/`: the 5.0 cert tool's input, and
  the tool itself, vendored at one sha256 (ADR-0094's rule).
- `velociraptor/etc/`: its own Velociraptor CA, gitignored.
- `velociraptor/.rendered/`: its first admin password, the Docker secret that
  `soc`'s `velociraptor/entrypoint.sh` reads. Written by `render-config.sh`,
  gitignored.

## The lab's detections, on 5.0

On 4.x a rule is XML the manager mounts. On 5.0 it is a Sigma document in the
indexer, put there through the indexer's Content Manager API, and a detector
turns its matches into findings in `wazuh-findings-v5-*`. Nothing on the host
reads a rule file, so [`scripts/wazuh5_ruleset.py`](../../scripts/wazuh5_ruleset.py)
is the bridge. [`stacks/soc/wazuh/ruleset/`](../soc/wazuh/ruleset) is the source:

| Path | What it is |
| --- | --- |
| `integration.json` | The `homelab` integration every rule belongs to |
| `decoders/homelab-ad.json` | The custom space's root decoder. The standard Windows decoder drops fields soc's rules match on: the directory-service fields of 5136, 4662, 4738 and 4742, the Kerberos fields of 4768 and 4769 (pre-authentication type, status, encryption type, delegated services) 4741's privileges, the logon type and address of a 4624, the trust named by a 4706, 4707 or 4716, and the pipe and address of a 5145. This one keeps them, as `;Name=value;` pairs in `event.reason`. Every 4768 and 4769 a DC logs therefore passes through the custom space too, which on six guests is a small stream; a 4662 passes only when it names DCSync's, the LAPS password's or `msDS-ManagedPassword`'s right, and a 4624 only when its account's name starts with `svc-` or it was made over NTLM, and a 5145 only for the `\efsrpc` and `\spoolss` pipes |
| `rules/*.json` | One Sigma rule per file, named for its `sigma_id`: nineteen for soc's nineteen rules that raise an alert (100110 only quieted a 4.x stock rule, and lives on below as a carve-out): the directory and honey rules 100100 to 100106, 100120 and 100121, the weaknesses being used, 100122 to 100125, 100129 to 100131, and 100126 to 100128, the credential-access, defence-evasion and lateral-movement atomic behaviours of ADR-0227; four for the three 4.x stock rules soc's atomics cases rely on that 5.0 does not raise (92036 twice, 92032, 60109), and one for stock rule 92213 with rule 100110's carve-out, whose cases are `tests/temp-drops.json`. Eight more came later: 100132, the `spooler` weakness being used, and seven that only 5.0 has: 100133, a lab service account signing in from a host that does not run it, 100134, an NTLM sign-in to a domain machine from an address that is not the account's, 100138, a domain trust created, removed or changed, and 100139 to 100142, the steps that set up an unconstrained delegation relay (#2568) |
| `tests/*.json` | Replay cases, soc's format: each event, and the rule it must fire or none |

```bash
python3 scripts/wazuh5_ruleset.py load    # from the repository root, on diabolos, once the stack is up
```

`load` makes the indexer's draft space match the files, promotes it to the
test space, replays every case there, and only when all pass promotes to the
custom space and points the `homelab` detector at the rules. It is idempotent:
a second run changes nothing. `check`, which needs no indexer, runs in CI inside
`check_detection_config.sh`, and so does the replay: `check_wazuh5_replay.sh`
boots soc's pinned 5.0 indexer alone and runs `load` against it. Two of the
atomics cases are raised by 5.0's own rules (`schtasks /create` and a `Run`
key), and their cases say so.

The rule engine does not read a regex the way Python does. Measured on 5.0.0,
each one is a check `check` makes:

- Matching is a search, `^` and `$` anchor, and case matters: `(?i)` never
  matches, so case is spelled with classes, `[sS][vV][cC]`.
- A `/` never matches, however it is written (`[/]`, `\/`, `\x2f`). A
  command-line switch is "one character that is not a letter or digit".
- `@`, `#`, `~`, `&`, `<` and `>` are operators: `^svc-veeam(@.*)?$` matched
  `svc-veeam2`. Inside a class they are literals.
- A backslash outside a class does not mean what it means to Python. A path
  separator is `[\\]`.
- `[^; \t-]`, with a `\t` and a trailing `-` inside the class, never
  matched; `[^-; ]` does. Write a literal `-` first, and a tab not at all.

## What is absent, and why each absence is the point

- **No ISM delete policy.** `odin` deletes at thirty days to stay inside its
  shard ceiling. Here, teardown is the delete.
- **No Alloy, and no lab scrape.** A detonation's noise in the lab's Loki would
  outlive the guest that made it, under the lab's retention. Velociraptor's
  metrics port is not published either: nothing consumes it ([ADR-0012]).
- **No backup.** The datastores live on the guest's second disk, which
  `--purge` removes. Export what the case needs before teardown, because
  nothing else will keep it.
- **No committed secrets.** [`.sops.yaml`](../../.sops.yaml) has a `scratch`
  rule with a placeholder that stays in git permanently. Each incarnation
  generates its own age key and encrypts `secrets/scratch.sops.yaml` in its
  own checkout, and `.gitignore` keeps that file out of git. The key, the
  secrets and the guest are destroyed together. The guest can never open the
  estate's credentials or `odin`'s ([ADR-0020]).
- **No sandbox.** This is where a detonation's evidence goes, not where the
  sample runs.

[ADR-0012]: ../../docs/adr/0012-publish-only-ports-with-an-off-host-consumer.md
[ADR-0020]: ../../docs/adr/0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md
[ADR-0071]: ../../docs/adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md
[ADR-0219]: ../../docs/adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md
[#438]: https://github.com/Gerrrt/HomeLab/issues/438
[`run-a-scratch-investigation.md`]: ../../docs/runbooks/run-a-scratch-investigation.md
