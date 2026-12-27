- **`garuda` gets RDP from Hicks
  ([ADR-0234](../adr/0234-reach-garuda-over-rdp-from-hicks.md)).** The analyst
  workstation's XFCE desktop was reachable only through `Saruman`'s Proxmox
  console. It now runs `xrdp`, as `ragnarok` does (ADR-0209), behind a table
  of its own, `inet garuda_in`, that drops `3389` from anywhere but
  `10.0.50.0/24`. `xrdp.service` loads the table before it listens and does not
  start without it. The files are in `stacks/analyst/rdp/`;
  `build-the-analyst-workstation.md` §16 installs them and proves the fence
  from `phoenix`.
