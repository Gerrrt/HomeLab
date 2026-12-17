- **Wealthfolio's MCP server is on, for the household's own tools.**
  [ADR-0220](../adr/0220-turn-on-wealthfolios-mcp-server-for-the-households-own-tools.md)
  supersedes the MCP bullet of ADR-0177 §7 so that StonkSmith's
  `wealthfolio --push` can write each account's nightly snapshot into
  Wealthfolio instead of a monthly CSV import. `/mcp` needs a Personal Access
  Token made by a signed-in session, its `Host` is pinned to
  `wealthfolio.matrix.elysium`, and tool calls are audited. A token stays on a
  household machine with only the scopes its tool needs; Connect, the AI
  assistant and addons stay off.
