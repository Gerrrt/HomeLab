- **The owner's decisions on the 2026-12-21 audit, the documentation half.**
  The owner accepted the recommendations on 2026-12-22. This entry makes the
  documents say what is true and changes nothing that runs:
  - [ADR-0224](../adr/0224-accept-sarumans-hicks-leg-and-what-it-gives-a-lab-escape.md)
    accepts `Saruman`'s Hicks leg, which ADR-0216 added. It amends ADR-0007
    and ADR-0014, and says what the leg gives a guest that escapes into the
    hypervisor. `security.md`'s row on a lab VM escaping into the house now
    names it.
  - `hardware.md` and the UPS rule comment say the 2026-10-29 switch-off was
    given by hand at the UPS card. Nothing in the estate commands the UPS.
  - `patch-the-hosts.md` names `devbox-linux`, `fimbulwinter`,
    `gjallarhorn`, `garuda` and the `dot-*` guests as left out of the rings,
    with the reasons.
  - `gjallarhorn`'s state is accepted as losable, in a note on ADR-0017 and in
    [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md). That runbook
    also marks its systemd-service step as not yet done.
  - `controls/credentials.yaml` gains `gandalf-backup-key`, with its paper
    copy required as its twin's is.
    [`back-up-the-attack-vm.md`](../runbooks/back-up-the-attack-vm.md) says how
    the row changes when the key exists.
  - The fund names, the city and the adults' bedroom light are marked as
    published on purpose in the files that hold them.
  - The exercises index marks T1110.002 and T1078.002 "(not detected)" for
    the Kerberoast exercise, and the ATT&CK map is rebuilt: T1110.002 drops
    out and T1078.002 falls to 2.
  - Notes on ADR-0041, ADR-0086 and ADR-0123 record follow-ups that were
    never written down: the `switch-ui` probe that was never added, the lab's
    ingest moving to TLS (#1430), and ADR-0150 weakening one of ADR-0123's
    reasons.
  - Documents and comments now say what the checkers really check: runbook
    links, `docker run` scope, the site's host list, SLO backup jobs, the
    technique list, and two count patterns that match nothing.
  - Other corrections: silenced alerts on the dashboard, five unit comments,
    GD-02's expected pages, the scratch runbook's uid rule, the ruleset step
    in the history purge, the audit-rule install linked from the rebuild
    runbooks, the wiki's unre-checked measurements, and four informational
    series. A roadmap entry asks for the sensitive tier's service reviews.
