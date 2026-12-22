- **`gjallarhorn` had a tunnel up on 2026-12-22, and the documents said it had
  none.** The read that day looked for `wg-c2` only. An interface named `wg0`,
  raised by hand, was up with no firewall on the guest. Its one peer had last
  answered at 00:31 UTC, about 20 hours before it was found, and only `sshd` was
  listening. [`security.md`](../security.md)'s redirector row now says so.
  - [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) §3 removes an
    older `wg0` before `wg-c2` comes up, since both want `10.99.0.1/24`.
  - §4 also tests that Hicks reaches the console, where it tested only that
    others do not, and gives a way back in once the fence loads at boot.
    `gandalf`'s commands there and in §5 run from the Mac: `phoenix`, which the
    runbook named, cannot reach it over SSH.
  - §4's table said ping is admitted from VLAN 30. The rule admits it from any
    address that arrives on `eth0`, and the table now says that. The ruleset is
    unchanged, and still not applied.
