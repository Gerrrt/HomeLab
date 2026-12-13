# Lab dashboards

[![part of stacks/lab](https://img.shields.io/badge/part%20of-stacks%2Flab-30363d?style=plastic)](../../../../stacks/lab/README.md)
[![Grafana](https://img.shields.io/badge/Grafana-F46800?style=plastic&logo=grafana&logoColor=white)](https://grafana.com/oss/grafana/)

One, **Lab Overview** (`lab-overview.json`, uid `lab-overview`), provisioned
into a **Lab** folder. Until 2026-12-13 there were none, on purpose, and the
argument for that still decides what goes on it.

The estate's dashboards were never copied here. They are built on the estate's
datasources, metrics and device inventory: `homelab-network` draws SNMP
counters from a switch this stack does not poll, `homelab-ups` an APC on the
other side of a firewall, and `homelab-security` labels that
`stacks/observability/alloy/syslog.alloy` extracts from firewall logs this
stack never receives. A copy would render rows of empty panels, and an empty
panel is indistinguishable from a broken collector (#62, #63, #71).

So every panel on Lab Overview reads a series this stack's Prometheus scrapes
or receives, or a stream its Loki holds:

| Row | Draws | From |
| --- | --- | --- |
| (top) | Lab alerts, firing or pending | `ALERTS`; there is no Alertmanager here (ADR-0020), so nothing is silenced or sent |
| Targets | Up or down per domain guest, and per lab service | `up{job="windows"}`, and every other job |
| Domain health | DC clock offset, DC time source, evaluation days left | `windows_time_*`, `windows_eval_grace_days_remaining` |
| Windows guests | CPU, memory, C: free, network | windows_exporter's `cpu`, `memory`, `logical_disk` and `net` collectors |
| Linux hosts | CPU, memory, fullest filesystem | node metrics the hosts' Alloys remote_write here |
| Logs | Lines per host, ingest and drops, error and critical lines | Loki, and Loki's own metrics |

Two readings that look like faults and are not:

- **carbuncle and siren read DOWN most of the time.** They are the two
  endpoints of ADR-0029's six guests and are meant to be switched off between
  exercises. `InstanceDown` skips `role="endpoint"` for the same reason.
- **A guest that is off has gaps in every Windows panel.** That is the guest,
  not the collector; the Targets row says which.

Explore against the two provisioned datasources still answers anything the
dashboard does not draw. The provider in
`../provisioning/dashboards/dashboards.yaml` reads this directory every 30
seconds, so a dashboard committed here appears without a redeploy.

## Changing it, or adding another

The conventions in
[`stacks/observability/grafana/dashboards/README.md`](../../../observability/grafana/dashboards/README.md)
hold here too, and they are worth reading before starting rather than after:
they are what `scripts/check_dashboards.py` enforces.

Two things about this stack specifically:

- **`check_dashboards.py` does enforce them here**, since [#263] made the
  validators multi-stack. A dashboard committed to this directory is checked by
  `make validate` and by CI the same way the estate's are: JSON validity,
  unique uid, provisioned datasource references, and its PromQL and LogQL
  parsed by promtool and by Loki's own ruler.
- **`make dashboards-export STACK=lab` works, and nothing reminds you to run
  it.** `scripts/export-dashboards.sh` takes a stack argument, and the provider
  here sets `allowUiUpdates: true` so that it can. What the lab does not have
  is the estate's `dashboards-drift` timer, which runs `--check` and turns a
  forgotten export into a stale job. Here, a dashboard edited in the UI and
  never exported simply stays uncommitted.

[#263]: https://github.com/Gerrrt/HomeLab/issues/263
