# Where the truth lives

Each fact has one authority. Other documents restate it, and CI checks that
they agree.

| For | The authority is |
| --- | --- |
| Hosts, addresses and segments | [`docs/network.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/network.md) |
| The rack and the parts in it | [`docs/hardware.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/hardware.md) |
| How data flows, and which stack runs where | [`docs/architecture.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/architecture.md) |
| Metrics, logs, dashboards and alerts | [`docs/observability.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/observability.md) |
| The threat model and what is withheld | [`docs/security.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/security.md) |
| What the household's data is and where it goes | [`docs/privacy.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/privacy.md) |
| What is outstanding, and what is left to buy | [`docs/roadmap.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/roadmap.md) |
| What happened, dated | [`docs/changelog.md`](https://github.com/Gerrrt/HomeLab/blob/main/docs/changelog.md), and the newest entries in `docs/changelog.d/` |
| Why something was chosen | [`docs/adr/`](https://github.com/Gerrrt/HomeLab/tree/main/docs/adr), the decision records |
| How to do an operation | [`docs/runbooks/`](https://github.com/Gerrrt/HomeLab/tree/main/docs/runbooks) |
| What an exercise found | [`docs/exercises/`](https://github.com/Gerrrt/HomeLab/tree/main/docs/exercises) |
| An image's version | its stack's `compose.yaml`, and for an image built here, the digest-pinned `FROM` of its Dockerfile; nowhere else |

## Generated blocks

Some tables in the READMEs are written by a script from their sources, between
`BEGIN GENERATED` markers. Edit the source, such as a systemd unit's
description or schedule, run `make docs`, and commit both. CI fails when a
generated block is stale.

## The network diagram

The diagram is hand-written SVG drawn from the network and hardware
documents, with a PNG rendered from it. Both are committed, and CI fails when
one is changed without the other.
