# Runbook: Enable the login journeys

**Target:** the `probe` service on `prometheus` (`stacks/observability`), and
one account in each of Immich, Paperless and Home Assistant on `trinity`
**Time:** about half an hour
**You will need:** an administrator login to each of the three apps, the age
key that opens `secrets/observability.sops.yaml`, and a shell on `prometheus`

The probe logs in to each household app every 15 minutes in a real Chromium
and records whether it worked
([ADR-0163](../adr/0163-prove-household-logins-with-a-browser-probe.md)). It
is in `compose.yaml` behind the `journeys` profile, so `make up` does not
start it, and it needs an account in each app before it can do anything.

**Nothing alerts on it yet.** No rule, dashboard or SLO reads
`homelab_journey_*`, so a journey that fails and a runner that has stopped
are both silent: they show only in `docker logs probe` and in
`homelab-journeys.prom` (§4).
[ADR-0163](../adr/0163-prove-household-logins-with-a-browser-probe.md) leaves
the journeys' SLI and a staleness alert on
`homelab_journey_last_run_timestamp_seconds` until a few weeks of history can
set them.

---

## 1. Make one account per app, for the probe alone

Each account is the least the journey needs: it logs in, and nothing more.

- **Immich**, as an administrator: *Administration → Users → Create user*. An
  email such as `probe@…` on the household's own domain. Not an admin. Share
  no album with it. Clear *Require user to change password on first login*,
  then log in as it once in a browser and finish any first-login screens: the
  journey cannot get past either, and fails naming the page it stopped on.
- **Paperless**: *Settings → Users & Groups → Create*. Not staff, not
  superuser. No permissions and no documents beyond what login itself needs.
  The journey only reaches the dashboard.
- **Home Assistant**: *Settings → People → Add person*. Allow login. Not an
  administrator. *Can only log in from the local network* stays on.

Use a long, generated password for each.

## 2. Put the logins in SOPS

```bash
make secrets-edit STACK=observability
```

Add the six keys `secrets/observability.example.yaml` describes:

```yaml
PROBE_IMMICH_USER: …
PROBE_IMMICH_PASSWORD: …
PROBE_PAPERLESS_USER: …
PROBE_PAPERLESS_PASSWORD: …
PROBE_HA_USER: …
PROBE_HA_PASSWORD: …
```

A journey whose two keys are not both there is skipped, so one app can be
added at a time. Commit the encrypted file through a pull request, as for any
other secret.

## 3. Render, build and start it, on `prometheus`

Once that PR is on `main` and converge has pulled it:

```bash
cd ~/code/Gerrrt/HomeLab
make render
ls -l stacks/observability/probe/.rendered/credentials.json   # 0600, the operator's
docker compose -f stacks/observability/compose.yaml --profile journeys build probe
docker compose -f stacks/observability/compose.yaml --profile journeys up -d probe
```

## 4. Check it worked

```bash
docker logs probe | head          # one PASS line per journey, and no FAIL
cat /var/lib/node_exporter/textfile_collector/homelab-journeys.prom
```

The first round runs at start. Each journey should read
`homelab_journey_success{journey="…"} 1`. Two need no account and run as soon
as the profile starts: `wall-render` (the office wall at 1920x1080: no
console error, no source behind on its status bar, a live clock) and
`glance-render` (every page in Glance's navigation: no card in error, none
showing old data after a failed fetch, none empty, and each page's content in
under 2 seconds, or 6 for `sports`, which asks ESPN about each team in turn).
Their FAIL line names the source, or the page and card, or
the page and how long it took. For a card in error or showing old data, it
also carries Glance's own reason, such as `context deadline exceeded` for
Glance's 5-second fetch timeout. Glance logs none of these, so that line is
the only record of why a card failed. `glance-render` fails only on a problem
seen in consecutive rounds, 15 minutes apart, so one slow upstream answer does
not count as an outage: two rounds for a page over its time or an empty card,
three for a card in error or showing old data. A failing card needs three
because Glance waits up to 25 minutes before it fetches one again, so two
rounds can read the same failed fetch. Until then it is logged as
`glance-render: not yet a failure: … (round 1 of 3)`, with the same reason. So
the first round after the probe starts cannot fail on a page or a card. In Prometheus,
`homelab_journey_success` has one series per journey within a minute of that.

**If a journey FAILs on its first run**, read the line `docker logs probe`
gives:

- a timeout names the step it was stuck on, such as
  `locator.fill: Timeout 45000ms exceeded … waiting for getByLabel(/username/i)`
  or `page.waitForURL: Timeout …`: each step gets three quarters of the
  journey's 60 seconds, so its own message arrives first. It means the
  selector or the landing page in `probe/journeys/<app>.mjs` is not what this
  version of the app serves. The journeys were written against the apps'
  current login pages and had not run against these instances when this
  runbook was written. Fix the journey in a pull request, then rebuild and
  restart the probe as *After a change merges* says;
- `login did not reach /photos; the page is at /auth/change-password` (or
  any path other than the one expected) means login worked and the app sent
  the account somewhere first. Log in as it in a browser and finish that
  page, keeping the same password, or the SOPS value no longer matches.
  A path of `/auth/login` means the login itself was refused: check the
  SOPS value against the account. A bare
  `timed out after 60s` means the steps each finished but the whole journey
  did not;
- `ERR_CERT_AUTHORITY_INVALID` means the tier CA mounted is not the one that
  signed the site's leaf. `make tier-ca ARGS=--list` shows the root here and
  its expiry. Compare its fingerprint,
  `openssl x509 -in certificates/tier-ca.pem -noout -sha256 -fingerprint`, with
  the root `trinity` serves at `https://home.matrix.elysium/tier-ca.crt`
  ([`build-the-tier-ca.md`](build-the-tier-ca.md)).

Run the journeys from a fresh round rather than reading a round that a
`docker restart` cut short: a SIGTERM closes the browser mid-journey, and the
journey running then fails with `Target page, context or browser has been
closed`. After a restart, wait for the next round's whole output:
`sleep 300; docker logs --since 5m probe | grep -E '^(PASS|FAIL|skip)'`.

## After a change merges

Nothing redeploys the probe on its own. It is behind the `journeys` profile,
and neither `make up` nor converge passes that profile, so a merged change
under `stacks/observability/probe/` (a journey, `runner.mjs`, `package.json`,
or a bump of the Dockerfile's base image) never reaches the running
container. The runner also imports each journey once and keeps it, so even a
journey-only change needs a restart. On `prometheus`, once converge has
pulled the merge, run §3's last two lines again:

```bash
docker compose -f stacks/observability/compose.yaml --profile journeys build probe
docker compose -f stacks/observability/compose.yaml --profile journeys up -d probe
```

Then read the next round's whole output, as §4 says.

## 5. As run

| Date | Journeys enabled | Result |
| --- | --- | --- |
| 2026-12-01 | §3 only, no accounts: `wall-render` and `glance-render` on `prometheus` at `a9f85704` | `wall-render` PASS in 0.3 s. The three login journeys skip, as written. `glance-render` FAILed its first two rounds (22:29 and 22:44 UTC), both times on `markets` alone: 5.0 s against the 2 s budget, with "TSP L 2060" and "529", the two Google Sheet cards, in error. Rendered afterwards from inside Glance and through trinity's Caddy from `10.0.99.20`, the page was clean in 12 ms, and the Sheets API answered 200 in about 0.25 s: a failed Sheets fetch Glance retried on each render, until a timeout, is the likeliest cause and is unconfirmed. The third round, at 23:00, passed with nothing changed: `glance-render` in 3.8 s, both journeys at 1. Loki: all 22 `/api/pages/` requests in 20 minutes came from `10.0.99.20` |
| 2026-12-03 | No new accounts. `probe` recreated on `prometheus` at `95e2028` (with #1987's two-round rule), under `deploy-lock.sh`, at 05:54 UTC | Before it, the probe started 2026-12-01 still ran the one-round check: it FAILed on `markets` (5.0 s) and `sports` (2.3 s), and `glance-render` read 0. After it, both rounds passed and both journeys read 1 in the `.prom` file and in Prometheus, with no restarts. 05:54: `glance-render` PASS in 2.2 s, and logged once that the `markets` cards "TSP L 2060" and "529" showed old data after Google Sheets timed out. 06:09: PASS in 14.1 s, and logged once that `home` and `household` took 5.0 s each, their Weather cards showing old data after open-meteo timed out. Neither problem was seen two rounds running, so neither failed. A two-round FAIL has not yet been seen live |
| 2026-12-03 | All six `PROBE_*` keys rendered. `probe` restarted on `prometheus` after #2033, on the afternoon of 2026-12-03 house time, once the Immich account's password had been reset by an admin and set back to the SOPS value in a browser (the old one no longer logged in, cause unknown) | Every journey PASSed in its first round: `home-assistant` 2.2 s, `immich` 1.4 s, `paperless` 1.5 s, `wall-render` 0.3 s, `glance-render` 13.1 s. Before that, with #2032 and #2033 not yet in, `home-assistant` had failed on a strict-mode match of its password label and `immich` on a 45 s wait for `/photos`. `glance-render`'s pass logged, as not yet failures, `home` and `household` over budget at 5.0 s with their Weather cards on old data after open-meteo timed out, and both Sheets cards on `markets` on old data after Google timed out: two providers timing out in the same round, which a check from inside Glance's network namespace an hour earlier had not reproduced (20 Sheets requests, 0.08 to 0.15 s, one at 1.1 s) |
