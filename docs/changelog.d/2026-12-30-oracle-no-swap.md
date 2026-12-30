- **`oracle`'s containers get the no-swap drop-in too.** `prometheus` and
  `trinity` had it from earlier the same day; `oracle` lost the same limit the
  same way. Over the 30 days before, the wiki's three containers and the Alloy
  agent's two held at most 218 MiB of swap between them, `wiki-app` 169 of it at
  its own peak.
  - `install-host-units.sh --install --profile wiki` installs the drop-in and
    nothing else, and `--check` on `oracle` fails until it is in place. It is
    installed by hand from `/opt/wiki/HomeLab`
    ([`stacks/wiki/README.md`](../../stacks/wiki/README.md#denying-the-containers-swap-once)).
  - `oracle` has 3.7 GiB of memory, so the cost was read first. Its swap filled
    on 2026-12-08 and again on 2026-12-29, each time within minutes of a reboot.
    The containers cAdvisor reported held under 450 MiB between them both times,
    so what filled it was something else. The cause was not found.
