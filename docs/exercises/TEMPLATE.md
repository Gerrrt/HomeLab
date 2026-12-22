# YYYY-MM-DD: Short name of the exercise

**Date:** YYYY-MM-DD · **Operator:** you · **Issue:** #N, if one exists ·
**Re-run of:** link to an earlier exercise, or *none*

## Objective

One or two sentences: what this exercise tests, and which detection it is
meant to prove or disprove.

## Scope

- **Attacker:** the host or VM the activity came from.
- **Targets:** the lab hosts it touched. Lab domain or range only.
- **Window:** start and end time, with the time zone, so the logs can be
  pulled for exactly this period.
- **Lab state:** anything switched on for this run, such as which deliberate
  weakness tags were enabled
  ([ADR-0083](../adr/0083-give-the-lab-domain-its-deliberate-weaknesses-as-switchable-tags.md)).

## Techniques

One row per step, in the order run. Describe the activity, not the payload.

| # | Time | ATT&CK ID | Technique | Tool | What was done |
| --- | --- | --- | --- | --- | --- |
| 1 | hh:mm | T0000 | Name | Tool | One line |

## Expected detections

Written before the run, so the result cannot shape the expectation.

| # | Source | Expected rule or signal |
| --- | --- | --- |
| 1 | Wazuh / Velociraptor / Loki | Rule ID or query, and what it should show |
| 2 | Zeek (`fenrir`) | **Network-evidence row — always present.** The log and the line it should hold (e.g. `kerberos.log`, `conn.log`), or Loki `{host="fenrir",job="zeek"}`. Fill it even when the expectation is that Zeek shows nothing |
| 3 | Suricata (`morpheus`) | **Network-evidence row — always present.** The alert (SID / signature), or pfSense *Services → Suricata → Alerts*. Suricata is alert-only. Fill it even when the expectation is that Suricata shows nothing |

## Observed

| # | Detected? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| 1 | Yes / Partly / No | Source and delay | Alert text summarised, not pasted with secrets |

The network sensors each get their own row below, even when nothing fired: a
blank here is a gap in the exercise, not a clean result. "No" is an answer.

| Source | Saw it? | Where, and how long after the step | Notes |
| --- | --- | --- | --- |
| Zeek (`fenrir`) | Yes / No | `fenrir` log or Loki, and delay | What the line showed, or that none did |
| Suricata (`morpheus`) | Yes / No | `morpheus` alert or pfSense, and delay | What the alert showed, or that none did |

## Gaps and fixes

For every *No* or *Partly* above: why it was missed, and what changes.
Each fix links the issue or PR that makes it.

## Lessons

What this exercise taught, in a few lines.
