## REMOVED Requirements

### Requirement: MCP server exposes exactly two read-only tools

**Reason**: The user wants to read and change the queue through the MCP server.

**Migration**: "The MCP server exposes four tools".

## ADDED Requirements

### Requirement: The MCP server exposes four tools

The MCP server SHALL expose `cswap_usage`, `cswap_switch_preview`, `cswap_queue` and `cswap_queue_change`, and nothing else. The first three SHALL be marked as read-only, the last one not. No tool SHALL switch an account. The server SHALL answer `initialize` without reading cswap or the queue.

#### Scenario: The list of tools

- **WHEN** a client lists the tools
- **THEN** it gets four, and their annotations say which one changes something

##### Example: Four tools and their hints

- **GIVEN** the program runs as an MCP server
- **WHEN** the client lists the tools
- **THEN** the four names are there, and `readOnlyHint` is false only for `cswap_queue_change`

### Requirement: cswap_queue shows the queue

`cswap_queue` SHALL return the text of `queue show` first and the same facts as JSON after it. A cswap that cannot be read SHALL NOT be an error of the tool.

#### Scenario: The queue is looked at

- **WHEN** Claude calls `cswap_queue`
- **THEN** it gets a text that the user can read, and JSON

##### Example: Text first, then JSON

- **GIVEN** a queue of a and b
- **WHEN** `cswap_queue` is called
- **THEN** the first text lists both accounts with the next one, and the second is JSON with `accounts`, `rules` and `next`

### Requirement: cswap_queue_change does what the command does

`cswap_queue_change` SHALL take one of the actions `set`, `add`, `remove`, `move`, `rules`, `pause`, `resume` and `stop`, and `dryRun` for the first five. It SHALL use the code and the lock of the command, and SHALL return the queue before and after. Input that does not fit SHALL be an error of the tool with one sentence that says what is wrong. Going on without an answer SHALL have a parameter of its own, and its description SHALL say that it is only for a user who said this clearly in the conversation. The answer SHALL say in plain words that later switches are then made without asking.

#### Scenario: An account is moved

- **WHEN** Claude passes `move` with an account and a position
- **THEN** the answer shows both orders, and no account is switched

##### Example: Moved to the second place

- **GIVEN** a queue of a, b and c
- **WHEN** `move` is called with c and position 2
- **THEN** the answer shows a, b, c before and a, c, b after, and cswap got no `switch`

#### Scenario: Wrong input

- **WHEN** a parameter is missing, unknown or belongs to another action
- **THEN** the tool returns an error with one sentence, and nothing is stored

##### Example: Move without a position

- **GIVEN** a queue of a and b
- **WHEN** `move` is called without a position
- **THEN** `isError` is true, the text names `position`, and the order is the same

#### Scenario: Going on without an answer

- **WHEN** Claude passes `goOnWithoutAnswer: true`
- **THEN** the answer says that the queue switches without asking from now on

##### Example: Said in plain words

- **GIVEN** a queue that waits
- **WHEN** `rules` is called with `goOnWithoutAnswer: true` and `dryRun: true`
- **THEN** the answer says that later switches are made without asking, and nothing is stored
