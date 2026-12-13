- **Patch state is read again two minutes after a boot.** RebootRequired went on
  firing after gandalf's reboot on 2026-12-12, because `homelab-patch-state`
  only ran at 08:00 and its file still said a reboot was due. Both copies of the
  timer (monitoring host and agent hosts) now add `OnBootSec=2min`. A host picks
  this up when its units are next installed.
