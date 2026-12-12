- **`ragnarok` stays on, as an XFCE desktop reached over RDP, and can reach
  the web and HackTheBox's VPN**
  ([ADR-0209](../adr/0209-keep-ragnarok-on-as-a-desktop-that-reaches-hackthebox.md)).
  ADR-0125's stop timer is retired: `scripts/ragnarok-stop.sh`, its two units,
  `range-extend`, and the `RagnarokStopTimerInactive` and
  `RagnarokPastDeadline` alerts are gone. The VM starts with `gandalf`, loses
  its `on-demand` tag so `GuestStopped` reports it, and grows to 6 cores and
  12 GiB. 902's preseed installs `kali-desktop-xfce`, `xrdp` and `xorgxrdp`,
  910's does not. `finish-attack-vm.sh` widens the outbound scope to `80` and
  `443/tcp`, `1337/udp` and `tun0` to `10.10.0.0/16` and `10.129.0.0/16`,
  adds a `range_in` table (RDP from Hicks only, nothing of the VM's on
  `tun0`), turns SSH passwords off, and proves each. `range-state` keeps the
  host's barriers, and its gate is now the marker `/etc/homelab/range-host`.
  Not yet run on `gandalf`: 902's rebuild, `ragnarok`'s remake and the
  timer's removal are `build-the-playground.md` §5 and §7.
