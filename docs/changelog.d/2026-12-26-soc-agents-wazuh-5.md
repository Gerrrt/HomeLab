- **The SOC agents move to Wazuh 5.0, phase 5 of
  [ADR-0219](../adr/0219-re-platform-the-soc-onto-wazuh-5-starting-with-scratch.md).**
  `roles/soc_agents` pins the 5.0.0 MSI and `stacks/soc/linux-agents.yaml`
  pins `garuda`'s 5.0.0 `.deb`. Each hash was checked against Wazuh's
  published one: the MSI against its `.sha512`, and the `.deb` against the
  5.x apt index, whose `InRelease` carries a good signature from the Wazuh
  Signing Key. The change reaches the agents when
  [`move-the-soc-agents-to-wazuh-5.md`](../runbooks/move-the-soc-agents-to-wazuh-5.md)
  is run ([#1176](https://github.com/Gerrrt/HomeLab/issues/1176)).
  - **Why now.** Since the cutover, the 5.0 manager has not run the six
    Windows guests' event logs through its detections, because 4.14 agents
    send Windows events in a form 5.0 does not decode. Wazuh's migration
    guide says to keep that time short. The cutover's record said the agents
    needed nothing done, which was true of connecting and not of
    detection.
  - **An upgrade, not a re-enrolment.** The 5.0 MSI installs over 4.14 and
    keeps each agent's ID, key and `ossec.conf`. The role passes it nothing
    on an upgrade, since the Windows package ignores the enrolment settings
    then anyway.
  - **Each agent is given the manager's CA,** which a 5.0 agent verifies the
    manager against on 1517. A package upgrade does not bring it, and without
    it the agent connects but verifies nothing. The role runs
    `wazuh-agent-auth --certs-only` with a token made with `--no-credential`,
    the manager's address and its CA's pin, new in `phoenix.env` as
    `LAB_WAZUH_ENROLLMENT_TOKEN`. It isn't a secret. `verify.yml` checks
    that the CA is in place.
  - **A fresh install** on a rebuilt domain enrols on 1517 with that token
    and the enrolment password. It has not been run yet. The next rebuild is
    the first, and `verify.yml` and the dashboard check it.
  - **`scripts/stage-agent-msis.sh` fetches from `production/5.x`,** where
    5.x packages are published without 4.x's `-1` in their names.
  - **There is no way back for an agent.** A 5.0 agent cannot connect to a
    4.14 manager, so rolling `odin` back after this means reinstalling 4.14 on
    all seven.
