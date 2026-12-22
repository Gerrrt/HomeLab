# Runbook: Rate the lab domain with PingCastle

**Target:** `bahamut`, the PDC of `ad.matrix.elysium`, driven from `phoenix`
**Time:** about 15 minutes for one run, most of it the health check
**You will need:** a shell on `phoenix` with `phoenix.env` exported, as for
any lab-domain playbook ([`build-the-lab-domain.md`](build-the-lab-domain.md))

[ADR-0193](../adr/0193-rate-the-lab-domain-with-pingcastle-against-the-weakness-tags.md)
decides this. `ansible/pingcastle.yml` copies one pinned PingCastle release
to the PDC, runs a health check, fetches the XML report to
`~/pingcastle-runs` on `phoenix`, and removes what it copied.
`scripts/pingcastle_report.py` holds the report to
[`ansible/pingcastle.json`](../../ansible/pingcastle.json): each tag that was
on must raise its rules, and every rule raised must be explained.

Run it after building or rebuilding the domain, after a tag goes on or off,
and after a role that changes the DCs' configuration merges.

> [!NOTE]
> The health check opens LDAP and RPC connections to both DCs to test
> signing and the spooler. A Wazuh alert on `bahamut` or `leviathan` during
> the run is expected and is not a finding.

## 1. Run it with every tag off

From `ansible/` on `phoenix`, with `verify.yml` passing first, so the domain
is in its clean state:

```bash
ansible-playbook verify.yml
ansible-playbook pingcastle.yml
```

The last task prints the report's path. Then:

```bash
python3 ../scripts/pingcastle_report.py summary ~/pingcastle-runs/<report>.xml
python3 ../scripts/pingcastle_report.py assert ~/pingcastle-runs/<report>.xml
```

`summary` lists the scores and every rule with its points. `assert` checks
the report against the default tag states (every weakness off, the honey
account on) and exits 1 on anything unexplained.

## 2. A new rule: decide it

`assert` fails with one row for each rule the run raises that is not under
`accepted` in `pingcastle.json`. The rules the clean domain raises today are
already there, each with its reason, so a failure is a rule that is new: a
new release's, or a setting that drifted. For each one, either:

- **fix it** in the role that owns the setting, if the domain is meant to be
  clean there and a role left it behind. Re-run §1 after the fix; or
- **accept it** in `pingcastle.json` under `accepted`, with one line of
  reason: a default the lab keeps on purpose, an evaluation-licence
  artefact, or something only a production domain would fix.

Raise both in one pull request, with the `summary` table in its body. That
table is the record of what the clean domain looks like. Keep the report
itself on `phoenix`: its rationale text names accounts.

## 3. Check a tag

To see what one weakness does in PingCastle's terms, run the check with the
tag on and compare:

```bash
ansible-playbook lab-domain.yml --tags asreproast -e weakness_asreproast_state=present
ansible-playbook pingcastle.yml
python3 ../scripts/pingcastle_report.py assert ~/pingcastle-runs/<new>.xml --present asreproast
python3 ../scripts/pingcastle_report.py diff ~/pingcastle-runs/<clean>.xml ~/pingcastle-runs/<new>.xml
ansible-playbook lab-domain.yml --tags asreproast                  # off again
```

`assert` fails if the tag's rule is missing. `diff` shows every rule the tag
added, including ones `pingcastle.json` does not list. A rule a `not_rated`
tag turns out to raise belongs in that tag's `raises`, in a pull request.

## 4. Record it

Add a changelog entry file, `docs/changelog.d/YYYY-MM-DD-pingcastle.md`, with
the PingCastle version, the global score, the tags that were on and the
result of `assert`.

## A new release

Netwrix releases the open-source edition about twice a year. To move to one,
change `release` in `pingcastle.json` (version, URL and the sha256 GitHub
shows beside the asset) in a pull request, run §1, and expect `diff` against
the last report to show the new rules it brings.
