- **Guards from the 2026-12-21 audit's decisions (items 5, 6, 7 and 9, and
  section 2's guard row).** Each refuses bad input and changes nothing a good
  run does:
  - The Windows build's readiness check in `SetupComplete.cmd` now also refuses
    to start the guest agent while `Panther\unattend-oobe.xml` remains, and
    `scripts/packer-smoke.sh` tests for it over SSH. That file carries the same
    plaintext build and AutoLogon password as the two it already checked. It
    takes effect when the 911 and 912 templates are next rebuilt.
  - `snmp.yaml` is no longer `-diff` in `.gitattributes` (it stays
    `linguist-generated`), so the gitleaks history scan reads its old
    versions, which is where a committed and later removed SNMP community
    would be.
  - The OpenVAS scanner's egress fence on `garuda` accepts ARP replies only to
    the lab domain's six, as it already did for requests. It had accepted
    replies to any host on the segment. `stacks/analyst/README.md` and
    `docs/network.md` now say so. It takes effect when
    `scan0-egress.nft` is next installed from
    [`scan-the-lab-with-openvas.md`](../runbooks/scan-the-lab-with-openvas.md).
  - `scripts/deploy-agent.sh`'s native runtime holds the Alloy `.deb` to a
    sha256 committed in `stacks/observability/alloy/alloy-deb.sha256`, copied
    from the release's `SHA256SUMS`, and refuses a version with no line.
    `scripts/prepare-bloodhound-guest.sh` holds the `sops` binary to
    `SOPS_SHA256` beside `SOPS_VERSION` rather than to a checksum file from
    the same release. Those two lines are now the one place the estate's
    `sops` version is kept, and the three runbooks that install `sops` read
    them from `main`.
  - `collect-appliance-state.sh` fails the keys checks when
    `authorized_keys2` holds a key; `backup-offsite.sh` does not file a
    volume set under `volumes/<STACK>` when its MANIFEST names another stack;
    `backup-volumes.sh` fails a set whose MANIFEST records no recipient rather
    than calling it sealed; `check_mounted_config.py` fails a running
    container whose mount source is missing instead of skipping it; and
    `install-agent-collectors.sh` gives Saruman's iLO, guest-disk,
    guest-service and Zeek mirror rows a requirement `gandalf` lacks, and
    gates `wifi-signal` on `vcgencmd`, which only `heimdall` has, rather than
    `nmcli`.
