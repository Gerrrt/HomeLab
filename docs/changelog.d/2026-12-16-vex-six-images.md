- **Six images' CVE findings are answered with VEX** (ADR-0186), so their
  issues close on the next weekly scan: Alloy (#2100), Prometheus (#1125),
  snmp-exporter (#999), Alertmanager (#996), Trivy (#1118) and zizmor
  (#2098). Each was checked before writing a statement. The `x/net/html`
  finding needs its HTML parser, which `go tool nm` shows none of the four
  Prometheus-family binaries links. The OTel collector finding needs an
  `otelcol` receiver, and no Alloy config here declares one. The OpenSSL
  QUIC findings in the two CI tools need `libssl`, which neither tool loads
  (Trivy is a static binary; zizmor's ELF needs only libc and friends).
  Every statement was proven with the pinned Trivy and `--vex`: all six
  images scan clean. The AdGuard and ntfy statements, whose digests are no
  longer pinned, are deleted, as `check_vex.py` asked.
