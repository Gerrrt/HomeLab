- **The watch room shows the commands, the network and the alerts.** While a
  replay plays on the kingdom map, three screens under it type out what the
  attacker ran, what Zeek on `fenrir` recorded and what `odin` raised
  ([ADR-0243](../adr/0243-show-a-runs-commands-and-network-records-in-the-watch-room.md)).
  Both recorded runs have them. The lines come from the runs' own logs, with
  machine names for addresses. One command is left out of each run because it
  can carry a password, and `scripts/test_kingdom.mjs` refuses the common shapes
  of a secret.
