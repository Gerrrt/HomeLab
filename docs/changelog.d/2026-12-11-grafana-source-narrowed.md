- **Hicks reaches Grafana and the speed test's UI from the admin workstations
  only.** On 2026-12-10 the owner changed `morpheus`'s pass for `3000` and
  `8443` to `prometheus` from the whole Hicks segment to the
  `Admin_Workstations` alias. `desktop-02` still reaches both; a phone on the
  trusted Wi-Fi times out on both. `docs/network.md` records it. Refs
  Gerrrt/Lemmiwinks#431.
