## REMOVED Requirements

### Requirement: MCP server exposes exactly two read-only tools

**Reason**: The user wants to read and change the queue through the MCP server.

**Migration**: "Two MCP tools read and change the queue".

## ADDED Requirements

### Requirement: Two MCP tools read and change the queue

The MCP server SHALL expose `cswap_usage`, `cswap_switch_preview`, `cswap_queue` and `cswap_queue_change`. `cswap_queue` SHALL return the order, the account in use, the resets, the rules, and whether the queue is paused and why. `cswap_queue_change` SHALL set the whole order, the percentage at which the queue asks, or pause, resume and stop, and SHALL return the queue before and after. Its description SHALL say that it is only for the user's request. No tool SHALL switch an account or set the queue to go on without an answer.

#### Scenario: An account is moved

- **WHEN** Claude passes the same accounts in another order
- **THEN** the answer shows both orders, and no account is switched
