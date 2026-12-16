- **The lab domain's root hints stored in AD are removed by the DC role**
  (#1822). The forest kept 13 root-hint records in the domain partition
  (`DC=RootDNSServers,CN=MicrosoftDNS,CN=System`) after #1769 cleared the
  loaded hints and `cache.dns`. They are inert while the service loads its
  hints from `cache.dns`, but a boot-method change or a new DC would read them
  back. `dns_forwarder` now deletes the live `dnsNode` records, idempotently and
  read-only under `--check`. `verify.yml` asserts there are none, and an absent
  container passes. `build-the-lab-domain.md`'s manual steps gain the same
  one-liner.
