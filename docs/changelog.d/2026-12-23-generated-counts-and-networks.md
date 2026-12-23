- **`make docs` now writes the counts in `README.md` and the network tables in
  `architecture.md`.** The counts of rules, dashboards, panels, assertions,
  ADRs, runbooks and purchases come from the functions `check_docs.py` already
  checks them with. The network and member tables come from each `compose.yaml`.
  Dated history left both documents. `heimdall`'s place now reads "office, in the
  basement" in `network.md` and `architecture.md`.
