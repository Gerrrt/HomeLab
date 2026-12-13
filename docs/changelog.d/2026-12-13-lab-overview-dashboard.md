- **The lab's Grafana has a dashboard.** It had none on purpose, so opening it
  showed an empty list and only Explore worked. Lab Overview
  (`stacks/lab/grafana/dashboards/lab-overview.json`) draws what the lab's own
  Prometheus and Loki hold: firing lab alerts, whether the six domain guests
  and the lab services are up, the domain controllers' clock offset and time
  source, Windows evaluation days left, CPU, memory and disk for the Windows
  guests and the Linux hosts that push to the lab, and whether logs arrive.
  Its LogQL is parsed by a ruler that `loki_scratch_config.py` now adds to the
  scratch config when a stack's Loki runs none.
