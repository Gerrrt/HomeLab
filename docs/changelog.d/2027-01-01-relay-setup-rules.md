- **The steps that set up an unconstrained delegation relay now have rules.**
  The [2026-12-28 exercise](../exercises/2026-12-28-ucd.md) found four that
  raised nothing. Each has one now, proved on replayed events only:
  - `homelab-100139`: an additional DNS name added to a computer account.
  - `homelab-100140`: a computer's Kerberos encryption types set to a value
    that is not a known-good one. Windows writes 28 itself at boot, so the rule
    reads the value, which the custom decoder now keeps.
  - `homelab-100141`: an RC4 or DES service ticket granted. 100131 saw only the
    refused request.
  - `homelab-100142`: the `\efsrpc` pipe opened on a DC, the MS-EFSR coercion.
    The same calls over `\lsarpc` or straight over TCP are still not seen, and
    the exercise's records do not say which way its coercion went.
  - **The DCs did not log most of this.** `ds_audit` now audits writes to the
    two attributes, and the DCs' audit GPO now includes Detailed File Share
    (5145), which also logs every SYSVOL file a member reads. None of it takes
    effect until `lab-domain.yml` runs with `--tags gpos,audit` and the rules
    are loaded on `odin`.
  - 100132 and 100142 cover the second forest's `zodiark` too. It gets the same
    audit GPO, from `second-forest.yml`, once it is built.
  - **Correction to
    [2026-12-27](2026-12-27-spooler-coercion-detection.md):** `homelab-100132`
    read a Sysmon event the lab never writes, because the vendored
    sysmon-modular config excludes the `\spoolss` pipe. Its replay case passed
    on an invented event. It now reads the 5145, which also names the caller
    and its address.

  Refs [#2568](https://github.com/Gerrrt/HomeLab/issues/2568).
