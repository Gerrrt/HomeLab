- **Deploys and CI close three gaps from the 2026-12-21 audit.**
  - `converge.sh` refuses an unsigned commit that the hold on code
    (ADR-0207) lowers its target to, as it refuses an unsigned tip. Only
    `--allow-unsigned` deploys it. A new self-test fixture covers both cases.
  - The configured hold is recorded as `homelab_deploy_hold_minutes`.
    `DeployHoldOff` goes to the phone once a host has had it at `0` for an
    hour. `CONVERGE_EPOCH` and `CONVERGE_NOW` count
    only under `CONVERGE_UNSAFE_SELF_TEST`, as the other seams do.
  - CI's *Validate configs* job now runs three checks that only `make validate`
    ran: `check_ingest_bind.py`, the vendored Wazuh cert tools' pin check for
    soc and scratch, and a build of the OpenCanary decoy image with `pip check`
    on each pull request. `validate.sh` builds the decoy too.
  - The guest OpenTofu module's three outputs had no consumer and are gone.
