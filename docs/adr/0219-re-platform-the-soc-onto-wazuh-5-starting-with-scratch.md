# ADR-0219: Re-platform the SOC onto Wazuh 5.0, starting with scratch

**Status:** Accepted · 2026-12 · decides
[#1176](https://github.com/Gerrrt/HomeLab/issues/1176); amends
[ADR-0071](0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)'s
"scratch is soc's stack, mounted"

> [!NOTE]
> Carried out in phase 4 by [ADR-0233](0233-cut-odin-over-to-wazuh-5.md), which
> also brings forward two of phase 6's items: soc's 4.14 cert tool and
> `wazuh-certs-mint.sh` go with the cutover, so the tool is vendored twice at
> one major, not two.

## Context

[#1176](https://github.com/Gerrrt/HomeLab/issues/1176) waited for a Wazuh 5.0
GA. `5.0.0` is now on Docker Hub, and reading its documentation and booting its
images shows the move is not the upgrade #1176 sketched. **5.0 is a
re-platform with no in-place upgrade path:**

- The manager moves from `/var/ossec` to `/etc/wazuh-manager` and
  `/var/wazuh-manager`, and its config file is `wazuh-manager.conf`, not
  `ossec.conf`.
- Detection moves out of the manager. Rules become Sigma, evaluated in the
  indexer, and what 4.x calls an alert is a finding, in indices of 5.0's own.
  `stacks/soc/wazuh/manager/rules/`, the rule replay cases (ADR-0189) and every
  alert-shaped query do not carry over as they stand.
- Filebeat and the `wazuh-certs-generator` image are gone. The manager writes to
  the indexer itself, and certificates come from a host-side
  `wazuh-certs-tool.sh` that issues two leafs 4.14 never had: `<node>-remoted`
  for the agent listener and enrolment, and `<node>-apid` for the API on 55000.
  The manager does not start without both.
- Passwords arrive as one Docker secret per component, read on the first start
  and stored; the indexer's internal users file, its bcrypt hashes and the
  enrolment password secret all go away. The manager generates its own
  `authd.pass`.
- 4.x agents keep 1514 and 1515. 5.0 agents use 1517 and enrol with a token.

A re-scan of the GA images (trivy 0.77.0, `scan-images.sh`'s flags, no VEX,
high and critical with a fix) on 2026-12-16 found 13 of 485 rows on 4.14.11's
four images and 13 of 211 on 5.0.0's three. That is the same count of fixable
findings on less than half the surface: the case for 5.0 is the retired
Filebeat and generator and a smaller image set, not a CVE emergency.

`odin` cannot take it yet. Its indexer was given 3 GiB of heap in
[ADR-0118](0118-give-the-wazuh-indexer-three-gib-of-heap.md), which buys about
75 shards at [ADR-0030](0030-give-the-security-tooling-its-own-guest-and-its-own-stack.md)'s
25 per GiB, and an **empty** 5.0 install measured here holds 102 primary
shards. `Saruman`'s RAM upgrade, bought and in transit, is what gives `odin`
the memory to raise that heap.

## Decision

**Move the SOC to Wazuh 5.0 as a re-platform in phases, proving each on the
disposable `diabolos` stack before `odin` takes it. `odin` stays on 4.14 until
`Saruman`'s RAM is installed.**

| Phase | What | Where |
| --- | --- | --- |
| 0 | This ADR | — |
| 1 | `stacks/scratch` on 5.0.0: credentials, certificates, hardening, boot | this change |
| 2 | Detection parity: soc's rules and replay cases as Sigma in the indexer | scratch |
| 3 | Monitoring: the manager-state collector, `WazuhIngestionStalled` and its tests, against 5.0's paths and indices | scratch, then lab |
| 4 | `odin` cutover: a fresh 5.0 store beside a heap raised for 102+ shards | after the RAM |
| 5 | Agents: 4.14 agents first on 1514/1515, then `soc_agents` to 5.0 on 1517 | lab |
| 6 | Cleanup: retire `wazuh-certs-mint.sh`, soc's 4.14 cert tool and the generator, then re-triage #1008 to #1011 | — |

Phase 1, in this change:

- **Scratch no longer mounts soc's Wazuh config.** It cannot: 5.0 reads
  different files from different paths. It runs the images' defaults with this
  guest's credentials and certificates. Velociraptor is untouched and still
  mounts soc's `init.vql`. This is the one amendment to ADR-0071: for Wazuh,
  until phase 4, scratch answers "what does 5.0 see", not "what would `odin`
  see".
- **The 5.0 cert tool is vendored at one sha256** in
  `stacks/scratch/wazuh/certs-tool/`, by ADR-0094's rule and script, beside
  soc's 4.14 copy. A `wazuh.certs` service on the indexer image, behind the
  `certs` profile with no network, runs `scripts/wazuh5-certs-mint.sh`, which
  refuses an unpinned tool, keeps the CA's key in `wazuh/ca/` and refuses to
  finish if it lands beside the leafs. The leafs are `root:101` `0640`: the
  images drop to uid and gid 101, which must read them, and nothing else on
  the guest should.
- **Credentials are five passwords** in `secrets/scratch.sops.yaml`.
  `render-config.sh` checks each against 5.0's rule (12 to 64 characters from
  letters, digits and `. , _ + : @ % ^ = ~ -`, with one of each class; `!` is
  refused), then renders one env file per component into a `0700`
  `.rendered/`. The files are `0644`: 5.0 refuses a secret its root cannot
  read, and a `0600` file owned by the deploying user is exactly that.
- **Hardening is measured, not copied.** All three run with every capability
  dropped and `no-new-privileges`, adding back only what removing each in turn
  proved necessary: `CHOWN SETGID SETUID` for the indexer and dashboard, and
  `CHOWN DAC_OVERRIDE FOWNER KILL SETGID SETUID` for the manager. 4.14's
  `SYS_CHROOT` is no longer needed. The dashboard runs with a read-only root
  filesystem on named volumes for its config and data; a tmpfs config fails
  on its UUID file. The images start as root and drop to 101 themselves, which
  `check_compose_health.py` records as a reason rather than a gap.
- **Dependabot holds the `wazuh/*` major.** Its group covers soc and scratch,
  and a 5.0 digest proposed for soc would break `odin` on its next converge.
  The cutover is phase 4's own pull request, and the next major is the same
  kind of decision.

## Consequences

- Scratch's Wazuh is booted and proved on 5.0.0 before any 5.0 config reaches
  `odin`: all six services healthy and healthy again after a restart, the
  cluster green, the manager writing to the indexer, the dashboard signing in
  to both, and 1514, 1515 and 1517 answering with a chain that verifies.
- Until phase 2, a scratch investigation sees stock 5.0's detections, not
  `odin`'s. The runbook says so, so a case does not rely on a rule that is not
  there.
- `check_image_pins.py` no longer pairs scratch's `wazuh/*` with soc's, because
  nothing of soc's Wazuh is mounted any more. The Velociraptor pair stands.
- The vendored cert tool exists twice, at two majors, until phase 6. Each has
  its own `VENDORED`, and `validate.sh` checks both.
- The shard count is a known number for phase 4, not a surprise on `odin`.
- #1176 stays open until phase 6. Its done-when (matching 5.0 digests on
  `odin`, agents reporting, the ingestion alerts proved) is phase 4 to 6.

## Alternatives considered

- **Upgrade `odin` in place.** There is no supported path, and the rule
  engine, paths and certificates all change at once on the one SIEM the estate
  has. A failed cutover there is a gap in detection; on `diabolos` it is a
  `qm destroy`.
- **Wait for 5.0.x to settle and do nothing now.** The work in phase 1 to 3
  does not depend on `odin`'s RAM, and the RAM is days away. Waiting buys
  nothing but a longer cutover later.
- **Keep scratch a mounted copy of soc's 4.14 and prove 5.0 somewhere else.**
  There is nowhere else: `diabolos` is the estate's disposable SIEM, and a third
  stack for one migration is the drift ADR-0071 exists to avoid.
- **Stay on 4.14 indefinitely.** It keeps Filebeat's Go surface and the
  generator image, and puts off a move that only gets larger as soc's rules
  grow.
