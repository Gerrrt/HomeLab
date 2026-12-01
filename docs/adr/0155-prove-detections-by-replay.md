# ADR-0155: Prove detections by replaying their input, and add Zeek to what is replayed

**Status:** Accepted · 2026-12

## Context

The outside gap analysis recorded in the changelog on 2026-11-30 asked for a
"proof-of-detection loop": detections written as code, each tested by
replaying the input it should catch, with a test that fails when the
detection is gone. It proposed Sigma rules converted to LogQL, PCAP replay
through Suricata and Zeek in CI, deception (OpenCanary, honey credentials,
honeyfiles) and scored exercise records.

Most of the Loki half already exists, which the analysis could not see:

- `scripts/test_loki_rules.py` boots the pinned Loki, pushes each test's
  fixture lines and runs every rule's own expression. It refuses to start
  unless each rule has a case that fires and a case that does not (#843).
- `LokiRulerWatchdog` and `LokiRulerSilent` prove the ruler is evaluating and
  delivering to Alertmanager.

What is replayed nowhere is packets. `check_detection_config.sh` runs `zeek
--parse-only` over `local.zeek` and the vendored JA4 package
([ADR-0069](0069-vendor-the-ja4-scripts-into-the-sensor-stack-rather-than-build-an-image.md)). A Zeek release or a
re-vendor that loads cleanly but writes a different or empty `ja4` passes it.
Every hunt in the lab's Loki that keys on `ja4` would then go quietly blind.

## Decision

**A detection is proven by replaying the input it reads and checking the
output against a value computed outside the detection. Each replay has a
fixture that removes the detection and must fail. Zeek joins Loki under this
rule now. The rest of the proposed loop waits for its own decisions.**

- **`scripts/test_zeek_replay.py`.**
  - It builds a TLS client connection from an ImaginationLAN address in
    plain Python bytes: no packet library, and no binary committed.
  - It replays the capture through the pinned image with the production
    `local.zeek` and `ja4/`, with `-C` as compose runs it.
  - It checks that `ssl.log` carries the server name and a `ja4` equal to
    the one the script computes from the same ClientHello. The script
    implements FoxIO's specification independently of the vendored code.
  - It checks that `conn.log` marks the client `local_orig`, which is what
    `Site::local_nets` is for.
  - It then replays the same capture with an empty `ja4` package, and that
    run must fail the check.
- **Where it runs.** CI runs it inside *Validate configs*, through
  `require-no-skip.sh`. `scripts/validate.sh` runs it with the Loki tests'
  skips contract, and `make test-zeek-replay` runs it on its own.
- **In the controls catalogue** ([ADR-0154](0154-keep-a-controls-catalogue-joined-to-existing-evidence.md))
  this is `DET-01`, together with the Loki behaviour tests. Its evidence is
  the required check *Validate configs*.

## Alternatives considered

- **Sigma rules converted to LogQL in CI.** Declined. The estate's rules are
  LogQL already, and each is behaviour-tested against its own source's line
  format. Sigma would add a converter and its dependencies to translate rules
  that already exist, and the converted output would still need these tests.
- **Committed PCAPs**, from a public corpus or the lab. Declined. A lab
  capture can carry what `security.md` withholds, and a public one carries a
  licence and someone else's traffic. A capture built from bytes in the test
  says exactly what it contains, in a diff a reviewer can read.
- **Checking `ja4` against the value Zeek printed on the first run.**
  Declined. That pins whatever Zeek wrote, right or wrong. The independent
  implementation is what makes this a proof.
- **Suricata replay.** Not possible from this repository. Suricata runs as
  the pfSense package on `morpheus`, configured in its GUI
  ([`enable-suricata.md`](../runbooks/enable-suricata.md)), so CI holds no
  ruleset to replay against.

## Consequences

- A Zeek image bump, or `vendor-ja4.sh` at a new commit, that changes the
  `ja4` Zeek writes fails CI before it reaches `fenrir`. If a re-vendor
  changes the specification itself, `ja4()` in the test changes in the same
  PR, and that is a diff to read.
- Only the TLS client path is replayed. JA4S, JA4H, JA4T and the Kerberos
  ticket logging are not yet. Each would need its own built exchange.
- **Not decided here.** These are left to their own ADRs, because each
  changes the house or needs the lab, not this repository:
  - deception on the household and lab segments (OpenCanary, honey
    credentials in the lab domain, honeyfiles on `smaug`), which needs
    segment placement and firewall rules;
  - a live canary that pushes a benign trigger through the deployed pipeline
    and checks Alertmanager, which needs a route that cannot page;
  - scored exercise records, which need exercises to have been run.
