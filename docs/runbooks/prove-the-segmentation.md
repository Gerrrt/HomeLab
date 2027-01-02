# Runbook: Prove the segmentation with packets

**Target:** every segment but the switch LAN, one probe run from a host on each
**Time:** about an hour, most of it moving a laptop between Wi-Fi networks and a cable
**You will need:** the Mac with this repository checked out, `desktop-02`
with a checkout and Python 3.12 or later, a shell on `oracle` and on `phoenix`
from the Mac, the Degens and Skids Wi-Fi passwords, a USB network adapter for
the CasaBonita cable, and Grafana open to watch the alerts

[ADR-0192](../adr/0192-prove-segmentation-with-packets-from-each-segment.md)
decides this. `scripts/check_firewall_claims.py` proves every day that the
ruleset says what [`firewall-claims.yaml`](../firewall-claims.yaml) says. This
proves the packets agree: a host on each segment tries one listener in every
segment, and the firewall on each of its addresses, and `assert` judges the
whole set against the claims. Run it once a quarter, and after any change to
a VLAN interface, a switch port's PVID or a rule above a *Block access to …*
row.

> [!NOTE]
> **The runs from Skids, Degens, CasaBonita and ImaginationLAN each raise an
> alert.** A run from one of them also tries every other segment's canary on
> ports 7 and 9 ([ADR-0196](../adr/0196-sweep-two-ports-per-canary-so-the-segment-proof-trips-its-alert.md)):
> eighteen blocked attempts at eighteen distinct destination:port pairs. That is
> over the ten lines of the lab and media `*AttemptedLateralMovement` rules, and
> the ten pairs of the guest and IoT ones. The sweep is not judged. The alert fires about five minutes after the
> run and resolves about ten minutes later, so note each run's time, and
> record which alerts fired. On 2026-12-07, before the sweep, only
> `MediaAttemptedLateralMovement` did
> ([#2157](https://github.com/Gerrrt/HomeLab/issues/2157)).

**One interface at a time.** A Mac with a USB adapter still on Hicks and its
Wi-Fi on Degens sends everything but `10.0.10.x` out of the cable, and the
run reads as five crossings from Degens that never happened. That is what
the first Degens run on 2026-12-07 did. `probe` now asks the route for every
target and refuses when any leaves from another address, but turn the other
interface off before each run anyway.

The probe needs only `python3`, 3.12 or later (an older one fails to parse
it), and `docs/segment-proof.json`. Where there is
no checkout, copy both and pass `--decl`. Never run it with a port changed in
the JSON: `--check` keeps the canaries off the decoy's ports, and a hand edit
would not be checked.

## 1. Check the declaration

On the Mac, in the checkout, on a fresh `main`:

```bash
python3 scripts/segment_proof.py --check
mkdir -p ~/segment-proof
```

It prints nothing and exits 0, or names what in `segment-proof.json` no
longer matches `network.md`, `firewall-claims.yaml` or the decoy. Fix that
first, in a pull request.

## 2. Hicks, from `desktop-02`

From `desktop-02` (`10.0.50.90`), not the Mac. *Allow HTTPS to LAN Switch*
passes all of Hicks to `neo`, but `neo`'s own filter answers only its `mgmt`
list, and `desktop-02` is the one Hicks host on it. A run from any other Hicks
host fails on `neo` and leaves every other run's `neo` row `unproved`, since
the Switch LAN has no run of its own. In PowerShell, in the checkout:

```powershell
mkdir $HOME\segment-proof -Force | Out-Null
py -3 scripts\segment_proof.py probe --from Hicks -o $HOME\segment-proof\hicks.json
```

Copy `hicks.json` to `~/segment-proof/` on the Mac. It refuses to run if any
target's route leaves from an address off Hicks, so a VPN or a second
interface shows up here rather than as a wrong result.

## 3. Winterfell, from `oracle`

From `oracle`, not `prometheus`: `prometheus` is the host-scoped source of
several passes and of the decoy, so a run from it proves less.

```bash
scp scripts/segment_proof.py docs/segment-proof.json oracle:/tmp/
ssh oracle 'python3 /tmp/segment_proof.py probe --from Winterfell --decl /tmp/segment-proof.json' \
  > ~/segment-proof/winterfell.json
ssh oracle 'rm /tmp/segment_proof.py /tmp/segment-proof.json'
```

## 4. ImaginationLAN, from `phoenix`

The same way as `oracle`, so the run uses the Mac's checked copy:

```bash
scp scripts/segment_proof.py docs/segment-proof.json phoenix:/tmp/
ssh phoenix 'python3 /tmp/segment_proof.py probe --from ImaginationLAN --decl /tmp/segment-proof.json' \
  > ~/segment-proof/imaginationlan.json
ssh phoenix 'rm /tmp/segment_proof.py /tmp/segment-proof.json'
```

Not from `Saruman` or `gandalf`: each is named by a pass to `prometheus`, and
their runs would expect the canary on Winterfell to answer.
`LabAttemptedLateralMovement` should fire within about five minutes; note whether it does.

## 5. Degens and Skids, on their Wi-Fi

Turn off the Mac's wired service, then join the guest Wi-Fi:

```bash
networksetup -setnetworkserviceenabled "USB 10/100/1000 LAN" off
route -n get 10.0.40.30 | grep interface    # en0
python3 scripts/segment_proof.py probe --from Degens -o ~/segment-proof/degens.json
```

Then join the IoT Wi-Fi and run it again with `--from Skids` into
`skids.json`. `GuestAttemptedLateralMovement` and
`IoTAttemptedLateralMovement` should each fire; note whether they do. Turn off any VPN first, and put
the Mac back on Hicks afterwards.

## 6. CasaBonita, on a cable

CasaBonita has no Wi-Fi. In the media room, unplug `streambox`'s lead, plug
the Mac's USB adapter in with it, turn the Mac's Wi-Fi off, and wait for a
`10.0.40.x` lease:

```bash
networksetup -setairportpower en0 off
networksetup -setnetworkserviceenabled "USB 10/100/1000 LAN" on
route -n get 10.0.10.1 | grep interface     # the adapter, not en0
python3 scripts/segment_proof.py probe --from CasaBonita -o ~/segment-proof/casabonita.json
```

Plug `streambox` back in and turn the Wi-Fi on. `MediaAttemptedLateralMovement` should fire; note whether it does.

## 7. Judge the set

Back on Hicks:

```bash
python3 scripts/segment_proof.py assert ~/segment-proof/*.json --strict --skip "Switch LAN"
```

The switch LAN is skipped on purpose: no `neo` port carries it but the trunk
([`close-the-firewall-to-its-segments.md`](close-the-firewall-to-its-segments.md)).
It is still a destination in every other run.

- **Exit 0:** every attempt did what the claims say, and every blocked result
  has a control.
- **A `FAIL` row** is a crossing the claims deny that happened, or a path
  they grant that did not. Read the row's *Expected* column for the rule it
  rests on. If the packets are right and the claims are wrong, rerun
  `check_firewall_claims.py` first; it reads the ruleset, and a difference
  there is the real finding. If both agree and the packets disagree, treat it
  as [`respond-to-a-security-alert.md`](respond-to-a-security-alert.md) would
  a `TerminalSegmentReachedInternalNetwork`.
- **An `unproved` row** means no run reached that canary, so silence could be
  the canary being down. Bring it up and rerun the segment it belongs to.
- **The `Sweep from …` lines** name the alert each swept run should have
  raised, with the run's start time. Check each against Grafana's alert
  history. A `Sweep attempts … that reached` line is not a failure the
  claims can judge, because they say nothing about ports 7 and 9, but
  something on a terminal segment reached another segment's host: read it as
  you would a `FAIL`.

## 8. Record it

Add a changelog entry file, `docs/changelog.d/YYYY-MM-DD-segment-proof.md`,
with the counts line `assert` printed, which segments were skipped, and which
of the four alerts fired. Paste the table only if something failed. The JSON
files stay on the Mac; they hold nothing that is not already in `network.md`,
but they are not needed in the repository. The first full run was recorded
on 2026-12-07 ([#2134](https://github.com/Gerrrt/HomeLab/issues/2134)). The first with the sweep, on
2026-12-08, raised all four alerts
([#2157](https://github.com/Gerrrt/HomeLab/issues/2157)).
