- **The weekly audit's sandbox starts, and its proof can pass.** This corrects
  the 2026-12-01 entry on the audit sandbox failing closed: as written, it
  could not have run. The audit has not run since that change. The same job,
  moved into the private review repository, failed closed on its first run on
  2026-12-03 for two reasons.
  - On the ubuntu-26.04 runners, the AppArmor profiles
    `bwrap-userns-restrict` and `unprivileged_userns` strip the nested user
    namespace that Claude Code's sandbox makes, so every command failed. A new
    step, *The sandbox can nest*, unloads them and stops the job before
    Claude runs if a nested namespace still cannot be made.
  - The probe, `touch ~/sandbox-probe`, was refused by Claude Code's
    permission check ("outside the working directories") before it reached
    the sandbox. A file probe under `.git` is refused as "sensitive" too. The
    probe is now `git ls-remote https://example.com/probe.git`: the
    permission rules allow it, the sandbox's network proxy blocks it, and
    *Prove the sandbox was on* passes only on Claude Code's report of that
    block. [`security.md`](../security.md) says so.
