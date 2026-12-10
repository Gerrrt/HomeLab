- **Glance's Read, Listen, Homelab and Network & Storage pages are easier to
  read.** *Following* on Read marks each item with its feed's icon and a
  colour and label for its Miniflux category, both from the Fever API, the
  icons inlined so the browser fetches nothing new. Listen shows one card per
  podcast instead of one merged list: `render-config.sh` turns
  `GLANCE_PODCASTS` into one rss widget per show, so SOPS keeps its shape.
  Homelab gives gandalf's range VMs a card of their own, which had been
  listed under Saruman's, adds gandalf's Proxmox console, draws icons for
  `neo`, Velociraptor, Wealthfolio and the household page, says on the
  *Uptime* card what it measures, and drops the *Household* monitor that
  duplicated it. Network & Storage lists each drive with its SMART verdict,
  temperature, wear and age instead of a count per host. The household page
  links back to the start page, since its tab bar is hidden.
