# Contributing

This repository configures one home network and is run by one maintainer.
Reports and suggestions are welcome from anyone; pull requests are welcome
too, and are held to the same rules as the maintainer's own.

## Reporting

- **A vulnerability, a leaked credential or a misconfiguration** goes
  privately, as [`SECURITY.md`](SECURITY.md) describes. Never in a public
  issue.
- **Anything else** is an [issue](https://github.com/Gerrrt/HomeLab/issues/new/choose),
  on the bug form or the change form. Issues are public, searchable and
  answered in English.

## Changing something

1. **Start from a fresh `main`.** The documents move daily.
2. **One change per pull request**, linked to its issue. `main` takes changes
   only by pull request, squash-merged, and only once the six required
   checks pass: *Lint*, *Validate configs*, *Boot hardened services*,
   *Secret scan*, *No close keyword in prose* and *Human read*, which
   passes a risky path only once the owner has added the `human-read` label
   ([`.github/OVERVIEW.md`](.github/OVERVIEW.md)).
3. **Fill in the four sections** of
   [`.github/pull_request_template.md`](.github/pull_request_template.md):
   what changed, why, the blast radius and what you ran.
4. **Run `make validate`** before you push. It is the suite CI runs, less the
   checks that need CI's runners. It pulls every stack's images, so it needs
   about 40 GB of disk; with less, run `python3 scripts/check_docs.py` and
   `./scripts/lint.sh` and let CI do the rest. A check that was skipped has
   not passed: say which.

## What a change must carry

- **Tests with new behaviour.** A new checker under `scripts/` ships with a
  `--self-test` and fixtures that fail it, and `scripts/self-tests.sh` must
  find it. Python line coverage under `scripts/` may not fall below its
  floor in `scripts/coverage-floors.json`, and a gain of two points or more
  must be kept with `make coverage-floor` (ADR-0179). A new Python
  suite also records its mutation score's floor in
  `scripts/mutation-floors.json`; a weekly run measures every suite, and one
  under its floor fails it (ADR-0197, ADR-0225). A new alert rule ships with a `promtool` test. A fix for something
  a check missed adds the case that would have caught it.
- **Clean lint.** [`scripts/lint.sh`](scripts/lint.sh) runs shellcheck, ruff,
  yamllint, markdownlint, ansible-lint, actionlint, zizmor and the rest; CI
  runs it with `--require-all` and fails on any finding.
- **True documents.** A fact that changes is changed in every current-state
  document that states it, in the same pull request. Records are never
  rewritten: a changelog entry is a new file in
  [`docs/changelog.d/`](docs/changelog.d/README.md), and a changed decision
  is a new ADR in [`docs/adr/`](docs/adr) that supersedes the old one.
- **No secrets.** A credential goes only in `secrets/*.sops.yaml`, encrypted.
  gitleaks scans every pull request and the whole history. Read
  [`docs/security.md`](docs/security.md#what-this-repository-deliberately-does-not-publish)
  before writing anything about the network or the house.
- **Pinned versions.** An image version lives only in its stack's
  `compose.yaml`, by digest, or in a digest-pinned `FROM`; prose never pins
  one.

## Coding standards

Each language follows a published style guide, and a tool enforces it. A
contribution must pass the tool; [`scripts/lint.sh`](scripts/lint.sh) runs
them all, and CI fails on any finding.

| Language | Style guide | Enforced by |
| --- | --- | --- |
| Python | [PEP 8](https://peps.python.org/pep-0008/), at 120 columns, with bugbear and pyupgrade rules | `ruff check` and `ruff format --check`, configured in [`ruff.toml`](ruff.toml) |
| Shell (bash) | [ShellCheck's rules](https://www.shellcheck.net/wiki/), every one on | `shellcheck`, configured in [`.shellcheckrc`](.shellcheckrc) |
| YAML | yamllint's default rules, at 120 columns | `yamllint --strict`, configured in [`.yamllint.yaml`](.yamllint.yaml) |
| Ansible | ansible-lint's `production` profile | `ansible-lint`, configured in `ansible/.ansible-lint` |
| HCL (OpenTofu, Packer) | the canonical format of each tool | `tofu fmt -check` and `packer fmt -check` |
| GitHub Actions | actionlint's checks, and zizmor's security rules | `actionlint`, `zizmor` |
| Markdown | markdownlint's rules, line length excepted | `markdownlint-cli2`, configured in [`.markdownlint-cli2.yaml`](.markdownlint-cli2.yaml) |
| Every file | indentation, line endings and final newline | `editorconfig-checker`, configured in [`.editorconfig`](.editorconfig) |

**An exception is rare and made where it applies.** A `# noqa` or
`# shellcheck disable=` names the rule's code beside what it excuses, so a
reviewer can judge it and a later tool can find it. A new one also says why
the rule does not apply there.

[`CLAUDE.md`](CLAUDE.md) holds the same rules at more length, written for an
AI session but true for anyone.
