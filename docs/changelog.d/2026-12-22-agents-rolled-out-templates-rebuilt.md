- **The SOC agents are at their servers' versions on all seven guests, and
  templates 907 and 908 are rebuilt.** This is the rollout that
  [`2026-12-22-tool-version-pins.md`](2026-12-22-tool-version-pins.md) left to
  do, and the rebuild that
  [`2026-12-22-bump-the-pins-found-behind.md`](2026-12-22-bump-the-pins-found-behind.md)
  said had not happened. Both were done on 2026-12-22.
  - **Agents.** Wazuh 4.14.11 and Velociraptor 0.77.6 on the six Windows guests
    and `garuda`. `odin` staged the packages, `lab-domain.yml --tags soc` ran
    from `phoenix`, and a second run reported `changed=0` on all six. `garuda`
    was upgraded with `dpkg -i` and kept its enrolment. Wazuh lists all
    seven as Active, and each Velociraptor client checked in at 0.77.6.
  - **Templates.** 907 is Alpine 3.25.1 and 908 is Gentoo's 20261220 image.
    Each was imported against its pin, built once and passed
    `packer-smoke.sh`. `dot-alpine` and `dot-gentoo` are full clones of the old
    templates and were not re-cloned.
  - **`phoenix`'s checkout was on a merged side branch** that still held the
    old agent pins, so the playbook would have installed nothing. It is on
    `main` now. Check the branch there before a run.
  - **Not done:** the guests still run windows_exporter 0.31.8. That upgrade
    waits for the Sysmon 15.31 trial on `carbuncle`.
