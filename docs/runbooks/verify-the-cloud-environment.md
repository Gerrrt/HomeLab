# Runbook: Verify the Claude Code cloud environment

The `HomeLab` cloud environment is what Claude Code cloud sessions on this
repository start from. Its setup script runs `scripts/cloud-setup.sh`, and new
sessions start from a snapshot of the result. This page is the check that the
snapshot is what it should be: Docker up with the registry mirror, the seven
`lint`-profile images present at their pinned digests, the pinned linters and
the ssh client installed, and no credential or key inside the VM.

Run it after anything that rebuilds the snapshot:

- the environment's setup script or allowed hosts changed (bumping its `rev`
  line counts);
- a PR that changes `scripts/cloud-setup.sh` or a pin file it reads merged
  and the `rev` was bumped (CLAUDE.md, *Cloud sessions*);
- about a week has passed, so the cache expired and rebuilt itself.

A weekly scheduled task, *Weekly cloud environment verification*, runs this
prompt every Saturday at 13:23 Pacific in a fresh session on the `HomeLab`
environment and sends a one-line result to the phone. When every row is PASS
and `provisioned-at` equals the *Last verified* row it opens no PR, which
overrides the prompt's recording step for that case only; otherwise it records
the run through a PR as below, and it never merges.

## Last verified

Updated each time this runbook is run, by the session that runs it, in the
same PR as that run's changelog entry (a file in `docs/changelog.d/`). The one exception is a
scheduled run that changes nothing, described above: it records nothing.

| Date | Setup script `rev` | `provisioned-at` | Result |
| --- | --- | --- | --- |
| 2026-12-01 | 6 | `2026-12-01T17:46:55Z` (fresh setup run) | 12 PASS, 0 FAIL, 0 NOT RUN |

## How

1. On claude.ai/code, start a **new** session and pick **HomeLab** in the
   environment selector before sending anything. The selector disappears once
   the session starts. A session already running does not rebuild.
2. Paste the prompt below. The first session after the rebuild has finished
   runs the setup script, so it starts a few minutes slower. A rebuild is not
   immediate: after a `rev` bump it can take about an hour, and a session
   started before then still gets the old snapshot.
3. Read the table it returns. Every row should be PASS. A FAIL comes with the
   cause and a proposed fix, and the run goes on to the next check. A row
   that could not run is NOT RUN, counted apart from PASS and FAIL. Nothing in
   the environment is changed.
4. Review and merge the PR it opens. That PR only records the run: the
   *Last verified* row above and a dated changelog entry file in `docs/changelog.d/`.

Open the session on `main` or on a branch of this repository, never on a
branch from an outside contributor's pull request. The SessionStart hook runs
the checked-out copy of `.claude/hooks/` and `scripts/cloud-setup.sh` as root
in the VM. The VM holds no secrets, so the exposure is the session's push
access to this repository.

The checks work out their own expected values (the suite count from
`self-tests.sh --list`, the provenance from `provisioned-at`), so the prompt
does not go stale when a suite is added or the snapshot is rebuilt.

## The prompt

```text
Verify this HomeLab cloud environment. Run each check below in order and report a table:
#, command, result, PASS/FAIL/NOT RUN, and a one-line reason for anything that isn't PASS.
Don't fix anything: change nothing in the environment or the repository, except the
recording PR in the last step. If a check fails, find the cause, say what fix you'd
propose, and go on to the next check. A check you could not run (it depends on one that
failed, or a tool or access was missing) is NOT RUN with the reason; never count it as
PASS or FAIL. A FAIL never skips the last step.

Ground rules: follow CLAUDE.md "Cloud sessions". Never print environment variables
wholesale (no env, printenv or set). Never print a credential's value. Don't read
~/.config/sops (a repo deny rule blocks it); check by name instead.

0. Setup provenance: cat /var/lib/homelab-cloud/provisioned-at. Report it, the rev line of
   the environment's stored setup script (get_environment, if you have it), and whether
   this session came from a fresh setup run or a cached snapshot. Report the SessionStart
   banner lines exactly as shown. Compare /var/lib/homelab-cloud/setup-sha256 with
   ./scripts/cloud-setup.sh --setup-sum origin/main (cloud-setup.sh plus the pin files it
   reads): equal is PASS; different (banner "Snapshot stale") or missing (banner
   "predates") is FAIL.
1. check-tools: Python, Node, Go and Docker versions listed.
2. docker info --format '{{.ServerVersion}} {{.Driver}}': a version and overlayfs or overlay2.
   If it fails, show the last 20 lines of /var/log/homelab-dockerd.log.
3. docker info --format '{{.RegistryConfig.Mirrors}}': includes https://mirror.gcr.io/.
4. ./scripts/cloud-setup.sh --list-lint-images | xargs -n1 docker image inspect --format '{{index .RepoDigests 0}}'
   — expect 7 lines, each digest equal to the one its image line pins (the list is read
   from the current stacks/observability/compose.yaml), and say whether all 7 were present
   before any pull (the banner's "lint images N/7"; "pulling N missing" means the banner
   started the rest in the background, logged in /var/log/homelab-pull.log).
5. ./scripts/lint.sh --require-all: exit 0; every linter PASS, tofu included; no SKIP;
   no "NOT the pinned version".
6. ./scripts/cloud-setup.sh --self-test: "cloud-setup: self-test OK".
7. command -v ssh must find a binary. Then python3 scripts/check_docs.py: "docs OK".
   Then count the suites with ./scripts/self-tests.sh --list, run
   ./scripts/self-tests.sh --require-all, and check that it exits 0, every listed suite
   passed (backup-volumes.sh included) and nothing was skipped: without --require-all a
   suite that skips fixtures for a missing tool still reports PASS.
8. GH_TOKEN: report only whether it is set, its length, and whether the value is the
   literal placeholder "proxy-injected" (you may print it only if it is exactly that).
9. sops/age: test -e ~/.config/sops (report only exists or missing); for SOPS_AGE_KEY,
   SOPS_AGE_KEY_FILE and SOPS_AGE_RECIPIENTS report set or unset, never a value.
   Expect: missing, and all three unset.
10. gh api repos/Gerrrt/HomeLab --jq .full_name → Gerrrt/HomeLab; gh pr list → 403 GraphQL (expected).
11. df -h / → report Size and Avail. df shows the host disk, not the session's allowance,
    so only "Avail at least 20G" is a pass condition.

Finish with: totals of PASS, FAIL and NOT RUN out of 12. If row 0 found the snapshot stale, say the setup script's
rev line needs a bump, unless it was bumped within the last hour: then say to wait and re-check in a new session.

Last, record the run through a PR (CLAUDE.md, /ship), changing nothing else: replace the
row in the "Last verified" section of docs/runbooks/verify-the-cloud-environment.md with
today's date, the setup script's rev, provisioned-at (and fresh or cached), and the
PASS, FAIL and NOT RUN totals; and add a changelog entry file in docs/changelog.d/ (its README
says how) with the totals,
each FAIL row's cause and each NOT RUN row's reason. Record a run with any FAIL or NOT
RUN too: the record is what the run found, not a pass.
```

## The environment's settings

The `HomeLab` environment's settings live in the Claude UI (claude.ai/code,
environment settings). The UI is the live copy; this section is the record, so
the environment can be recreated from this repository alone. A change made in
the UI is mirrored here in the same sitting.

Recorded on 2026-11-30 from `get_environment`. That tool returns variable
names but not values, so the values below were read one by name inside a
session on this environment.

**Scope:** personal. **Repositories:** `Gerrrt/HomeLab`. **Network secrets:**
none.

### Network access

Limited, with package registries and MCP servers allowed. Allowed hosts:

- `galaxy.ansible.com`
- `registry.opentofu.org`
- `pkg-containers.githubusercontent.com`

### Environment variables

None is a secret.

| Name | Value |
| --- | --- |
| `BASH_DEFAULT_TIMEOUT_MS` | `300000` |
| `BASH_MAX_TIMEOUT_MS` | `1200000` |
| `DOCKER_CLI_HINTS` | `false` |
| `TZ` | `America/Los_Angeles` |

### Setup script

The logic is in `scripts/cloud-setup.sh`; the stored script only finds it.
Bump the `rev` line to force a snapshot rebuild. The rebuild is not
immediate: on 2026-12-01 the first rev 6 snapshot was provisioned about 55
minutes after the bump, and a session started in between still got the old
one. If row 0 fails within an hour of a bump, wait, then start a brand-new
session and re-check before bumping again. Never bump twice to chase it.

Bumped to rev 7 on 2026-12-03, because the snapshot predated the
`setup-sha256` staleness check and the banner asked for a rebuild; the script
below matches the stored one.

```bash
#!/bin/bash
# HomeLab cloud setup, rev 7. Logic is version-controlled in scripts/cloud-setup.sh.
set -euo pipefail
for d in "$PWD/HomeLab" "$PWD" /home/user/HomeLab /root/HomeLab; do
  [ -x "$d/scripts/cloud-setup.sh" ] && exec "$d/scripts/cloud-setup.sh"
done
tmp=$(mktemp -d)
if git clone --quiet --depth 1 https://github.com/Gerrrt/HomeLab.git "$tmp/HomeLab"; then
  exec "$tmp/HomeLab/scripts/cloud-setup.sh"
fi
echo "homelab setup: DEGRADED: no checkout found and the clone failed; skipped" >&2
exit 0
```

## What a failure usually means

| Row | Failure | Usual cause and fix |
| --- | --- | --- |
| 0 | `setup-sha256` differs from `--setup-sum origin/main`, or is missing | The snapshot did not rebuild since `cloud-setup.sh` or a pin file it reads changed, or predates the check. Bump the `rev` line in the environment's setup script, then start a new session. The rebuild can take about an hour: if row 0 still fails within an hour of a bump, wait, then start a brand-new session and re-check. Never bump twice to chase it. |
| 2 | Docker errors | dockerd did not start. Read `/var/log/homelab-dockerd.log`; an invalid `/etc/docker/daemon.json` stops it, and the SessionStart banner says so. |
| 3 | No mirror | Docker Hub pulls will hit its anonymous rate limit (429). The banner carries a `DEGRADED: registry mirror not set` line with the reason. |
| 4 | Fewer than 7 images | A pull failed during setup, or a pin moved on `main` since the snapshot (same fix as row 0). The banner starts pulling the rest in the background; `/var/log/homelab-pull.log` names each image. |
| 5 | tofu `x509: certificate signed by unknown authority` | The tofu container is not getting the proxy's CA bundle. `lint.sh` mounts `SSL_CERT_FILE` into it when `CLAUDE_CODE_REMOTE=true`. |
| 7 | `missing dependency: ssh` in `backup-volumes.sh` | The snapshot predates `openssh-client` in `cloud-setup.sh`. Same fix as row 0. |
| 8, 9 | A real token, or any sops or age material | Something was added to the environment's variables or network secrets. Remove it there; nothing secret belongs in this VM. |

What cannot be checked from a cloud session at all, by design: anything on the
LAN, sops or age decryption, and `make validate`, which pulls about 38 GB.
