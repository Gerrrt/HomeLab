# A tour of the estate

HomeLab started as a place to practise security work and became the network
the house depends on. That changed the requirements: a broken experiment is a
learning opportunity, a broken DHCP server is a domestic incident. The design
below follows from taking both seriously.

## Segmented by trust, not by function

The network is six VLANs and a switch-management LAN behind a pfSense
firewall, with **default deny between every segment**.

- **Management** holds the infrastructure: the monitoring stack, the
  household services, the documentation host and the power.
- **Trusted** holds the workstations people actually use.
- **Media**, **IoT** and **Guest** are **terminal outward**: nothing on them
  may start a connection to another internal segment, and each carries a
  tripwire that logs anything that gets past that rule.
- **Lab** holds the hypervisor and its guests: an Active Directory domain,
  the security tooling that watches it, and the machines that attack it.

Inbound is a separate question, answered one host at a time. Where a
more-trusted segment needs something on a less-trusted one, such as a
television reaching the media server, a named pass opens that one path and
the segment stays terminal in the direction that matters. Each such
exception is written down as a decision with its reasoning.

## Observability for a mixed estate

Two collection paths, because there are two kinds of device:

- **Things that run an agent.** Linux hosts run Grafana Alloy, which gathers
  host and container metrics, the systemd journal and the authentication log,
  then pushes them to Prometheus and Loki. The same agent configuration runs
  everywhere; only the endpoint differs.
- **Things that cannot.** The firewall, the switch, the UPS and the server's
  management controller are polled over SNMP through `snmp_exporter`.

Agents push rather than being scraped, so a new host appears as soon as its
agent starts, with no target list to edit and no firewall hole from the
monitoring segment into the monitored one.

Dashboards and alert rules are code. Every dashboard is provisioned from the
repository, and Prometheus and Loki rules share one Alertmanager routing
tree. Every warning and critical alert links to a runbook and names the first
thing to do.

## The household tier

The services the family uses day to day (home automation, photos, documents,
a password manager, the house's DNS filter) run on their own host behind a
reverse proxy and a private certificate authority. They are deliberately
kept apart from the lab, and changes to them are treated with more care than
anything else in the estate.

## The lab

A hypervisor runs the lab's guests, built from templates with Packer, cloned
with OpenTofu and configured with Ansible. It hosts a small Active Directory
domain, a SIEM and endpoint-forensics stack, a network sensor watching
east-west traffic, and an attack-path graph that is switched off between
sessions. The lab has its own metrics and logs, and only liveness crosses to
the rest of the estate, never the lab's telemetry.

Purple-team exercises run here: an attack is executed, the detection that
should have caught it is checked, and the result is recorded as an exercise
in the repository. Write-ups of those exercises are on
[g3rt.com](https://g3rt.com).

## Secrets, pins and proof

- **Secrets** are encrypted in the repository with SOPS and age, and
  decrypted only at deploy time into paths git ignores.
- **Every container image** carries a tag and a `sha256` digest, so a moved
  tag cannot change what deploys, and every pinned digest is scanned weekly
  for known vulnerabilities.
- **The documents are tested.** CI cross-checks counted claims, tables and
  links in the prose against the configuration they describe, and a document
  that disagrees with the repository fails the build.

Each of these is a decision with a record. The
[decision records](https://github.com/Gerrrt/HomeLab/tree/main/docs/adr)
explain what was chosen, what was rejected and the costs accepted knowingly.
