# Getting started

This page gets the repository onto your machine and runs the same checks CI
runs. It does not deploy anything: deploying needs the age key that decrypts
the secrets, and that key exists only with the estate's owner.

## What you need

- `git` and `python3`.
- Docker with the compose plugin, for the configuration checks.
- About 40 GB of free disk for the full suite, because it pulls the image of
  every stack. With less, run the documentation checks below and let CI do
  the rest.

## Clone it

```sh
git clone https://github.com/Gerrrt/HomeLab.git
cd HomeLab
make help
```

`make help` lists every target with one line on what it does. The ones that
change a running host (`up`, `down`, `converge` and the like) do nothing
useful without the secrets, and are not for a reader's machine.

## Run the checks

The whole suite, as CI runs it, less the checks that need CI's runners:

```sh
make validate
```

For a documentation-only change, the two checks that matter most are quicker
and need no images:

```sh
python3 scripts/check_docs.py
./scripts/lint.sh
```

`check_docs.py` is the one that holds the prose to the configuration: counted
claims, inventory tables, firewall posture, relative links and their
headings. `lint.sh` runs every linter the repository uses: shellcheck, ruff,
yamllint, markdownlint, actionlint, zizmor and the rest. A linter that is
not installed is reported as a skip, and a skip has not passed: CI runs the
same script with `--require-all`, where a missing tool is a failure.

## Find your way around

- The [repository layout](../reference/repository-layout.md) says what each
  top-level directory holds.
- [Where the truth lives](../reference/where-the-truth-lives.md) says which
  document is the authority for which fact.
- Most directories with more in them than their name says have a README of
  their own, and the scripts directory's README lists every script by purpose with
  the `make` target that runs it.

## Building the first deploy

The repository's README and the deploy runbook cover a first deploy end to
end: create the age keypair and the encrypted secrets file, create the
private CA and a certificate for each service that needs one, run
`make validate`, then `make up`. The certificate step takes the service's
name, address and alias as arguments:

```sh
make certs ARGS=--ca
make certs ARGS="--host <service-name> --ip <service-address> --dns <alias>"
```

After the first deploy a host deploys itself, as
[Operating it](operating.md) describes.
