- **The HomePods' access setting is recorded, and #1226 is closed.** *Allow
  Speaker & TV Access* in the Home app is *Anyone on the Same Network*, as
  the owner read it on 2026-12-31. It was not changed for Home Assistant,
  which connects with it from another subnet. The likely reason is the NAT on
  the Skids interface, which shows the HomePods `10.0.20.1`, an address on
  their own network; connecting without the NAT was not tried
  ([ADR-0099](../adr/0099-control-the-homepods-from-home-assistant-and-leave-their-audio-out.md),
  [#1226](https://github.com/Gerrrt/HomeLab/issues/1226)).
