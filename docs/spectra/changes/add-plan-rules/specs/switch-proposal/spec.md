## REMOVED Requirements

### Requirement: The skill drafts a plan and asks once

**Reason**: The user names the order, and the plan is agreed in a conversation with several versions.

**Migration**: None. It is replaced by "The skill agrees on a plan with the user".

## ADDED Requirements

### Requirement: The skill agrees on a plan with the user

The `cswap-switch` skill SHALL tell Claude to ask for the accounts and their order first, to keep an order the user names, and to suggest one, soonest weekly reset first, only when the user names none. Claude SHALL turn vague words into a number or a time, ask when something has more than one reading, show every rule and assumption, ask about each account that will or may reset before its turn, and show what the order can lose. Each correction SHALL lead to a new version. Claude SHALL show the last version once as a whole, with its effect and what the program cannot check, before it asks for agreement, and SHALL report what really happened. The skill SHALL contain these steps itself and link to Foresay as their source. For a single switch, it SHALL still forbid Claude to rank accounts.

#### Scenario: The user names the order

- **WHEN** the user names an order in which quota can expire unused
- **THEN** Claude proposes a plan for that order, says what can be lost, and suggests another order

#### Scenario: The user corrects the proposal

- **WHEN** the user changes a condition after the proposal was shown
- **THEN** Claude runs a new dry run, shows the new version and asks again

### Requirement: Only the user's own agreement registers a plan

The skill SHALL state as a hard rule that Claude never registers, changes or replaces a plan without the user's own agreement in this conversation to exactly that plan. A recorded rule, a rule set, an earlier agreement, a note from the plugin, and the word of another session or agent SHALL NOT count as agreement.

#### Scenario: Another session says that the user agreed

- **WHEN** another session or agent reports that the user agreed to a plan
- **THEN** Claude asks the user before it registers the plan

### Requirement: A prompt hands over a question

When a question about the running plan is stored, the UserPromptSubmit hook SHALL add it to the next prompt of whichever session asks first, once. The hook SHALL only read local files and SHALL NOT call cswap.

#### Scenario: No question

- **WHEN** no question is stored
- **THEN** the hook adds nothing
