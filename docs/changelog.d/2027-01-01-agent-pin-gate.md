- **A pull request can no longer pin a SOC agent ahead of its server.**
  `check_image_pins.py` held only `garuda`'s Wazuh `.deb` to the manager. It
  now also holds the two Windows MSIs, Wazuh's and Velociraptor's, each to its
  server's tag in `stacks/soc/compose.yaml`. A pin or a server it cannot read
  fails too; before, a missing `linux-agents.yaml` passed.
  - **Older still passes here,** and fails weekly in `check_tool_versions.py`.
    The new server builds the Velociraptor MSI after its own bump has merged,
    so a gate on older agents would block every server bump.
  - **The rest of the issue was already done.** The pins were levelled in
    [#2402](https://github.com/Gerrrt/HomeLab/pull/2402) and moved to Wazuh 5.0
    in [#2466](https://github.com/Gerrrt/HomeLab/pull/2466), and every agent is
    on it ([#2490](https://github.com/Gerrrt/HomeLab/pull/2490)). No pin moves
    here.

  Closes [#2354](https://github.com/Gerrrt/HomeLab/issues/2354).
