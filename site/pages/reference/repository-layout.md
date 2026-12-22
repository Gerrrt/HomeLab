# Repository layout

What each top-level directory holds. Most directories with more in them than
their name says have a README of their own, which GitHub shows under the link
below. The catalogues (`controls/`, `slo/`, `capacity/`, `atomics/`,
`gamedays/`) explain themselves in the header comment of their files instead.

| Path | What it holds |
| --- | --- |
| [`stacks/`](https://github.com/Gerrrt/HomeLab/tree/main/stacks) | One directory per Docker Compose stack: the observability stack, the household tier, the media stack, the wiki, the lab's own stack, the SIEM, a disposable scratch copy of it, the network sensor, the attack-path graph and the analyst workstation's collector. Each README covers its services and what it deliberately leaves out. |
| [`packer/`](https://github.com/Gerrrt/HomeLab/tree/main/packer), [`tofu/`](https://github.com/Gerrrt/HomeLab/tree/main/tofu), [`ansible/`](https://github.com/Gerrrt/HomeLab/tree/main/ansible) | The lab: VM templates, the guests cloned from them, and the Active Directory domain's configuration. |
| [`secrets/`](https://github.com/Gerrrt/HomeLab/tree/main/secrets) | SOPS-encrypted secrets, and how to work with them. |
| [`scripts/`](https://github.com/Gerrrt/HomeLab/tree/main/scripts) | Bootstrap, render, validate and every checker, each listed by purpose with the `make` target that runs it. |
| [`systemd/`](https://github.com/Gerrrt/HomeLab/tree/main/systemd) | The timers that back up, verify and converge, with their schedules. |
| [`docs/`](https://github.com/Gerrrt/HomeLab/tree/main/docs) | The current-state documents, the decision records, the runbooks, the exercises and the changelog. |
| [`controls/`](https://github.com/Gerrrt/HomeLab/tree/main/controls), [`slo/`](https://github.com/Gerrrt/HomeLab/tree/main/slo), [`capacity/`](https://github.com/Gerrrt/HomeLab/tree/main/capacity) | The control catalogue, the service-level objectives and the capacity model, each checked by CI. |
| [`atomics/`](https://github.com/Gerrrt/HomeLab/tree/main/atomics), [`gamedays/`](https://github.com/Gerrrt/HomeLab/tree/main/gamedays) | Planned attack techniques for the lab, and failure drills for the estate. |
| [`vex/`](https://github.com/Gerrrt/HomeLab/tree/main/vex) | VEX statements answering vulnerability findings that do not apply. |
| [`site/`](https://github.com/Gerrrt/HomeLab/tree/main/site) | This site's pages, its navigation and its stylesheet. |
| [`.github/`](https://github.com/Gerrrt/HomeLab/blob/main/.github/OVERVIEW.md) | The workflows, the ruleset on `main`, Dependabot and the templates. |
| [`Makefile`](https://github.com/Gerrrt/HomeLab/blob/main/Makefile) | Every entry point. `make help` lists them. |

## The documents at the root

| File | What it is |
| --- | --- |
| [`README.md`](https://github.com/Gerrrt/HomeLab/blob/main/README.md) | The tour, with the diagram and the stack. |
| [`SECURITY.md`](https://github.com/Gerrrt/HomeLab/blob/main/SECURITY.md) | How to report a problem, and where what is already known is listed. |
| [`CONTRIBUTING.md`](https://github.com/Gerrrt/HomeLab/blob/main/CONTRIBUTING.md) | How a change is made and what it must carry. |
| [`GOVERNANCE.md`](https://github.com/Gerrrt/HomeLab/blob/main/GOVERNANCE.md) | Who decides, and how. |
| [`TRUST.md`](https://github.com/Gerrrt/HomeLab/blob/main/TRUST.md) | Each claimed control, and where it is seen proven. |
| [`CLAUDE.md`](https://github.com/Gerrrt/HomeLab/blob/main/CLAUDE.md) | Working rules for an AI session, true for anyone. |
