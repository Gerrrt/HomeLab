- **`gjallarhorn`'s firewall is applied.** `inet c2_in`, from
  [`build-gjallarhorn.md`](../runbooks/build-gjallarhorn.md) §4, was loaded on
  the guest on 2026-12-22 and enabled at boot. The unfenced `wg0` tunnel found
  that day was removed first.
  - The same tests passed before and after a reboot. From Hicks, `sshd` answered
    and the console port was refused only for want of a listener. From
    `phoenix`, `sshd` answered and the console did not. From `alexander`,
    `22`, `31337` and `8443` all timed out, where `22` had connected before.
  - The rules for the redirector's tunnel wait for a tunnel. They have been
    tested only in a network namespace on `phoenix`.
  - [`security.md`](../security.md)'s rows for `gjallarhorn` and its redirector,
    and §4, said written and not applied. They now say applied.
