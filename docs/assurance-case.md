# Assurance case

Why this repository's security requirements are met, and where each part of
the argument is proven. It is the OpenSSF Best Practices `assurance_case`
answer ([ADR-0178](adr/0178-work-toward-the-openssf-best-practices-silver-criteria.md)),
and it is a current-state document: when a fact below changes, this page
changes with it.

It argues from evidence that already exists. Each section points to the
document that owns the detail, and that document wins where the two differ.

## The claim

**The estate this repository configures resists the threats it names, and
says plainly which ones it does not.** That breaks into four parts, as the
criterion asks:

1. The threats are named, and so are the ones accepted
   ([threat model](#1-threat-model)).
2. Every place where trust changes is identified, with the control at it
   ([trust boundaries](#2-trust-boundaries)).
3. The design follows secure design principles
   ([secure design](#3-secure-design-principles)).
4. The common implementation weaknesses for this kind of project are
   countered ([common weaknesses](#4-common-weaknesses-countered)).

What a user can and cannot expect, the security requirements themselves, is
the [threat model](security.md#threat-model) in `docs/security.md`, the
[*Known exposure*](../SECURITY.md#known-exposure) table in `SECURITY.md`, and
the controls in [`TRUST.md`](../TRUST.md).

## 1. Threat model

[`docs/security.md`](security.md#threat-model) holds the threat model as a
table: each threat, and the control that answers it. In short, the estate is
built to survive:

- **A compromised device inside the house** moving sideways: an IoT device, a
  guest, a smart TV, a corporate laptop, or a VM in the lab.
- **Someone on the lab segment**, which exists to hold attackers, reaching a
  host, a management plane or a key beyond it.
- **A failure going unseen**, or an alert being silenced to hide one.
- **Losing the person who runs it**, for the estate's documentation and
  secrets.

It states as plainly what it does **not** defend against: a determined
attacker with physical access to the rack, a supply-chain compromise inside
an upstream container image, a vulnerability in pfSense itself, egress
filtering by domain or port, and MFA on the internal services, which has its
own expiry ([ADR-0022](adr/0022-expire-the-sso-deferral-when-the-tier-holds-real-data.md)).
Those exclusions, and the reason for each, are in
[the threat model](security.md#threat-model). A residual accepted within what
it does defend is a row in `SECURITY.md`'s *Known exposure*, with its reason.

## 2. Trust boundaries

A trust boundary is where data or control passes from a less trusted place to
a more trusted one. These are the estate's, and the control at each.

| Boundary | Less trusted side | Control | Evidence |
| --- | --- | --- | --- |
| **Between network segments** | Each VLAN, least to most trusted: Degens (10, guests), Skids (20, IoT), CasaBonita (40, media), ImaginationLAN (30, lab), Hicks (50, trusted), Winterfell (99, management) | pfSense default deny between segments, with each exception named; logged blocks and tripwire alerts on the terminal segments | [`network.md`](network.md), [Segmentation](security.md#segmentation), [ADR-0002](adr/0002-vlan-segmentation-strategy.md), [ADR-0013](adr/0013-segment-access-as-implemented.md) |
| **The internet to the house** | Anything outside | No service published to the internet; the only inbound path is a WireGuard tunnel that terminates on the lab, keyed and pinned per peer | [ADR-0042](adr/0042-terminate-the-remote-path-on-the-lab-and-route-it.md) |
| **Services by the trust of their data** | Services holding less sensitive data | The sensitive tier on its own host on Winterfell, behind its own CA and Caddy, with encrypted disks | [ADR-0008](adr/0008-place-services-by-data-trust.md), [ADR-0054](adr/0054-encrypt-trinitys-disks-and-seal-the-root-key-to-the-tpm.md) |
| **A port to its consumers** | Any host that can route to it | A port is published only when something off the host consumes it; ingest ports take one token per client, over TLS | [ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md), [ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md), [ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md) |
| **A guest to its hypervisor** | What a guest's agent reports | Treated as hostile input: parsed without a shell, checked against an allowlist of values | [ADR-0070](adr/0070-let-guest-disk-capacity-cross-read-through-the-hypervisor.md), [ADR-0088](adr/0088-let-a-named-lab-services-health-cross-read-through-the-guest-agent.md) |
| **A change to `main`** | A contributor's pull request, an automation's, or an AI session's | Pull requests only and six required checks, one of them *Human read*, which holds a risky path for the owner's `human-read` label | [`.github/OVERVIEW.md`](../.github/OVERVIEW.md), [ADR-0175](adr/0175-hold-risky-pull-requests-for-the-owners-human-read-label.md) |
| **`main` to the hosts** | Whatever a fetch of `main` returns | `converge` deploys only a tip signed by GitHub's pinned key, and only once CI passed it | [`scripts/converge.sh`](../scripts/converge.sh) |
| **Secrets to the repository** | Anything committed | Secrets exist only SOPS-encrypted to named age recipients; gitleaks scans every pull request and the whole history | [Secrets](security.md#secrets), [ADR-0005](adr/0005-secrets-with-sops-and-age.md) |
| **Upstream software to the estate** | Container images, GitHub Actions, Python and Ansible packages | Each pinned by digest or exact version, locked, and watched for drift, CVEs and end of life. A local Dockerfile installs its packages from the archive snapshot its pinned base names ([ADR-0184](adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md)), or, for `opencanary`'s Python packages, from PyPI pinned by hash | [`.github/OVERVIEW.md`](../.github/OVERVIEW.md), [ADR-0170](adr/0170-lock-every-workflows-actions-in-actions-lock.md) |

## 3. Secure design principles

The principles of Saltzer and Schroeder, as the badge's `know_secure_design`
criterion lists them, and where each shows in the design.

- **Economy of mechanism.** One compose stack per host
  ([ADR-0004](adr/0004-one-compose-stack-per-host.md)), one way to schedule a
  job (systemd timers recorded and alerted the same way), and one place for
  each fact: an image version lives only in its stack's `compose.yaml`.
- **Fail-safe defaults.** Default deny between segments. A port is closed
  unless something off the host needs it. CI fails a linter that is not
  available instead of skipping it, and `converge` refuses an unsigned tip.
- **Complete mediation.** Every change to `main` passes the same required
  checks, the maintainer's own included. Every push to the ingest ports is
  checked against a token, not only the first.
- **Open design.** The design, the rules' shape and the decisions are public;
  the security rests on keys and segmentation, not on the design being
  secret. What is withheld, and why, is a short published list
  ([`security.md`](security.md#what-this-repository-deliberately-does-not-publish)).
- **Separation of privilege.** A risky pull request needs both green checks
  and the owner's label. Secrets can be opened by more than one age
  recipient, each held separately
  ([ADR-0024](adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md)).
- **Least privilege.** Services run as a non-root user where they can, and
  the ones that must run as root drop every capability they do not add back,
  each with its reason recorded and checked in CI
  ([Hardening](security.md#hardening-applied-to-the-stack)). Read-only tokens
  for readers, one token per writer.
- **Least common mechanism.** The sensitive tier has its own root CA rather
  than sharing the estate's
  ([ADR-0037](adr/0037-give-the-sensitive-tier-its-own-root-and-issue-beneath-it-over-acme.md)),
  and the lab has its own tokens and age key, never the estate's.
- **Psychological acceptability.** The secure path is the easy one:
  `make secrets-edit` hardens the editor before it hands over plaintext, and
  `make up` renders configuration from SOPS so nobody types a secret into a
  file.

## 4. Common weaknesses countered

The weaknesses most likely in a repository of shell, Python, YAML and
infrastructure code, by CWE, and what counters each.

| Weakness | Counter | Evidence |
| --- | --- | --- |
| Hard-coded credentials (CWE-798) and secrets in history | SOPS-only secrets; gitleaks on every pull request, on the whole history and on the weekly audit's transcript | [Secrets](security.md#secrets), [ADR-0174](adr/0174-scan-the-audits-transcript-before-it-publishes.md) |
| OS command injection (CWE-78), in scripts and workflows | shellcheck on every shell file; zizmor for template injection in workflows; CodeQL | [`CONTRIBUTING.md`](../CONTRIBUTING.md#coding-standards), [OpenSSF Scorecard](security.md#openssf-scorecard) |
| Improper input validation (CWE-20) | Data from a less trusted side is parsed without a shell and checked against an allowlist, with fixtures that fail the check | [ADR-0070](adr/0070-let-guest-disk-capacity-cross-read-through-the-hypervisor.md), `scripts/*.py --self-test` |
| Server-side request forgery (CWE-918) | Miniflux's fetcher and Mealie's URL import refuse private addresses. Home Assistant's LG webOS integration does not, and is an accepted residual (see below). Neither does a Wealthfolio custom price provider, so none is created (see below) | [ADR-0057](adr/0057-add-miniflux-to-the-sensitive-tier-with-its-fetcher-kept-off-winterfell.md), [ADR-0060](adr/0060-add-mealie-to-the-sensitive-tier-as-recipes.md), [ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md) |
| Missing authentication for a critical function (CWE-306) | Ingest and admin APIs behind a token proxy; Alertmanager on loopback | [ADR-0067](adr/0067-authenticate-the-ingest-ports-with-a-token-per-client.md), [ADR-0012](adr/0012-publish-only-ports-with-an-off-host-consumer.md) |
| Default credentials (CWE-1392) | Service credentials rendered from SOPS rather than left at the image's default; second-hand hardware checked for factory credentials before it carries anything | [`SECURITY.md`](../SECURITY.md#known-exposure) |
| Execution with unnecessary privileges (CWE-250) | Non-root services, dropped capabilities, `no-new-privileges`, each root exception listed and checked | [Hardening](security.md#hardening-applied-to-the-stack) |
| Improper certificate validation (CWE-295) | The estate's clients verify against its own CA, with the exceptions listed below | [ADR-0086](adr/0086-serve-the-ingest-ports-over-tls-under-the-estate-ca.md) |
| Download of code without an integrity check (CWE-494) | Images pinned by digest; actions locked by commit in `actions.lock`; Python and Ansible dependencies pinned; packages a local Dockerfile installs come from the snapshot its base names ([ADR-0184](adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md)), or from PyPI pinned by hash for `opencanary` | [ADR-0170](adr/0170-lock-every-workflows-actions-in-actions-lock.md), `scripts/check_image_pins.py` |
| Use of unmaintained or vulnerable components (CWE-1104) | Dependabot; `cve-scan.yml`, `digests.yml` and `eol-watch.yml` every week; `cve-scan.yml` builds each local Dockerfile and scans the result | [`.github/OVERVIEW.md`](../.github/OVERVIEW.md) |

## Where the case is weak

An assurance case that claims everything is not believable. These are the
known gaps, each written down where it is owned:

- **SNMPv3 authenticates with HMAC-SHA-1** on the devices that support no
  stronger option yet, and pfSense still answers SNMPv2c on its own segment
  ([Why SNMPv2c is still a weak point](security.md#why-snmpv2c-is-still-a-weak-point)).
- **Some third-party TLS connections skip certificate verification.** The
  estate's own clients all verify; since
  [ADR-0183](adr/0183-verify-the-velociraptor-gui-against-its-own-ca.md) that
  includes Caddy's proxies to Velociraptor's GUI. Four third-party
  components do not: the blackbox exporter's module for self-signed expiry
  probes, Home Assistant's MikroTik integration
  ([Home Assistant reads the switch without verifying it](security.md#home-assistant-reads-the-switch-without-verifying-it)),
  its LG webOS integration, which also follows any URL the TV returns
  ([ADR-0097](adr/0097-reach-the-lg-tv-from-home-assistant-and-wake-it-across-the-vlan.md)),
  and Packer's WinRM communicator while it builds the Windows template on
  VLAN 30: the template's certificate is minutes old and there is nothing to
  verify it against, so TLS keeps the build password from a passive listener
  but not from one in the middle (`packer/windows.pkr.hcl`,
  [#846](https://github.com/Gerrrt/HomeLab/issues/846)).
- **Wealthfolio's custom price provider would fetch any URL**, private
  addresses included, and no setting turns that off. The counter is a
  practice, not a control: no custom provider is created, and only a
  signed-in client could create one, so the exposure is the one household
  password
  ([Wealthfolio fetches prices from `trinity`](security.md#hardening-applied-to-the-stack),
  [ADR-0177](adr/0177-add-wealthfolio-to-the-sensitive-tier-for-investments.md)).
- **A locally built image's packages wait for a bump.** `cdrip` and
  `probe` install from the archive snapshot their pinned base names, so a
  fix released after the base was built is reported by the weekly scan but
  lands only when Dependabot moves the base ([ADR-0184](adr/0184-install-built-images-packages-from-the-snapshot-their-base-names.md)).
  `opencanary` installs its Python packages from PyPI, each pinned by hash
  in its `requirements.txt`, so a fix to one of them lands when Dependabot
  moves that pin, and a fix to the slim base's own packages when it moves
  the base.
- **One maintainer.** A compromised GitHub account can open and merge a pull
  request, and `converge` will deploy it; the record of every deployment is
  the compensating control ([`scripts/converge.sh`](../scripts/converge.sh)).
  Continuity of the GitHub project is the open `access_continuity` item in
  [`GOVERNANCE.md`](../GOVERNANCE.md#continuity).
- **Accepted residuals**, each with its reason, are in
  [`SECURITY.md`](../SECURITY.md#known-exposure).
