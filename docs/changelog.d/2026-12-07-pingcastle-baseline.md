- **The lab domain's first clean PingCastle run, and the baseline it sets.**
  With every weakness tag off and the honey account on, the pinned PingCastle
  release scores the domain 70. `scripts/pingcastle_report.py assert` passes:
  all six rated-tag checks hold (the five weakness tags off, the honey account
  on), and the 29 other rules the report raises are recorded in
  `ansible/pingcastle.json` under `accepted`, each with a reason — deliberate
  lab defaults (no LAPS, no Protected Users, NTLMv1 allowed, service accounts
  without AES, the honey account's `adminCount`) and the DC audit scoped to
  what the detections need (ADR-0188, ADR-0194). The run also fixed
  `pingcastle.yml`: its `delegate_to: localhost` tasks inherited the PDC's
  winrm connection and ran `powershell` on `phoenix`, failing before the check
  could start; they now pin a local connection and a POSIX shell.
  [ADR-0193](../adr/0193-rate-the-lab-domain-with-pingcastle-against-the-weakness-tags.md),
  [`rate-the-lab-domain-with-pingcastle.md`](../runbooks/rate-the-lab-domain-with-pingcastle.md).
  This recorded clean run satisfies
  [#2136](https://github.com/Gerrrt/HomeLab/issues/2136).
