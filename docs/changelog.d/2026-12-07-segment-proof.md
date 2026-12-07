- **The first segmentation proof with packets: 168 pass, 0 fail, 0
  unproved.** One run from a host on each of six segments, 17:11 to 17:47
  UTC: Winterfell from `oracle`, ImaginationLAN from `phoenix`, Degens and
  Skids from the Mac on their Wi-Fi, CasaBonita from the Mac on
  `streambox`'s cable, and Hicks from `desktop-02`. The Switch LAN was
  skipped on purpose. `assert --strict --skip "Switch LAN"` exited 0: every
  crossing the claims deny stayed silent, every pass they grant connected,
  and every blocked result has a control.
  [`prove-the-segmentation.md`](../runbooks/prove-the-segmentation.md).
- **Two runs were set aside, and the runbook and probe changed for both.**
  The first Hicks run, from the Mac at `10.0.50.100`, failed on `neo`
  `10.7.7.2:443`. *Allow HTTPS to LAN Switch* passes all of Hicks, but
  `neo`'s own filter answers only its `mgmt` list, which holds `desktop-02`
  and the switch LAN, so Hicks is now run from `desktop-02` and `network.md`
  says so. The first Degens run showed five crossings that were the Mac's
  USB adapter still on Hicks: the route to `10.0.10.1` was on-link over
  Wi-Fi, so the gateway check passed, and everything else left by the cable.
  `probe` now refuses when any target's route leaves from another address,
  and it pings correctly on Windows.
- **Of the four lateral-movement alerts, only `MediaAttemptedLateralMovement`
  fired.** Lab, Guest and IoT did not. The rules leave out the firewall's own
  addresses, so a run leaves five or six blocked canaries in the log: about
  the ten-line threshold, and under the IoT rule's ten distinct pairs. The
  runbook no longer says they will fire;
  [#2157](https://github.com/Gerrrt/HomeLab/issues/2157) is to make the probe
  trip them or say so in a new ADR. This full run satisfies
  [#2134](https://github.com/Gerrrt/HomeLab/issues/2134).
