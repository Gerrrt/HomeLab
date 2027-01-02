# ADR-0252: Let the lab's Loki record what Zeek saw, for the lab's Prometheus to alert on

**Status:** Accepted · 2027-01 · extends
[ADR-0020](0020-run-the-lab-stack-in-a-guest-with-its-own-prometheus.md) and
relies on [ADR-0151](0151-let-whether-a-lab-alert-has-gone-unattended-cross.md)

## Context

On 2026-12-29 `ragnarok` replicated the lab domain's directory with `bahamut`'s
own captured ticket, and nothing raised an alert
([the record](../exercises/2026-12-28-ucd.md),
[#2567](https://github.com/Gerrrt/HomeLab/issues/2567)). Wazuh's
`homelab-100106` judges a replication by the account that asks. It has to
exempt the two domain controllers' accounts, because they replicate from each
other all day, so a request made with a controller's ticket is exempt too.

Zeek on `fenrir` records the address that asked. A borrowed ticket does not
change it. `fenrir`'s Alloy ships every Zeek log to the lab's Loki on
`alexander`, and nothing there read it: that Loki ran no ruler, because a ruler
delivers alerts to an Alertmanager and ADR-0020 gave the lab none.

There were three ways to close it:

- **A Loki recording rule, and a Prometheus alert on what it records.** The
  lines stay where they are. Only Loki's configuration changes.
- **A Wazuh agent on `fenrir`,** with a decoder and a rule beside
  `homelab-100106`, where the other replication alerts are. It adds an agent to
  a guest kept as an appliance, and a second copy of Zeek's data in a second
  store with its own retention.
- **Accept the gap.** The one exercise that reached full domain compromise
  would stay silent.

## Decision

**The lab's Loki runs a ruler for recording rules only. It writes each result to
`lab-prometheus`, and every alert stays a Prometheus rule in this stack.**

- **No alerting rule goes in `stacks/lab/loki/rules/`.** With no Alertmanager it
  would be evaluated and discarded, which reads as coverage and is not. That is
  ADR-0020's reason for having no ruler, and it does not apply to a series that
  Prometheus stores.
- **The first rule counts `DRSGetNCChanges` from any address but
  `10.0.30.50` and `10.0.30.51`,** by source and target.
  `DirectoryReplicationFromNonDC` fires on any such call.
- **It stays firing for twelve hours.** A DCSync takes seconds. ADR-0151's bit
  crosses only for an alert that fires now and fired six hours ago, so a shorter
  hold would never reach the phone.
- **A heartbeat is recorded beside it.** The first rule returns nothing on an
  ordinary day, and so would a dead ruler. `LokiRulerSilent` warns when the
  heartbeat has been missing for fifteen minutes.
- **Each rule reads only what its real writer can send.** The ingest relay
  ([ADR-0149](0149-bind-each-ingest-token-to-its-host-through-a-relay.md)) forces the `host` of
  a log line but not its `job` or `log_type`, and keeps a metric by its `job`
  but not by its name. So the recording rule selects `host="fenrir"`, and both
  alerts select `job=""`: the ruler writes straight to Prometheus without a job,
  and the relay drops an agent's series that has none. Without that, any lab
  host's token could raise the alert, or send a heartbeat that hid a dead ruler.
- **Nothing new is opened.** Both containers are on the `lab` network, and
  Prometheus already takes remote-write there from the lab's Alloy.

## Consequences

- **A DCSync from a machine that is not a controller is seen whichever account
  it uses.** `homelab-100106` still covers the account side, so most runs raise
  both.
- **The phone hears about it six hours late, and not what it is.** That is
  ADR-0151's limit. Whoever is working in the lab sees it within about two
  minutes, in Prometheus and Grafana.
- **Every replication exercise raises it, and the phone's notice six hours
  later.** The alert cannot tell an exercise from an attack.
- **The exemption is two addresses.** A controller that joins `bahamut`
  and `leviathan` must be added to the rule and to `homelab-100106`, or its
  first replication fires both. A controller with nobody to replicate with must
  not be: `zodiark`, the only one of its forest, is left out of both
  ([ADR-0249](0249-build-the-second-forest-as-one-dc-with-the-trust-as-a-switch.md)).
- **It does not see** a replication run on a domain controller itself, one from
  a host that has taken a controller's address, or one that never crosses the
  mirrored bridge.
- **`fenrir`'s own token is trusted.** Whoever holds it can invent a Zeek line or
  withhold one, and these rules cannot tell.
- **The lab can now alert on any Zeek log** the same way, one recording rule and
  one Prometheus rule at a time. Each has to keep its labels few, because every
  label value it records is a series.
- **`scripts/test_loki_rules.py` tests recording rules** as it tests alerting
  ones: a case that returns a series and a case that does not. A recording case
  also states the value it expects.
