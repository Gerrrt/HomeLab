# .github — what GitHub does with this repository

<!-- Not README.md: GitHub shows a README in .github/ in place of the root one. -->

[![CI](https://img.shields.io/github/actions/workflow/status/Gerrrt/HomeLab/ci.yml?branch=main&style=plastic&logo=githubactions&logoColor=white&label=CI)](https://github.com/Gerrrt/HomeLab/actions/workflows/ci.yml)
[![Digest drift](https://img.shields.io/github/actions/workflow/status/Gerrrt/HomeLab/digests.yml?branch=main&style=plastic&logo=githubactions&logoColor=white&label=Digest%20drift)](https://github.com/Gerrrt/HomeLab/actions/workflows/digests.yml)
[![Dependabot](https://img.shields.io/badge/Dependabot-enabled-025E8C?style=plastic&logo=dependabot&logoColor=white)](dependabot.yml)
[![merge](https://img.shields.io/badge/merge-squash%20only-30363d?style=plastic)](rulesets/main.json)

What GitHub does with this repository: the workflows that test every change,
the ruleset that decides what may reach `main`, and the bot that keeps the
pinned images moving. All of it is configuration as code, held to the same
standard as the rest, and linted by `actionlint` and `zizmor` in
[`scripts/lint.sh`](../scripts/lint.sh).

## Workflows

| Workflow | Runs on | Jobs |
| --- | --- | --- |
| [`ci.yml`](workflows/ci.yml) — **CI** | pushes to `main`, every pull request, by hand | **Lint**: [`scripts/lint.sh`](../scripts/lint.sh). **Validate configs**: the checks [`scripts/validate.sh`](../scripts/validate.sh) runs for `make validate`, as individual steps calling the same scripts rather than the wrapper. **Boot hardened services**: starts fourteen services under their real hardening and waits for each to be healthy: from the sensitive tier Home Assistant, ntfy, linkding, Stirling-PDF, Actual, Wealthfolio, Mosquitto, ring-mqtt, Vaultwarden, AdGuard Home, Memos and Glance, soc's MSI server, and observability's speedtest-tracker (the one with a writable root, which its image needs). Each container must add back exactly the capabilities its step lists with `--cap-add`, none where it lists none, and none may run privileged. **Secret scan**: gitleaks over the whole history. |
| [`close-keywords.yml`](workflows/close-keywords.yml) — **Close keywords** | every pull request, and a label added or removed | **No close keyword in prose**: fails a title, body or commit whose `Closes #N` would close an issue the sentence says stays open ([`check_close_keywords.py`](../scripts/check_close_keywords.py)). **Human read**: fails a pull request that changes a risky path until it carries the owner's `human-read` label; a push removes the label, and the checker, [`check_human_read.py`](../scripts/check_human_read.py), is fetched from the base commit ([ADR-0175](../docs/adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)) |
| [`deploy-ping.yml`](workflows/deploy-ping.yml) — **Deploy ping** | when CI finishes on a push to `main` | **Ping the converging hosts**: posts the SHA CI passed to the ntfy.sh topic named by the `DEPLOY_PING_TOPIC` secret, so `prometheus` and `trinity` converge within minutes. No permissions, no checkout, and it carries no authority: converge checks the signature and CI itself. Without the secret it says so and succeeds ([ADR-0159](../docs/adr/0159-kick-converge-from-a-ci-green-ping.md)) |
| [`digests.yml`](workflows/digests.yml) — **Digest drift** | Mondays 07:00 UTC, by hand | **Pinned digests still match the registry**: catches a tag moved under a pin. **Pinned tool versions are current**: says when a pin Dependabot cannot read is due: the Packer plugin, a Galaxy collection, the Alpine or Gentoo cloud image in [`import-cloud-template.sh`](../scripts/import-cloud-template.sh), windows_exporter, Sysmon, sops, or `ci.yml`'s Go and age. It also fails when a SOC agent pin differs from its server's in `stacks/soc/compose.yaml`. **The ruleset on main matches `rulesets/main.json`**: catches a ruleset edited in the UI |
| [`cve-scan.yml`](workflows/cve-scan.yml) — **CVE scan** | Mondays 08:00 UTC, by hand | **Pinned images carry no fixable HIGH or CRITICAL CVE without an issue**: scans every pinned digest ([`scan-images.sh`](../scripts/scan-images.sh), [`cve_report.py`](../scripts/cve_report.py); `make scan-images` locally) and keeps one `security` issue open with a row for every image that has one ([ADR-0242](../docs/adr/0242-keep-one-issue-for-every-pinned-images-cves.md)). A finding does not fail the run; an image that could not be scanned does |
| [`wiki-watch.yml`](workflows/wiki-watch.yml) — **Wiki.js watch** | Mondays 08:30 UTC, by hand | **ADR-0089's triggers are read against the pinned Wiki.js**: reads the project's advisories and releases ([`wiki_watch.py`](../scripts/wiki_watch.py)) and keeps one issue open while a trigger has fired or an advisory needs a person. A finding does not fail the run; failing to read the sources does |
| [`eol-watch.yml`](workflows/eol-watch.yml) — **End-of-life watch** | Mondays 08:45 UTC, by hand | **Every documented release line is read against its end of life**: maps the OS column of `docs/network.md` to endoflife.date ([`eol_watch.py`](../scripts/eol_watch.py), ADR-0158) and keeps one issue open while a line is past, or within 180 days of, its end of life. A finding does not fail the run; failing to read endoflife.date does. A second step keeps one issue open while the tech radar's last review is more than a quarter old ([`check_radar.py`](../scripts/check_radar.py), ADR-0198) |
| [`scorecard.yml`](workflows/scorecard.yml) — **OpenSSF Scorecard** | Mondays 09:15 UTC, by hand, and pushes to `main` that touch `.github/`, a `Dockerfile`, `SECURITY.md` or `LICENSE` | **Scorecard analysis**: OpenSSF Scorecard over the repository, its SARIF uploaded to code scanning and its result published; a low score does not fail the run |
| [`mutation.yml`](workflows/mutation.yml) — **Mutation score** | Tuesdays 08:23 UTC, by hand | **Mutation score**, in eight shards: mutates every Python self-test suite ([`check_mutation.py`](../scripts/check_mutation.py)) and holds each to its floor in `scripts/mutation-floors.json`. A suite under its floor or without one fails the run; a floor that could rise is printed and does not ([ADR-0197](../docs/adr/0197-hold-the-python-suites-to-a-mutation-score-that-only-rises.md), [ADR-0225](../docs/adr/0225-measure-the-mutation-score-weekly-not-on-each-pull-request.md)) |
| [`pages.yml`](workflows/pages.yml) — **Pages** | pull requests and pushes to `main` that touch `site/`, the builder, its pins, `docs/network.md`, `docs/hardware.md` or `tofu/guests.tf`; by hand | **Build the site and refuse what it must not publish**: [`build_site.py`](../scripts/build_site.py) renders `site/pages/` and fails on any address, host or segment name, or credential in the output. **Deploy to GitHub Pages**: on `main` only, to homelab.g3rt.com ([ADR-0221](../docs/adr/0221-publish-a-curated-user-guide-on-github-pages.md)) |
| [`changelog-fold.yml`](workflows/changelog-fold.yml) — **Changelog fold** | Sundays 15:17 UTC, by hand | **Fold changelog entries**: no AI. Runs [`fold_changelog.py`](../scripts/fold_changelog.py), which moves the entry files in `docs/changelog.d/` into `docs/changelog.md` verbatim, runs `check_docs.py` and the close-keyword check, then opens or updates `changelog/fold` for a person to merge. With no entry files it does nothing. It never writes to `main` ([ADR-0169](../docs/adr/0169-write-each-changelog-entry-as-its-own-file.md)) |
| [`state-report.yml`](workflows/state-report.yml) — **State of Elysian** | The first of each quarter, 14:41 UTC, by hand | **Write the quarter's report**: no AI. Runs [`state_of_elysian.py`](../scripts/state_of_elysian.py) for the quarter that just ended, which counts git and GitHub's search API into `docs/state/<quarter>.md`, runs `check_docs.py` and the close-keyword check, then opens or updates `state/report` for a person to merge. A quarter already written is left alone. It never writes to `main` ([ADR-0201](../docs/adr/0201-write-a-quarterly-state-of-elysian-report-by-counting.md)) |
| [`weekly-audit.yml`](workflows/weekly-audit.yml) — **Weekly audit** | Mondays 06:37 UTC, by hand | **Audit**: Claude makes one area shorter, one of six in turn ([`.claude/commands/weekly-audit.md`](../.claude/commands/weekly-audit.md), [ADR-0231](../docs/adr/0231-let-the-weekly-audit-prune-one-area-in-place-of-a-ledger.md)). It may edit that area and the documents that mention what it removed, and it has no push access and files no issues. A security-sensitive finding it meets gets only a `private` ledger row marked `Lemmiwinks#pending`; `audit-private-sync` in the private repository Gerrrt/audit-sync opens its issue and proposes the number here (ADR-0165, ADR-0166, ADR-0168). Before anything is uploaded, gitleaks scans the decoded transcript, the patch and `pr-body.md`, after proving it catches a planted token; a finding fails the job (ADR-0174). **Check**: no AI and no secret. It applies the patch, fails if a deleted file is still named, and runs `check_docs.py`, `gen_docs.py --check` and `check_private_findings.py`. **Open PR**: no AI. [`check-audit-patch.sh`](../scripts/check-audit-patch.sh) refuses a patch that leaves the area or does not shorten it, then `audit/prune-<week>-focus<N>` opens for review with git's line counts in its title |

Every workflow names its actions by exact release tag, and
[`workflows/actions.lock`](workflows/actions.lock) pins each one, and the
actions they call, to a commit (ADR-0170). CI fails a stale lockfile. Each starts from `contents: read`, with other
scopes only read (`packages` in the two `ci.yml` jobs that log in to ghcr.io, `pull-requests` and `issues` in
`close-keywords.yml`), or from no permissions at all (`permissions: {}`) where its jobs grant their own or, like
`deploy-ping.yml`, need none. Every checkout uses `persist-credentials: false`. Images come from the stacks' `compose.yaml`
through [`scripts/image-for.sh`](../scripts/image-for.sh), never from a tag
written in the workflow.

A green run locally is weaker than a green run here: `make validate` skips
what the machine it runs on cannot do, and says how many it skipped.

## The ruleset on `main`

[`rulesets/main.json`](rulesets/main.json) is the source of truth for the
branch rules, and `make check-ruleset` and `make apply-ruleset` compare it with,
or push it to, the live ruleset. The weekly *Digest drift* run catches a
difference made in the UI.

- **No deletion and no force-push** of `main`.
- **Changes arrive by pull request, squash-merged.** No approving review is
  required, because this is a one-maintainer repository, but every review
  thread must be resolved.
- **Six checks must pass:** *Lint*, *Validate configs*, *Boot hardened
  services*, *Secret scan*, *No close keyword in prose* and *Human read*
  ([ADR-0175](../docs/adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md)). Since
  [#862](https://github.com/Gerrrt/HomeLab/pull/862), auto-merge waits for
  them. Since [#876](https://github.com/Gerrrt/HomeLab/pull/876), a branch
  need not be up to date with `main` first.
- [`scripts/converge.sh`](../scripts/converge.sh) reads the first four of
  those check runs, CI's, before it deploys a commit, so a merge that went
  red never deploys.

## Dependabot

[`dependabot.yml`](dependabot.yml) watches:

- **Every stack's `compose.yaml`, weekly.** Eight stacks share one entry;
  `stacks/media` and `stacks/wiki` keep their own. Each bump changes a tag and its digest together, and
  [`scripts/check_docs.py`](../scripts/check_docs.py) bans image versions in
  prose, so `compose.yaml` stays the only place a version is written.
- **`ansible/`'s and `scripts/`'s Python pins, monthly.** `scripts/` holds
  PyYAML, hash-pinned, and the pins in its other `requirements-*.txt` files:
  yamllint, ruff, coverage.py, mutmut and pytest, and the site's markdown-it-py.
- **The images built here, weekly.** The digest-pinned base in the
  `Dockerfile` of `stacks/media/cdrip`, `stacks/observability/probe` and
  `stacks/observability/opencanary` (ADR-0147), the probe's npm lockfile and
  OpenCanary's hash-pinned pip requirements. The compose entries do not read
  a `Dockerfile`, so these have entries of their own.
- **The OpenTofu provider in `tofu/`, monthly.**
- **The workflows' actions, weekly.**

The shared entry groups bumps so that stacks sharing config move together:
a Velociraptor release is one PR to `stacks/soc` and `stacks/scratch`, since
scratch mounts soc's config, and an Alloy, Caddy or socket-proxy bump is one PR per
image covering every directory that pins it.
[`scripts/check_image_pins.py`](../scripts/check_image_pins.py) fails an image
that runs another stack's config on a different pin. The Packer plugin and the Galaxy
collections have no Dependabot ecosystem; `digests.yml` reports them weekly.

A red Dependabot PR is usually a stale base rather than a bad bump. Ask
Dependabot to rebase it before reading the failure.

## Templates

- [`ISSUE_TEMPLATE/bug.yml`](ISSUE_TEMPLATE/bug.yml): something is broken —
  a service, dashboard, alert or metric.
- [`ISSUE_TEMPLATE/change.yml`](ISSUE_TEMPLATE/change.yml): a planned change —
  a new device, a new service, or a change to the network.
- [`pull_request_template.md`](pull_request_template.md): what changed, why,
  its blast radius on hosts and VLANs, and what was actually run to verify it.

Close an issue from a pull request only with a keyword that opens its own
sentence. Use `Refs #N` for anything that should stay open — the *Close
keywords* check enforces it.
