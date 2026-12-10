- **The lab-domain rebuild's full run now applies nothing new, and the local
  Administrator rotation stops changing on every run**
  ([#2184](https://github.com/Gerrrt/HomeLab/issues/2184)). Of the changes the
  2026-12-09 Phoenix drill's full run reported, three on the DCs were first
  applications, not drift: the stage loop in
  [`build-the-lab-domain.md`](../runbooks/build-the-lab-domain.md#rebuild-from-the-pipeline)
  stopped at `authgen`, so the full run was the first to make the honey
  account, set the machine account quota to 0 and disable Print Spooler on
  both DCs. The loop now names every tag, and the step asks for two clean full
  runs. `dns_forwarder` already compares before it writes; its `changed` line
  most likely came from the `forest` stage, earlier in the same appended log,
  since bahamut's recap of 3 counts only the other three. On the four non-DCs, `roles/base` no longer
  asks `win_user` to test the password by logging on: it keeps a PBKDF2
  fingerprint of the password it set, readable by SYSTEM and Administrators
  only, and sets it again only when that or the SAM's set time differs. A
  guest built before this sets it once more on its next run.
