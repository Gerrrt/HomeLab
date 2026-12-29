- **`odin` was compared with the repository, and rule `100132` was loaded.**
  Containers, image digests and Compose config hashes all matched. The indexer
  held 24 of the 25 detection rules: `homelab-100132`, the `spooler` detection
  merged on 2026-12-28, had never been loaded, because on Wazuh 5.0 a pull does
  not load a rule. `scripts/wazuh5_ruleset.py load` passed all 91 replay cases,
  and the live detector now runs all 25. The rule is still proved on replayed
  events only.

  Three current-state passages were wrong and are corrected:
  [`run-a-scratch-investigation.md`](../runbooks/run-a-scratch-investigation.md)
  said soc's Wazuh was 4.14 and named an index template and a retention policy
  the repository no longer has;
  [`build-the-lab-domain.md`](../runbooks/build-the-lab-domain.md) said
  `spooler` had no rule for its use, below a table that lists one; and
  [`stacks/soc/README.md`](../../stacks/soc/README.md) said 4.14's volumes and
  directories were still there as the rollback.
