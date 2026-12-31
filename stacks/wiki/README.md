# Wiki stack

[![host: oracle](https://img.shields.io/badge/host-oracle-30363d?style=plastic)](../../docs/network.md#winterfell--vlan-99--management)
[![VLAN 99: Winterfell](https://img.shields.io/badge/VLAN%2099-Winterfell-f85149?style=plastic)](../../docs/network.md#winterfell--vlan-99--management)
![status: live](https://img.shields.io/badge/status-live-2ea043?style=plastic)
[![Wiki.js](https://img.shields.io/badge/Wiki.js-1976D2?style=plastic&logo=wikidotjs&logoColor=white)](https://js.wiki)
[![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=plastic&logo=postgresql&logoColor=white)](https://www.postgresql.org)
[![Docker Compose](https://img.shields.io/badge/Docker%20Compose-2496ED?style=plastic&logo=docker&logoColor=white)](https://docs.docker.com/compose/)

The Lemmiwinks wiki: Wiki.js and its Postgres, on `oracle` (`10.0.99.30`,
VLAN 99). It is the middle of [ADR-0011]'s three documentation tiers, the one
the household reads, on the host [ADR-0015] ratified for it. It has run there
since 2025-11-12, created by hand with `docker run` and described by nothing
until this directory ([#251]).

| Service | Container | Port | Purpose |
| --- | --- | --- | --- |
| caddy | `wiki-caddy` | 443 (https), and 80, which only redirects to it; to the segment and to Hicks | TLS in front of Wiki.js, at `https://lemmiwinks.matrix.elysium`, on a leaf from the estate's CA ([ADR-0082]) |
| app | `wiki-app` | none (3000, to Caddy) | Wiki.js 3 ([ADR-0108]) |
| db | `wiki-db` | none | Postgres 17, the wiki's only state |
| bootstrap-guard | `wiki-bootstrap-guard` | none | One-shot: refuses to let `app` start on an empty database without the bootstrap admin ([#1435](https://github.com/Gerrrt/HomeLab/issues/1435)), then exits 0, so `docker ps -a` shows it exited |

## Deploying a change

`make up STACK=wiki` does **not** work on `oracle`. It renders a secrets file
this stack does not have, and `oracle` holds no age identity and must not get
one: [ADR-0015] put the estate's ciphertext there on the condition that no key
which opens it sits beside it. Nor does `homelab-converge` reach it: the agent
pulls on `prometheus`, `trinity` and `smaug` only, each its own stack, and
ends in `make up` or, on `smaug`, its stand-in ([ADR-0021]).
[ADR-0082] records why this stays a hand step and what would move it.

A change reaches `oracle` from a checkout of this repository, and only once
its commit is proved signed by the same key, by the same comparison, that
`scripts/converge.sh` demands on its hosts. Nothing on `oracle` pulls from
`main` on its own, so a Dependabot bump merged here is deployed by this, or
not at all. It is three steps, because the second needs the commit the first
fetched.

**1. Fetch, from the canonical URL, and name the commit.** Not `origin`,
which is whatever the checkout's config says; `converge.sh` fetches the
canonical URL for the same reason. `FETCH_HEAD` is that commit, and the full
SHA printed is what the next two steps are about:

```bash
cd /opt/wiki/HomeLab && git fetch https://github.com/Gerrrt/HomeLab.git main && git rev-parse FETCH_HEAD
```

**2. Check that commit's CI.** `Lint`, `Validate configs`, `Boot hardened
services` and `Secret scan` must each read `completed success`. The ruleset
already demands it before a merge, and `converge.sh` asks again on its hosts
rather than trust one setting ([#833]); here a human reads the answer. The
query is anonymous, as `converge.sh`'s is:

```bash
curl -fsS -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/Gerrrt/HomeLab/commits/$(git -C /opt/wiki/HomeLab rev-parse FETCH_HEAD)/check-runs?per_page=100&filter=latest" | python3 -c 'import json, sys; [print(r["name"], r["status"], r["conclusion"]) for r in json.load(sys.stdin)["check_runs"] if (r.get("app") or {}).get("slug") == "github-actions"]'
```

Anything else (a failure, a check still running, one missing) is not a
deploy. Wait, or find out why.

**3. Verify it, move to exactly it, and deploy it.** Set `SHA` to what step 1
printed:

```bash
cd /opt/wiki/HomeLab && SHA=<the SHA from step 1> && test -z "$(git status --porcelain)" && test "$(git symbolic-ref --short HEAD)" = main && git verify-commit "$SHA" && test "$(git log -1 --format=%GF "$SHA")" = 968479A1AFF927E37D1A566BB5690EEEBB952194 && git merge --ff-only "$SHA" && test "$(git rev-parse HEAD)" = "$SHA" && docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d
```

Each `&&` is a refusal, and each closes a different way to deploy something
that was not verified:

- **`git status --porcelain` empty.** An edit or an untracked file in the
  checkout would otherwise ride along with a verified commit. A dirty tree
  is a hard stop for `converge.sh` too.
- **`main` checked out.** The fast-forward moves the branch that is checked
  out, and only `main` is meant to be deployed from.
- **`verify-commit`** fails on a missing or bad signature.
- **The fingerprint test** is the one that matters. A signature names its own
  key id, and `%GF` is empty unless gpg verified it, so comparing it to the
  pin asserts both "verified" and "by GitHub's web-flow key".
- **`--ff-only`** refuses a history that is not a descendant of the one
  deployed.
- **`HEAD` equal to the verified SHA** catches the case `--ff-only` lets
  through: a checkout already *ahead* of it, with a local commit nobody
  signed. The merge says "Already up to date" and succeeds, and only this
  test notices that what compose would run is not what was verified.

**When the commit changed `stacks/wiki/Caddyfile`, recreate Caddy as well.**
The Caddyfile is a single-file bind mount, the fast-forward replaced the file,
and `up -d` leaves a container whose definition did not change running on the
old inode, so the running Caddy keeps the old config. The estate's `make up`
does this for its stacks ([#355](https://github.com/Gerrrt/HomeLab/issues/355)); here it is by hand:

```bash
cd /opt/wiki/HomeLab && docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d --force-recreate caddy
```

Until 2026-10-07 this was a `curl` of `compose.yaml` from
`raw.githubusercontent.com`, which pinned the images by digest and pinned
nothing about the file that named them ([#847]).

`/opt/wiki/.env` is a copy of [`.env.example`](.env.example), made once and
kept outside the checkout, so `git status` there stays clean. It holds paths
and nothing secret. Compare it with `.env.example` after a deploy that changed
that file.

### Setting up the checkout, once

As `atropos` on `oracle`. Import the key and check it is the one meant, as
[`converge-the-host.md`](../../docs/runbooks/converge-the-host.md#import-githubs-signing-key)
does on `prometheus`:

```bash
curl -fsSL https://github.com/web-flow.gpg | gpg --import
```

```bash
gpg --fingerprint 968479A1AFF927E37D1A566BB5690EEEBB952194
```

Then clone over https, which needs no credential, and keep the existing
`.env`:

```bash
git clone https://github.com/Gerrrt/HomeLab.git /opt/wiki/HomeLab
```

The compose project is named `wiki` by the file, not by its directory, so
the first `up` from the checkout adopts the running containers and volumes
rather than creating a second set. The old `/opt/wiki/compose.yaml` is then
unused; remove it so nothing runs from it by habit.

### Denying the containers swap, once

`memswap_limit` equal to `mem_limit` lasts only until the next
`systemctl daemon-reload`, so systemd has to hold the limit itself. After step 3
has brought the checkout to a verified commit, install the drop-in. It asks for
the sudo password and restarts nothing:

```bash
cd /opt/wiki/HomeLab && sudo scripts/install-host-units.sh --install --profile wiki
```

It ends with `PASS none of the N running containers may swap`. It covers every
container on `oracle`, the Alloy agent's two included. The host's own processes
keep the swap file. To check it later:

```bash
cd /opt/wiki/HomeLab && scripts/install-host-units.sh --check
```

### The host's SSH, once

`oracle` holds every off-host copy, and nothing in this repository manages
its sshd. Ubuntu's install leaves password logins on. Turn them off, along
with root login and X11 forwarding. The file sorts before
`50-cloud-init.conf`, and sshd keeps the first value it reads. First check
that your key works, or this locks you out of SSH. The laptop's own console
still works if it does:

```bash
printf '%s\n' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' 'PermitRootLogin no' 'X11Forwarding no' | sudo tee /etc/ssh/sshd_config.d/10-oracle-baseline.conf >/dev/null
```

```bash
sudo sshd -t && sudo systemctl reload ssh && sudo sshd -T | grep -E '^(passwordauthentication|kbdinteractiveauthentication|permitrootlogin|x11forwarding) '
```

All four lines should end in `no`. From another host,
`ssh -o PreferredAuthentications=none atropos@10.0.99.30` should be refused
with `Permission denied (publickey)` alone. The backup pushes from
`prometheus` and `trinity` log in by key and are not affected.

Then limit each key in `~atropos/.ssh/authorized_keys` to the hosts it comes
from. Put the options in front of the key's line:

| Whose key | Options in front of it |
| --- | --- |
| The jobs' key on `prometheus`, `robo`'s `~/.ssh/id_ed25519_jobs` ([ADR-0152](../../docs/adr/0152-give-prometheuss-jobs-a-key-of-their-own.md)): the firewall, switch, volume and NAS copies, and the wiki's nightly `pg_dump` pull | `restrict,from="10.0.99.20",command="/usr/local/bin/homelab-backup-gate prometheus"` |
| `trinity`'s backup key (the sensitive tier's sets and Immich's library) | `restrict,from="10.0.99.40",command="/usr/local/bin/homelab-backup-gate trinity"` |
| An operator key on Hicks | `from="10.0.50.0/24",no-agent-forwarding,no-X11-forwarding,no-user-rc` |

A key that logs in from anywhere else is refused, and sshd's journal says
why. The two backup keys run only `homelab-backup-gate`
([ADR-0204](../../docs/adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)),
which lists, reads and adds backups, runs the three wiki-dump verbs for
`prometheus`'s key, and deletes nothing. The remote path's tunnel reaches
the lab, not VLAN 99, so the Hicks pin locks no one out.

### Pin the backup keys to the gate, once

Until this is done, the two backup keys are only limited by `from=`, and a
host that holds one can delete every copy on `oracle`. Every command below is
typed on the Mac, in a checkout at `main`, unless the step says otherwise.

1. Install the gate. It asks for `atropos`'s sudo password once:

   ```bash
   scripts/install-backup-gate.sh
   ```

   It ends with `PASS installed /usr/local/bin/homelab-backup-gate`.

2. Print the two options lines:

   ```bash
   scripts/install-backup-gate.sh --keys
   ```

3. On `oracle`, as `atropos`, keep a copy of the file, then open it:

   ```bash
   cp ~/.ssh/authorized_keys ~/.ssh/authorized_keys.before-gate && nano ~/.ssh/authorized_keys
   ```

   On the line ending `prometheus-jobs`, replace everything before
   `ssh-ed25519` with the first options line from step 2. On the line ending
   `trinity backups`, replace everything before `ssh-ed25519` with the
   second. Leave every other line alone. Save with Ctrl-O, Enter, then exit
   with Ctrl-X. sshd reads the file at each login, so nothing restarts.

4. Prove each key, from the host that holds it. On `prometheus`:

   ```bash
   cd ~/code/Gerrrt/HomeLab && scripts/install-backup-gate.sh --check
   ```

   Then on `trinity`, in its checkout:

   ```bash
   scripts/install-backup-gate.sh --check
   ```

   Each prints two `PASS` lines, the second
   `this key is pinned to the gate: a shell command was refused`. That
   refusal also pages `BackupGateRefusedRequest`, once for each host. That is
   the alert proving itself, and it resolves after 10 minutes.

5. Prove the jobs still work, on `prometheus`:

   ```bash
   cd ~/code/Gerrrt/HomeLab && make backup-firewall && make backup ARGS=--list && make backup-wiki
   ```

   The firewall export ends `verified ... byte-identical to the local copy`
   and `retention on atropos@10.0.99.30 is its own timer's`. The volume list
   shows the sets on `oracle`, each `complete`. The wiki dump writes a set.
   Then on `trinity`, in its checkout:

   ```bash
   make backup STACK=sensitive ARGS=--list
   ```

   It shows `trinity`'s sets on `oracle`, each `complete`.

6. Install oracle's own retention timer, from the Mac. It asks for the sudo
   password again:

   ```bash
   make install-agent-collectors AGENT=atropos@10.0.99.30 ARGS='--only backup-retention'
   ```

   Then, on `oracle`, see what it would delete, and run it once:

   ```bash
   sudo /usr/local/bin/homelab-backup-gate --retention --dry-run
   ```

   ```bash
   sudo systemctl start homelab-backup-retention.service && journalctl -u homelab-backup-retention.service -n 20 --no-pager
   ```

   The last line is `retention: N deleted`. On the first run N can be large,
   because each area now keeps by age, and older copies the clients kept by
   count go.

**The way back**, if a backup job fails after step 3: on `oracle`, as
`atropos`, put the old file back. The gate stays installed and does no harm.

```bash
cp ~/.ssh/authorized_keys.before-gate ~/.ssh/authorized_keys
```

The clients keep working without the pin, because they send the same
`homelab-backup-gate` verbs to the shell. Only the deletes stop: until the pin
is back, no one ages out the copies on `oracle` except the timer in step 6.

UFW limits `22` to the same sources, so a wider rule on `morpheus` still
reaches only those hosts. It cannot do the same for `80` and `443`, because
Docker publishes them past UFW:

```bash
sudo ufw allow from 10.0.99.20 to any port 22 proto tcp && sudo ufw allow from 10.0.99.40 to any port 22 proto tcp && sudo ufw allow from 10.0.50.0/24 to any port 22 proto tcp && sudo ufw delete allow 22/tcp && sudo ufw status numbered
```

## TLS

Caddy serves the wiki on 443 with a leaf from the estate's CA, and answers
80 with a `308` to the same path on 443, so the http name printed on the card
still lands somewhere ([ADR-0023]). Wiki.js is not published at all. A login
posted to port 80 is redirected before it reaches anything that reads it
([ADR-0082], [#847]).

**Issue the leaf on `prometheus`**, where the CA's key lives and stays
([ADR-0043]):

```bash
make certs ARGS="--host lemmiwinks.matrix.elysium --dns oracle.matrix.elysium --ip 10.0.99.30"
```

The IP SAN is not optional: blackbox probes the address as well as the name,
and so does anyone who types `10.0.99.30`. Carry the two files across, and
never `certificates/*`. From the Mac, not from `prometheus`: `prometheus`'s
key on `oracle` reaches only the backup gate
([ADR-0204](../../docs/adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)),
so the files pass through the Mac's two sessions without touching its disk:

```bash
ssh prometheus cat code/Gerrrt/HomeLab/certificates/lemmiwinks.matrix.elysium.pem | ssh atropos@10.0.99.30 'umask 022 && cat > /tmp/cert.pem' && ssh prometheus cat code/Gerrrt/HomeLab/certificates/lemmiwinks.matrix.elysium-key.pem | ssh atropos@10.0.99.30 'umask 077 && cat > /tmp/key.pem'
```

**Then on `oracle`**, into the directory `.env` names:

```bash
sudo install -d -o 1000 -g 1000 -m 0750 /etc/wiki/tls && sudo install -o 1000 -g 1000 -m 0644 /tmp/cert.pem /etc/wiki/tls/cert.pem && sudo install -o 1000 -g 1000 -m 0640 /tmp/key.pem /etc/wiki/tls/key.pem && rm /tmp/cert.pem /tmp/key.pem
```

```bash
cd /opt/wiki/HomeLab && docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d --force-recreate caddy
```

**The cutover from http, once.** In this order, so nothing points at a port
before it answers:

1. On `morpheus`, add a Hicks pass to `10.0.99.30` on `443/tcp` beside the
   existing `80/tcp` one, then `make backup-firewall` and the row in
   [`network.md`](../../docs/network.md#hicks--vlan-50--trusted).
2. Set up the checkout and the leaf above, then deploy. `wiki-app` gives up
   80 and `wiki-caddy` takes 80 and 443 in the same `up`.
3. In Wiki.js, **Administration → General → Site URL** becomes
   `https://lemmiwinks.matrix.elysium`. Wiki.js builds absolute links and
   its login redirects from it.
4. From `prometheus`, probe both targets through the live exporter before
   the targets file is trusted, the way its header asks. Both, because they
   fail differently: the name tests the resolver, the SNI and the leaf's DNS
   SAN; the address tests `default_sni` and the IP SAN. Each must print
   `probe_success 1` and `probe_http_status_code 200`. The exporter is not
   published on the host, so `localhost:9115` there refuses; it is asked from
   inside its own container, as every other probe in
   [`targets/blackbox.yaml`](../observability/prometheus/targets/blackbox.yaml)
   is:

   ```bash
   docker exec blackbox-exporter wget -qO- 'http://localhost:9115/probe?module=http_2xx_lab_ca&target=https://lemmiwinks.matrix.elysium/healthz' | grep -E '^probe_(success|http_status_code|ssl_earliest_cert_expiry)'
   ```

   ```bash
   docker exec blackbox-exporter wget -qO- 'http://localhost:9115/probe?module=http_2xx_lab_ca&target=https://10.0.99.30/healthz' | grep -E '^probe_(success|http_status_code|ssl_earliest_cert_expiry)'
   ```

5. `curl -si -X POST http://lemmiwinks.matrix.elysium/login` from Hicks
   answers `308` with a `Location: https://…`, and nothing else.

**Renewal** is the same three steps, prompted by `TlsCertificateExpiringSoon`
at 30 days. The leaf lasts 825 days. Blackbox reads the expiry off the
handshake it verifies, so the alert watches what is being served, not a file.

**Trusting it.** A device that has not installed `certificates/ca.pem` warns
on every visit. [`generate-certificates.md`](../../docs/runbooks/generate-certificates.md#4-trust-the-ca-where-you-need-it--and-write-down-where)
§4 has the steps for phones, and the table there is where each install is
written down.

## The one secret

`/etc/wiki/.db-secret` on `oracle`: the `wiki` role's password, which Wiki.js
reads itself (`DB_PASS_FILE`). It is owned by uid 1000 and is mode `0400`.
uid 1000 is `node` inside the pinned image and the operator's account on
`oracle`, so the container can read it and no other account can. Until
2026-09-30 it was `0664`, readable by every account on the machine. It is
mounted into the app alone. Postgres reads a password only to initialise an
empty cluster, and see [Restore](#restore) for the one time that happens.

## What was measured under the hardening

Read on 2026-11-09, in a scratch project on `oracle` with the service's
hardening (#1339), on the 3.x release that came before the current pin. Nothing
re-measures it when a bump lands: CI's hardened boot runs the sensitive and soc
stacks, not this one. Re-check it by hand.

- **It runs as `node`, uid 1000,** the same number as the operator's account on
  `oracle`, which is why the secret above can be `0400`.
- **It writes `/wiki/data`, the two volumes the image declares under it,
  `/home/node` and `/tmp`,** and boots read-only with those.
- **It listens on 3000 only.** The image declares 3443, and nothing listens
  there.
- **It has no health route.** `/healthz` is a 404, and any other path that is
  not a page answers 200 with the app shell. The healthcheck uses
  `/_site/<hostname>/favicon`, which proves the app is serving but does not
  query the database. Caddy maps the public `/healthz` to it.
- **Memory.** It peaked at 246 MiB importing the whole wiki, on 14 threads. The
  image's headless Chrome renders pages on the server, when a suggested edit is
  approved or the API's `render` is called. On 2026-11-27, with the app
  resident at 417 MiB, Chrome failed on every page under 512 MiB and rendered
  under 1 GiB (#1457).

## What is backed up, and what is not

**The database, nightly, as a `pg_dump`, pulled off `oracle` by `prometheus`**
([ADR-0065]). [`scripts/backup-wiki.sh`](../../scripts/backup-wiki.sh) runs
on `prometheus` at 04:45 and dumps `wiki-db` over ssh. It checks the stream
is a `pg_dump` as it passes, then encrypts it to the backup keys, the
operator's key on `desktop-02` and the second on the offline medium
([ADR-0206]). `prometheus` cannot open what it wrote. Fourteen sets are kept
in `backups/wiki/`. Nothing on `oracle` stops, and nothing plaintext lands on
either disk. `make verify-backups` re-checks every set each morning without a
key (the recipients in its header and the sha256 its MANIFEST recorded), and
the generic `ScheduledJob*` rules alert if the job fails or stops.

```bash
SOPS_AGE_KEY_FILE=/dev/shm/operator-age-key.txt make backup-wiki ARGS=--prove
```

That command, on `prometheus` with the operator's key brought for one run
([restore-the-stack.md, *Bring the operator's key for one run*][bring-key]),
restores the newest set into a scratch Postgres and counts it against what the
set's MANIFEST recorded. Without the key it stops and says so.

**Nothing else**, by decision. Everything under `/wiki/data` is derived from
the database or from GitHub. `repo/` is the git target's working copy of
`Gerrrt/Lemmiwinks`, on a tmpfs and re-cloned on a recreate, `secure/` holds
the deploy key Wiki.js writes out of the database, and `cache/` holds the icon
and file caches. The `wiki-pgsocket` volume, `db`'s socket directory shared
with `bootstrap-guard`, holds nothing but the socket. That was
rehearsed on 2026-11-09 from that morning's set (#1339): 108 pages, 762 history
rows and 4 accounts came back. The pages are
in GitHub regardless, so what the dump protects is everything else: accounts,
history, navigation and settings.

Wiki.js 3 keeps its tables in the schema `wiki`, where 2.x used `public`.
`backup-wiki.sh` counts with `search_path` set to `wiki` alone, so `--prove`
fails on a 2.x set rather than counting it. One 2.x set, the last taken before
the move to 3.x, is kept out of the rotation in `backups/wiki-2x-final/` on
`prometheus` ([#1398]). Nothing walks or proves it. It is restored by hand,
with `pg_restore`, into a scratch Postgres on a throwaway volume of its own,
read by a separate Wiki.js 2.5.317. Never into `wiki-db` or `pgdata-wiki3`:
[Restore](#restore)'s commands target the live 3.x cluster, and would load
2.x's `public` tables beside 3.x's.

A set holds the git storage target's deploy key, because the database does.
It is ciphertext to the backup keys, which `prometheus` does not hold.

## Restore

A set is `wiki-db.tar.gz.age`, a gzipped `pg_dump -Ft`. Every `docker
compose` on `oracle` below runs in the checkout, `/opt/wiki/HomeLab`, with
the file and the `.env` named as in [Deploying a change](#deploying-a-change).
To put it back:

1. **Onto the running cluster** (a bad edit, or a lost account). Bring the
   operator's key to `prometheus` for one run ([bring-key]), decrypt there,
   and stream the dump to `oracle` **from the Mac**, so the plaintext never
   lands on a disk. `prometheus`'s key on `oracle` reaches only the backup
   gate, which has no restore verb
   ([ADR-0204](../../docs/adr/0204-let-the-backup-keys-add-to-oracle-and-never-delete.md)),
   so the stream passes through the Mac's two sessions, as the certificate
   does in [TLS](#tls):

   ```bash
   ssh prometheus 'age -d -i /dev/shm/operator-age-key.txt code/Gerrrt/HomeLab/backups/wiki/<STAMP>/wiki-db.tar.gz.age | gzip -dc' | ssh atropos@10.0.99.30 docker exec -i wiki-db pg_restore -U wiki -d wiki --clean --if-exists --no-owner
   ```

   ```bash
   ssh prometheus shred -u /dev/shm/operator-age-key.txt
   ```

   Run `docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env stop app` on `oracle` first and `start app` after, so
   Wiki.js does not write between the `--clean` and the load.

2. **Onto an empty volume** (a new disk, or a new host). The role and its
   password are not in a dump, so the cluster must be initialised with the
   password in `/etc/wiki/.db-secret` before the restore. It is passed for one
   `up` and never written down:

   ```bash
   docker volume create pgdata-wiki3
   ```

   ```bash
   WIKI_DB_BOOTSTRAP_PASSWORD="$(cat /etc/wiki/.db-secret)" docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d --wait db
   ```

   ```bash
   docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d --wait db
   ```

   The second `up` recreates `db` without the variable. The cluster is
   initialised and ignores its absence from then on. Then restore as in (1),
   and bring the rest up with the same command and `up -d`.

   Rehearsed for 2.x on `oracle` on 2026-09-30 against a scratch project,
   with this file's hardening: the bootstrap, the restore of a dump of the
   live database (108 pages, 4 users), the app booting read-only and
   healthy, and a page rendering all worked. Not yet rehearsed for a 3.x set.

   In any rehearsal, disable the git storage target in the scratch copy
   before Wiki.js starts on it, so it cannot push to `Lemmiwinks`. On 3.x the
   `db` target cannot be turned off and is left alone:

   ```sql
   update wiki.storage set "isEnabled" = false where module <> 'db';
   ```

## Upgrading

A Wiki.js bump, or a Caddy one, is a Dependabot PR and the deploy above. A Postgres **major**
is not a bump, and Dependabot ignores majors for this stack. It is a restore:
take a set, point `db` at a new empty volume and a new image, and restore
into it as in (2) above. A dump restores into a newer Postgres, and the
on-disk cluster does not.

3.x moves fast: twelve advisories were published in its first nine days of
stable releases, each fixed in the next one. [`wiki-watch.yml`](../../.github/workflows/wiki-watch.yml)
reads them against the pin every Monday, after Dependabot's Sunday PRs, and
keeps one issue open while an advisory affects the pin. An advisory with a
3.x fix is a bump. One with none after 30 days is a decision for a person
([ADR-0108]).

The update companion that ran beside the old container is gone on purpose.
It held the Docker socket and recreated Wiki.js from the floating `2` tag,
outside any compose file, which would undo every pin here the day it worked.

## The move to 3.x

Wiki.js 3 cannot upgrade a 2.x database in place ([ADR-0108]). 2.x, at
2.5.317, exports a `.wkbackup` package, and a fresh 3.x on an empty database
imports it. The new cluster is on its own volume, `pgdata-wiki3`. 2.x's
`pgdata` was left untouched as the rollback, and retired once the household
had written to 3.x ([#1398]). Rehearsed on `oracle` on
2026-11-09 from that morning's set ([#1339]). What the rehearsal found is
written into the steps below.

**Run on `oracle` on 2026-11-10.** `docs/changelog.md` records the counts
and the one thing the steps missed, which step 8 now has. The steps stay as
the procedure for a future major that also has to move by export and import.

**What changes for a reader.** 3.x stores a path with hyphens, lowercased:
`/runbooks/a_machine_died` becomes `/runbooks/a-machine-died`. About 74 of
the 108 pages move, and their old URLs do not redirect. Links inside the wiki
are rewritten by the import. The card names only the host, so it still
works. A bookmark to a deep page does not.

As `atropos` on `oracle`, in the checkout, at a time the household has been
told about. The wiki is down from step 2 until step 4, and nobody but the
person importing should edit it until step 7 is done.

**1. A set, proved.** On `prometheus`:

```bash
make backup-wiki && make backup-wiki ARGS=--prove
```

**2. Freeze 2.x and export it.** Only Administrators can edit pages in 2.x.
Family can read and comment, and anyone can change their own password. So the
freeze is: no administrator edits from here on, and 2.x is stopped the moment
the export is written. The check below then proves nothing changed after it.

1. In 2.x, **Administration → Storage → Git → Force Sync**, then turn the
   target off.
2. Run **Administration → Utilities → Export for Wiki.js 3.x**, with every
   kind ticked. Download the package to the computer that will run the
   import: 3.x reads it in the browser. It holds every password hash and
   TOTP secret. Delete it there once step 6 is done, and from the
   `wiki-data` volume, where 2.x wrote it (`/wiki/data/backup/`), in step 7.
3. Name the package, and stop 2.x at once. It stays stopped: the next `up`
   replaces it with 3.x.

```bash
cd /opt/wiki/HomeLab && docker exec wiki-app ls /wiki/data/backup && docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env stop app caddy
```

Then compare the export's own time, in the package's file name, with the
newest change the database holds. That change must be earlier than the
export. If it is not, start 2.x again and export again:

```bash
docker exec wiki-db psql -U wiki -d wiki -Atqc "select greatest((select max(\"updatedAt\") from pages), (select max(\"updatedAt\") from users), (select max(\"createdAt\") from \"pageHistory\"), (select coalesce(max(\"updatedAt\"), '') from comments))"
```

**3. Keep the deploy key for 3.x.** 3.x does not import module settings, so
the git target is entered again by hand. Its key is in the 2.x database, and
it goes to a file only `atropos` can read, in memory:

```bash
install -m 0600 /dev/null /dev/shm/wiki-git-key && docker exec wiki-db psql -U wiki -d wiki -Atc "select config::jsonb->>'sshPrivateKeyContent' from storage where key='git'" > /dev/shm/wiki-git-key
```

**4. Deploy the merged commit onto a new cluster.** Run
[Deploying a change](#deploying-a-change) steps 1 to 3, but end step 3 at
`test "$(git rev-parse HEAD)" = "$SHA"`, without its `up`. Then create the
volume, initialise the cluster with the database password, and start
Wiki.js 3 with a bootstrap administrator. Each variable is given for one `up`
and never written down. Forgetting them can no longer leave the default
administrator behind: `bootstrap-guard` reads the database before `app`
starts and refuses an empty one unless both are set, since Wiki.js 3 would
otherwise create `admin@example.com` with the password `12345678`
([#1435](https://github.com/Gerrrt/HomeLab/issues/1435)):

```bash
docker volume create pgdata-wiki3
```

```bash
cd /opt/wiki/HomeLab && WIKI_DB_BOOTSTRAP_PASSWORD="$(cat /etc/wiki/.db-secret)" docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d --wait db && docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d --wait db
```

```bash
cd /opt/wiki/HomeLab && read -rs "WIKI_ADMIN_BOOTSTRAP_PASSWORD?bootstrap admin password: " && export WIKI_ADMIN_BOOTSTRAP_PASSWORD WIKI_ADMIN_BOOTSTRAP_EMAIL=bootstrap@lemmiwinks.invalid && docker compose -f stacks/wiki/compose.yaml --env-file /opt/wiki/.env up -d --wait --force-recreate app caddy && unset WIKI_ADMIN_BOOTSTRAP_PASSWORD WIKI_ADMIN_BOOTSTRAP_EMAIL
```

The address is deliberately not a household account's. The import never
writes to the account running it, so a household account used here would
keep the bootstrap password and lose its own. `read -rs` is zsh's form, and
`oracle`'s login shell is zsh.

`--force-recreate` matters for Caddy. Its service definition did not change,
so compose would otherwise leave it running. Its Caddyfile is a single-file
bind mount, and the fast-forward replaced that file, so a running Caddy keeps
the old one: without the `/healthz` mapping, its healthcheck would fail
`--wait`.

**5. Prepare the mirror's branch.** In `Lemmiwinks`, `wikijs-3` starts from
`main` with 2.x's tree removed. 3.x's export then lands on it as renames,
which a PR can review. On top of `main`, it would leave every old
underscore-named file beside its renamed copy. 3.x also refuses a target
branch that does not exist. Everything that starts with a dot, and
`frontmatter.json`, is not a page and is kept. Everything else is a page or
an upload that 3.x writes back:

```bash
cd ~/code/Gerrrt/Lemmiwinks && git fetch -q origin && git worktree add -q -b wikijs-3 .claude/worktrees/wikijs-3 origin/main && cd .claude/worktrees/wikijs-3 && git ls-files | grep -vE '(^|/)\.|^frontmatter\.json$' | xargs git rm -q && git ls-files | wc -l && git commit -q -m "Remove the Wiki.js 2.x tree; Wiki.js 3.x writes it back renamed (HomeLab#1339)" && git push -q -u origin wikijs-3
```

**6. Import, and put back what the import does not carry.** Sign in at
`https://lemmiwinks.matrix.elysium` as the bootstrap administrator. The
rehearsal found each of these:

- **Administration → Utilities → Import from Wiki.js 2.x.** Choose the
  package, tick every kind, and turn on **Overwrite on conflict**. A fresh
  3.x already has a default sidebar, and without it the 2.x navigation is
  skipped. Expect 108 pages, 762 history rows (2.x keeps 44 more, for pages
  it has deleted), and 3 accounts plus Guest.
- **Groups → Guests.** 3.x keeps its own DENY rule here, and the import
  cannot change a built-in group, so a reader who is not signed in would see
  nothing. Replace it with one ALLOW rule for `read:pages`, `read:assets`
  and `read:comments` on every path, as 2.x had.
- **Groups → Family.** 2.x gave it `read:source` and `read:history`
  group-wide. The import carries only page rules, so add both to its rule.
- **Settings.** Leave the site's hostname as `*`. 3.x resolves a site from
  the request's Host. Caddy serves three names (`lemmiwinks.matrix.elysium`,
  `oracle.matrix.elysium` and `10.0.99.30`), and only the wildcard answers
  all of them. Turn on trusting X-Forwarded-* headers, since Caddy is the
  proxy.
- **Storage.** Turn off the locale prefix, the site prefix and "README as
  home", so the files land where `Lemmiwinks` keeps them. Then set the Git
  target: SSH, `git@github.com:Gerrrt/Lemmiwinks.git`, branch **`wikijs-3`**,
  **Sync**, the key from `/dev/shm/wiki-git-key`. Not Push only: 3.x
  describes that mode as a force-push, which could replace step 5's history,
  and nothing else writes to this branch. Run **Add Untracked Changes**.
  The first commit lands on the branch, not on `main`. At the time of
  the move, 3.x's git module ran ssh with `StrictHostKeyChecking=no`
  ([ADR-0108]). Since the bump of 2026-12-28 it keeps the host key it is shown
  on its first connection and refuses any other (GHSA-6jmp-3rwx-w5qv). If
  GitHub ever replaces its key, the target's **Forget Host Key** action clears
  the old one.
- **The branch's tree.** Every page and the upload are back, 109 files
  besides the dotfiles and `frontmatter.json`, and against `main` git sees
  renames, not additions:

  ```bash
  cd ~/code/Gerrrt/Lemmiwinks && git fetch -q origin && git ls-tree -r --name-only origin/wikijs-3 | grep -vcE '(^|/)\.|^frontmatter\.json$' && git diff --stat -M origin/main origin/wikijs-3 | tail -1
  ```

- **Users.** Sign in as the household administrator, and delete the
  bootstrap account.

**7. Check, and clean up.**

```bash
docker exec wiki-db psql -U wiki -d wiki -Atqc "set search_path to wiki; select (select count(*) from pages), (select count(*) from \"pageHistory\"), (select count(*) from users)"
```

```bash
shred -u /dev/shm/wiki-git-key && docker exec wiki-app sh -c 'rm -f /wiki/data/backup/*.wkbackup; ls -la /wiki/data/backup'
```

Then the blackbox probes in [TLS](#tls) step 4, a page read signed out, and
on `prometheus` `make backup-wiki` and `ARGS=--prove` against 3.x. Then
`gh workflow run wiki-watch.yml`: with nothing left to report against 3.3.0, it
shuts its own issue, #1298.

**8. Bring the mirror back to `main`.** In `Lemmiwinks`, review `wikijs-3` as
a PR. On that branch, turn the four `diagrams/` pages' mermaid blocks into
3.x's diagram block, which renders them. Push that, and run **Force Sync**
while the target is still on `wikijs-3`, so the wiki pulls the conversions.
Each of the four pages must then render the diagram and not the mermaid
source. The query prints `t|f` for each, and anything else means the sync
has not brought them in yet:

```bash
docker exec wiki-db psql -U wiki -d wiki -Atqc "select path, position('block-diagram' in render) > 0, position('language-mermaid' in render) > 0 from wiki.pages where path like 'diagrams/%'"
```

Before merging the PR, point the target at `main` in **Sync** mode. GitHub
deletes the PR's branch when it merges, and 3.x's sync fails on a branch the
remote no longer has. In 2026-11-10's run that went unnoticed for a day.
Then merge the PR and run **Force Sync**, and check that the target's state
is no longer an error:

```bash
docker exec wiki-db psql -U wiki -d wiki -Atqc "select config->>'branch', state->>'status' from wiki.storage where module='git'"
```

**Rollback** is no longer possible, and was never meant to outlast the
household's first edit to 3.x. Until then, reverting the PR that pinned 3.3.0
pointed `db` back at 2.x's `pgdata`, untouched since step 2. That volume is
retired ([#1398]). Going back to 2.x now would mean the kept 2.x set in
`backups/wiki-2x-final/` and the loss of every edit since the move, so a
problem with 3.x is fixed forward, or restored from a 3.x set.

## The cutover

**Run on 2026-09-30.** The wiki was down for about a minute, from 13:54:32
to 13:55:36 UTC.

- **The old containers.** `wiki` ran from the `2` tag with `UPGRADE_COMPANION=1`,
  its content directory on an anonymous volume, and 80 and 443 published.
  `db` ran from the `17` tag with the password file mounted and the named
  volume `pgdata`. Both were on a bridge network, `wikinet`. Alongside them
  were `wiki-update-companion`, exited, and `node_exporter`, from
  `prom/node-exporter` at `latest`, exited ten months earlier and
  superseded by the Alloy agent.
- **First, a set.** On `prometheus`, `make backup-wiki WIKI_DB_CONTAINER=db`
  wrote `20260930T133451Z` from the old container: 5.1 MB, 34 entries,
  `toc.dat` present. `ARGS=--prove` restored it into a scratch 17.6 and
  counted pages=108 users=4. The primed timer run before it had been
  refused, correctly, because `wiki-db` did not exist yet. It left an empty
  `backups/wiki/` that failed `verify-backups`, which
  [#757](https://github.com/Gerrrt/HomeLab/pull/757) fixed.
- **Then the host.**
  - `/etc/wiki/.db-secret` went from `0664` to `0400`, owned by `1000:1000`
    as before.
  - The two files were fetched into `/opt/wiki`, created by `sudo install`
    and owned by `atropos`.
  - `wiki` and `db` were stopped and removed without `-v`, and
    `docker compose up -d --wait` brought up `wiki-db`, then `wiki-app` 8 s
    later, both healthy. `pgdata` was adopted, not recreated.
- **Checked.**
  - `http://10.0.99.30/`, `http://lemmiwinks.matrix.elysium/` and a page
    answered 200, and `wiki-db` counted 108 pages and 4 users.
  - Git sync started, fetched, rebased and "pushed" nothing: the clone's
    head was still `7a7176b`, level with `origin/main`.
  - Neither container has an anonymous volume.
- **Removed:** `wiki-update-companion`, `node_exporter` and `wikinet`, which
  had nothing attached. `docker ps -a` on `oracle` now lists `wiki-app`,
  `wiki-db` and `alloy`, and nothing else.
- **Removed later the same day:** the old container's anonymous volume
  `eed420de7438…`, which was empty, once the first set taken from `wiki-db`
  had passed `--prove`. That was the last step of [#251].

  The old containers' `docker inspect` was saved before they were removed,
  in case a rollback ever needed them.

[ADR-0011]: ../../docs/adr/0011-keep-the-wiki-internal.md
[ADR-0015]: ../../docs/adr/0015-give-oracle-the-off-host-jobs.md
[ADR-0021]: ../../docs/adr/0021-converge-on-a-timer-instead-of-deploying-over-ssh.md
[ADR-0023]: ../../docs/adr/0023-keep-the-household-recovery-path-outside-the-estate.md
[ADR-0043]: ../../docs/adr/0043-keep-the-ca-on-prometheus-and-build-phoenix-as-the-deployment-host.md
[ADR-0065]: ../../docs/adr/0065-pull-the-wikis-database-to-prometheus-as-a-dump.md
[ADR-0082]: ../../docs/adr/0082-serve-the-wiki-over-tls-and-deploy-it-from-a-verified-checkout.md
[ADR-0108]: ../../docs/adr/0108-move-the-wiki-to-wikijs-3-by-export-and-import.md
[ADR-0206]: ../../docs/adr/0206-encrypt-the-backups-to-keys-no-host-holds.md
[bring-key]: ../../docs/runbooks/restore-the-stack.md#bring-the-operators-key-for-one-run
[#251]: https://github.com/Gerrrt/HomeLab/issues/251
[#833]: https://github.com/Gerrrt/HomeLab/issues/833
[#847]: https://github.com/Gerrrt/HomeLab/issues/847
[#1339]: https://github.com/Gerrrt/HomeLab/issues/1339
[#1398]: https://github.com/Gerrrt/HomeLab/issues/1398
