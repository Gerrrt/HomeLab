- **The pins nothing watched are watched, and the SOC agents' pins match their
  servers again.** Dependabot moves the servers in `stacks/soc/compose.yaml`
  and cannot read the agents' pins, so those had fallen behind without a word.
  - `check_tool_versions.py`, weekly in *Digest drift*, now also reads
    windows_exporter, Sysmon, `sops`, and `ci.yml`'s Go and age. age is held to
    the package Ubuntu 26.04 ships, since CI tests with the age the hosts' apt
    installs. Go is behind when upstream stops supporting the pinned minor.
  - It fails when an agent pin differs from its server, newer or older: the
    two Windows MSIs and `garuda`'s Wazuh `.deb`. It is not a pull request gate,
    because the Velociraptor MSI is built by the new server after its bump has
    merged and deployed.
  - The Wazuh agents' pins went from 4.14.10 to 4.14.11. The MSI matched the
    vendor's published sha512, and the `.deb` the signed apt index.
  - Velociraptor's client pin went from 0.77.3 to 0.77.6. `odin` was deployed
    at 0.77.6 and repacked the MSI; the base it used matched the digest on the
    GitHub release, and the repack carries the product code pinned here.
  - The first run found windows_exporter, Sysmon, `sops` and Go behind. They
    are reported and not moved here.
  - The pins are not the installs. The six guests and `garuda` move when the
    packages are staged on `odin` and `--tags soc` and `garuda`'s upgrade run.
