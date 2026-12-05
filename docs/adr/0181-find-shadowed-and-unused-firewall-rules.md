# ADR-0181: Find shadowed and unused firewall rules from the firewall's own counters

**Status:** Accepted · 2026-12 · builds on
[ADR-0150](0150-hold-the-job-key-to-a-forced-command-on-the-firewall-and-off-trinity.md) and
[ADR-0129](0129-close-the-firewalls-own-addresses-and-take-passwords-off-its-ssh.md)

## Context

The 2026-11-30 audit handoff planned a pf rule hygiene check for Q2. The
ruleset is edited by hand in pfSense's UI and kept in Lemmiwinks. Two kinds of
rule can go dead in it without anyone noticing:

- **Shadowed.** A `quick` rule above it matches every packet it would, so pf
  never reaches it. It still reads as policy, and the rule above may do the
  opposite of what it says. The 2026-11-13 audit's finding (ADR-0129) was this
  kind of gap: blocks that read as closing the admin UI while a rule above
  them decided first.
- **Unused.** Nothing has matched it in a month: a path nobody uses, or a
  block nothing tries.

`make check-firewall` (#363) diffs segmentation claims against the ruleset, a
different proof. Nothing looked for dead rules.

The ruleset cannot come into this repository (ADR-0026), so the check has to
run against the live firewall, as `check-firewall` does. pf counts each
rule's evaluations, packets and states, but resets the counts whenever
pfSense reloads the filter, which it does on many events.

## Decision

**A new gate verb, `pf-counters`, returns `pfctl -a '*' -vsr`.
`scripts/check_pf_hygiene.py` reads it every 15 minutes on `prometheus` as
the job `pf-hygiene`, and two rules read what it writes.**

- **Shadowed rules are read from one copy of the ruleset.** A user rule is
  shadowed when one earlier `quick` rule, with no condition the parser cannot
  vouch for, matches every packet it would: the same interface or every
  interface, the same direction or both, and a family, protocol, source,
  destination and ports that are each the later rule's or unrestricted. Only
  single-rule cover with identical or unrestricted fields counts. A rule
  covered by two rules together, or by a table that happens to contain its
  addresses, is missed, and so is any rule inside an anchor: it carries the
  anchor's own conditions, which the parser does not, so it is never reported
  and never taken to shadow a rule outside. That is the safe direction: a
  false report would send someone to delete a live rule. `PfRuleShadowed` is
  a warning.
- **Unused rules are read from a month of counts.** Each run writes every user
  rule's packets since the last reload. Prometheus keeps the history, so a
  reset does not hide earlier use. `PfRuleUnused` fires for a rule whose
  count did not rise in 30 days (a reset-aware `increase()`, so a count held
  at 1 since last month is still idle), if the rule is in the ruleset now and
  already existed 30 days ago.
  It is `info`, a prompt for review: a rule used for a few minutes between a
  read and a reload can read as unused.
- **The parser is check_firewall_claims.py's**, so the two checks agree on
  what a rule says, and a rule it cannot read stops the run.
- **User rules only.** pfSense labels them `USER_RULE: <descr>`. Its own rules
  are not the operator's to fix. One UI rule that pfSense expands into several
  pf rules (per family, per alias entry) is counted as one, and is shadowed
  only when every one of its pf rules is: an IPv4-only block above a
  dual-stack pass leaves the IPv6 half live.
- **Rules are named by interface, tracker and description**, never by body,
  and no address is written: docs/security.md does not publish rule bodies.
  The tracker keeps two UI rules with one description apart.
- **A control, CFG-04**, with the job as its evidence. Its claim is that the
  ruleset is checked, not that it is clean: the job succeeds when it finds a
  shadowed rule, and `PfRuleShadowed` is what says so.

## Consequences

- The gate on `morpheus` must be reinstalled from a Hicks workstation (`make
  firewall-gate`) before the job can read anything, and `make install-timers`
  run on `prometheus`. Until then the job fails and `ScheduledJobNeverRan`
  says so.
- `PfRuleUnused` cannot fire until 30 days after the first run.
- Each user rule's description becomes a label value in Prometheus. The
  descriptions are already in Lemmiwinks and in the UI, and they carry no
  address.
