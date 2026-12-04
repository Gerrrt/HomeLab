- **Wealthfolio is decided for the sensitive tier, and not yet built.**
  [ADR-0176](../adr/0176-add-wealthfolio-to-the-sensitive-tier-for-investments.md)
  adds it as the household's investment and net-worth tracker beside Actual,
  which stays the budget ([#2059](https://github.com/Gerrrt/HomeLab/issues/2059)).
  The pinned image was measured under the tier's hardening. It never runs
  unclaimed, its database is encrypted under a key that therefore has to be
  kept with the backups, and its Connect sync, AI assistant, MCP server,
  addons and custom price providers stay off. Custom providers can reach
  private addresses on purpose, so no setting can make them safe on VLAN 99.
