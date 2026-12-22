- **Script bugs from the 2026-12-21 audit are fixed**, 64 of them across 60
  scripts. Most come with a self-test case that fails on the old code. The
  ones that changed what a run does:
  - **Secrets and keys.** `remove-recipient.sh` can take the shared technical
    second off one rule; before, it refused because that key sits on four
    rules. `rotate-tofu-passphrase.sh` resumes an interrupted run. `make
    secrets-show` and `secrets-get` honour `INSTANCE`. `key-recipients.sh`
    keeps one stack's proof out of another's.
  - **Checks that passed what they should have failed.** `check_firewall_claims.py`
    no longer reads a negated unknown as closed. `build_site.py` withholds every
    member of a range row (`camera-05`, not only `camera-01`).
    `check_hardened_boot.sh` fails `no-new-privileges:false`. The `human-read`
    gate dates the push from the PR's own branch, so a label added before a
    commit reached that branch no longer counts.
  - **Deploys and restores.** In seed mode, `seed-ha-http.sh` and
    `seed-actual-password.sh` warn as documented, and no longer stop
    `make up STACK=sensitive`. A failed image prune no longer stops `make up`
    before the deploy is recorded. The scripts that pick the newest backup set
    sort in byte order, so a `.pre-restore-*` snapshot can never be taken for it
    in a glibc locale. `restore-drill.sh` records and writes its result
    whatever stops it.
  - **Jobs.** `run-scheduled.sh` reads the previous success under its lock. The
    wiki drift check reports a failed fetch as exit 4 with git's error, not as
    an unsigned commit (exit 3). `cve-scan` no longer closes issues as "no
    longer pinned" from an index cut short. `install-timers.sh --check` names
    an installed timer that its table has dropped
    ([`schedule-maintenance.md`](../runbooks/schedule-maintenance.md)).
    `install-agent-collectors.sh` runs without `--only` again.
  - **Hosts.** `homelab_persist` also watches `/etc/cron.{hourly,daily,weekly,monthly}`.
    The three audited hosts need `install-host-audit.sh --install` again for it.
