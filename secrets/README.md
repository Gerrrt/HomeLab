# Secrets

[![SOPS](https://img.shields.io/badge/SOPS-6f42c1?style=plastic)](https://github.com/getsops/sops)
[![age](https://img.shields.io/badge/age-6f42c1?style=plastic)](https://github.com/FiloSottile/age)

Secrets are encrypted with [SOPS](https://github.com/getsops/sops) using an
[age](https://github.com/FiloSottile/age) key, committed in encrypted form, and
decrypted only in memory at deploy time.

| File | In this repo? | Encrypted? | Contains |
| --- | --- | --- | --- |
| `observability.example.yaml` | yes | no | Key names and placeholder values |
| `observability.sops.yaml` | yes — created by `make secrets-init`, committed encrypted | **yes** | Real credentials |
| `~/.config/sops/age/keys.txt` | **never** | n/a | The private key |

Every stack under `stacks/` has an example here in the same shape, except
two. `stacks/media` has none by decision:
[`docs/security.md`](../docs/security.md) § Secrets says why. `stacks/wiki`
has none because its one secret, the database role's password, lives in a
file on `oracle` readable by uid 1000 alone, and never passes through SOPS:
[its README](../stacks/wiki/README.md#the-one-secret) says where and why.

One stack runs as two instances. `bloodhound.*` are `eden`'s, and
`fimbulwinter.example.yaml` and `fimbulwinter.sops.yaml` are the second
instance's, made with `make secrets-init STACK=bloodhound INSTANCE=fimbulwinter`
([ADR-0213](../docs/adr/0213-give-the-range-its-own-bloodhound-guest-and-ship-zips-to-it.md)):
a file named after `INSTANCE` takes the place of the stack's own name.

**Two files belong to no stack: `tofu.*` and `gjallarhorn.*`.** Nothing renders
either.

`tofu.sops.yaml` is the escrow
copy of `tofu/`'s state passphrase and its guest identities file
([ADR-0076](../docs/adr/0076-provision-lab-guests-with-opentofu-and-encrypt-its-state-from-the-first-apply.md)),
encrypted on `phoenix` to the backup rule's two keys, the operator's on
`desktop-02` and the offline medium's ([ADR-0206](../docs/adr/0206-encrypt-the-backups-to-keys-no-host-holds.md)),
so `prometheus`'s key does not open it. `phoenix` holds no
age key, so it can write the file and cannot read it.
`tofu.example.yaml` documents its two keys.

`gjallarhorn.sops.yaml` holds the durable Sliver server's operator config, and
its WireGuard key once the first redirector exists
([ADR-0214](../docs/adr/0214-run-a-durable-sliver-team-server-behind-cloud-redirectors.md)).
It was made on `gjallarhorn` with `make secrets-init STACK=gjallarhorn`, to that
guest's key alone, and has been in the repository since 2026-12-24
([`build-gjallarhorn.md`](../docs/runbooks/build-gjallarhorn.md) §2).

**One encrypted file is never committed: `scratch.sops.yaml`.** It is encrypted
to the key of `diabolos`, a guest destroyed after every investigation
([ADR-0071](../docs/adr/0071-run-disposable-investigations-on-a-guest-that-is-destroyed.md)).
Committing it would put ciphertext for a dead key in git, and a change to
`.sops.yaml` with it, once per incident. `.gitignore` keeps it out, and the
`scratch` rule's placeholder stays in git permanently.

> What is committed is ciphertext: the values are encrypted to the age
> recipients listed in [`.sops.yaml`](../.sops.yaml), and the key names are left
> in plaintext on purpose, so the set of required credentials is discoverable
> without holding a decryption key.
>
> On a host that holds none of those private keys, `make render` fails at
> decryption rather than starting the stack with defaults. To bring a second
> host in, run `make secrets-init` there to generate its keypair, bring back the
> public half it prints, and add it here:
>
> ```bash
> make secrets-add-recipient PUBKEY=age1...
> ```
>
> That writes the key into the `creation_rule` this stack's file already uses —
> resolved from the file's own recipients, so it cannot land in another stack's
> rule — and re-keys in the same run. `secrets-init` refuses to overwrite an
> existing encrypted file, and `secrets-add-recipient` refuses a key whose
> private half is already on this host.
>
> A recipient that is a *backup* rather than a host follows the same procedure
> and one extra rule: generate it where it will live, never here.
> [ADR-0024](../docs/adr/0024-hold-a-second-age-recipient-and-prove-each-one-separately.md)
> and [`back-up-the-age-key.md`](../docs/runbooks/back-up-the-age-key.md) cover
> why the estate keeps more than one and how each is proved separately.

## Why encrypted-in-git rather than a gitignored `.env`

A gitignored `.env` keeps secrets out of the repository, but it also keeps them
out of any backup, review or history. When the host dies, the secrets die with
it, and nothing records that a value ever changed.

Committing them encrypted keeps one copy alongside the config it belongs to.
`git log -p secrets/observability.sops.yaml` shows *when* a credential rotated
without showing what it rotated to: SOPS encrypts values and leaves keys in
plaintext.

The tradeoff is that the ciphertext is public. It is only as strong as age's
X25519 encryption and the secrecy of the private key — so the private key never
enters the repository, and losing it means re-keying every secret rather than
recovering them.

## First-time setup

```bash
make secrets-init
```

This generates an age keypair at `~/.config/sops/age/keys.txt`, writes the
public half into `.sops.yaml`, and encrypts `observability.example.yaml` into
`observability.sops.yaml` for you to fill in.

**Back up `~/.config/sops/age/keys.txt` somewhere outside this machine.**
Without it the encrypted file is unrecoverable — not "reset with some effort",
but gone, with every secret in it re-entered by hand on four devices. The
procedure, and the way to prove the backup actually decrypts, are in
[`docs/runbooks/back-up-the-age-key.md`](../docs/runbooks/back-up-the-age-key.md):

```bash
make secrets-verify-backup KEY=/path/to/the/copy
```

## Editing

```bash
make secrets-edit
```

Decrypts to a temporary file, opens `$EDITOR`, re-encrypts on save.

The target runs [`scripts/secrets-edit.sh`](../scripts/secrets-edit.sh) rather
than `sops` directly, because "the plaintext never lands on disk" is only true
once the editor has been told not to keep its own copy. A vim or neovim with
`undofile` set writes the buffer into a permanent undodir that sops does not
shred — which is how three live SNMP community strings came to be sitting in
`~/.local/state/nvim/undodir/` on the monitoring host. The script disables undo
files, swap files, backups and viminfo/shada for that one invocation. Set
`SECRETS_EDITOR` to override it, and read the script's header first.

## How they reach the containers

`scripts/render-config.sh STACK` runs before `docker compose up`. It decrypts
this file, exports the values as environment variables, and writes only what
that stack needs:

- `stacks/<stack>/.env`, with each value compose interpolates in that stack.
  The names are the script's `COMPOSE_VARS` list: the Grafana admin pair and
  the image renderer's token, the speedtest app key, the per-host
  `INGEST_TOKEN_*` values, the sensitive tier's service passwords, keys
  and Glance settings, the SOC stack's Wazuh indexer password, and
  BloodHound's three keys. A name with no value in that stack's SOPS file is left
  out;
- `snmp-exporter/.rendered/snmp.yaml`, from `snmp.yaml`'s `${SNMP_*}`
  credential placeholders, which is what the container mounts;
- one file per notification channel in `alertmanager/.rendered/`:
  `webhook_url`, `urgent_url`, `security_url`, `heartbeat_url`, the ntfy.sh
  pair `urgent_external_url` and `security_external_url`, and `ntfy_token`.
  Alertmanager does not expand environment variables and reads each through
  `url_file` or `credentials_file`;
- `probe/.rendered/credentials.json`, the login probe's accounts (ADR-0163),
  only when their `PROBE_*` keys are present;
- for the SOC and scratch stacks, both on Wazuh 5.0
  ([ADR-0219](../docs/adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md),
  [ADR-0233](../docs/adr/0233-cut-odin-over-to-wazuh-5.md)),
  one file per component in `wazuh/credentials/.rendered/`: `dashboard.env`,
  `indexer.env` and `manager.env`, and for the SOC also `authd.pass`, the
  enrolment password;
- for the same two stacks, `velociraptor/.rendered/initial_admin_password`,
  which Velociraptor reads on its first start only;
- for the sensitive stack, the trust bundles in `.rendered/` that Glance and
  Home Assistant check the ingest proxy against. Those hold certificates, not
  secrets, and come from `scripts/render-trust-bundles.sh`.

All of them are gitignored, and each secret is written to exactly one of them,
except that a Wazuh 5.0 password two components share is written to each of
those components' files. Nothing writes a secret into a tracked file.

## Rotating

See [`docs/runbooks/rotate-snmp-community.md`](../docs/runbooks/rotate-snmp-community.md).
`make gen-secret` produces letters and digits, which every consumer in this
repo accepts except three that also require a symbol, added by hand: the Wazuh
API password, scratch's Wazuh 5.0 passwords and BloodHound's first admin
password (the soc, scratch and bloodhound examples say which symbols). `make snmp-verify` confirms a rotation landed without putting the community into
your shell history.

Which devices are actually rotated is recorded in
[`docs/security.md`](../docs/security.md#known-exposure), not here. One place to correct when it changes
is the only arrangement that survives the next rotation.

> **Note on this repository's history.** Earlier commits contained a plaintext
> SNMP community string shared across all four devices, and encrypted TLS
> private keys. Both must be treated as compromised regardless of the current
> file contents — removing a secret in a later commit does not remove it from
> git history. See
> [`docs/runbooks/purge-git-history.md`](../docs/runbooks/purge-git-history.md).
