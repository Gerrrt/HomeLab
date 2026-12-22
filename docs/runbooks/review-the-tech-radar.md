# Review the tech radar

Once a quarter, read every row of the tech radar against the repository, move
what has changed, add what is new, and move the review date
([ADR-0198](../adr/0198-keep-a-quarterly-tech-radar-written-from-the-decisions.md)).
The weekly End-of-life watch opens an issue, *Tech radar review is due*, once
the last review is more than a quarter old, and closes it when the date moves.
The household data map's quarterly hand review rides the same reminder (§3).

**Time:** about 45 minutes, the data map included. **Where:** any checkout, a
cloud session included. Nothing here touches a host or a secret.

## 1. Read every row

Open [`docs/radar.yaml`](../radar.yaml). For each blip, ask:

| Question | If not |
| --- | --- |
| Does each ADR it cites still say this? Look for a later ADR that supersedes it | Cite the newer decision, or move the blip |
| Is a **trial** blip now proven: has it run for a quarter, with something that would fail if it stopped? | Leave it in trial, or move it to adopt and say what proves it in the PR |
| Is an **adopt** blip still in use? A stack retired, a tool replaced | Move it to hold, citing the ADR that retired it |
| Is a **hold** blip still declined for the reason given? | Leave it. Taking it off hold is a new ADR, never a radar edit alone |
| Is an **assess** blip still undecided after two reviews? | Decide it: an ADR that adopts or declines it, then move the blip |

## 2. Add what is new

List the ADRs accepted since the last `reviewed` date:

```bash
git log --since="$(sed -n 's/^reviewed: //p' docs/radar.yaml)" --diff-filter=A --name-only --format= -- docs/adr/
```

Each one that adopts, trials or declines a tool, platform, practice or
language gets a blip. A decision about a host, an address or a single
setting does not.

## 3. Review the household data map

The same quarter, the same sitting: the hand review the data map asks for
([`privacy.md`](../privacy.md),
[ADR-0199](../adr/0199-keep-a-household-data-map-written-from-the-ledger.md)).
CI fails a row that claims more than its networks allow. It cannot see a
service that sends more than its row says, so read each one.

Open `stacks/sensitive/services.yaml`. For each service, ask:

| Question | If not |
| --- | --- |
| Does its `egress` still name everything the app sends out, and to whom? Check the release notes of each image bump since the last review for a new fetch, update check or telemetry | Add the flow to `egress`, or turn it off in the app and say so in the PR |
| Does a service with a route off its host still need it? | Move it onto an internal network, as Immich's and Paperless's databases were |
| Do `holds`, `data` and `state` still say what it keeps and where? | Correct the row |

Then `make docs` rewrites the map in `privacy.md`. Name the services you
changed in the same PR as the radar, or say that none changed.

## 4. Move the date, write the tables, open the PR

Set `reviewed:` to today, then:

```bash
make docs                         # rewrites docs/radar.md from radar.yaml
python3 scripts/check_radar.py    # the radar's own rules
```

Open a pull request with both files, and the data map's if §3 changed it.
Say in it which blips moved and why. A changelog entry is needed only when a
ring changed.
