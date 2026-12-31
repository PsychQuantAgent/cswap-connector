# plan-rules Specification

## Purpose

The user's own rules for the use of their accounts, kept on this Mac for the next proposal.

## Requirements

### Requirement: Rules are recorded in the user's words

`plan-rules --add <text>` SHALL store the text, optionally with `--rules`, `--account`, `--at` and `--after-reset`, and SHALL print what was stored. These options SHALL be checked, and only Claude SHALL read them, for the next queue that it proposes. What is printed SHALL NOT say that the program carries a rule out. With options, it SHALL show them as what the rule stands for. `--list` SHALL show every rule with its number, and `--remove <number>` SHALL remove one. Numbers SHALL NOT be used again. The rules SHALL be stored only in the plugin's data directory. A file that cannot be read SHALL be reported and not overwritten.

#### Scenario: A rule without an option

- **WHEN** the user records "never switch during a meeting"
- **THEN** the output has the text and the time, and no options

##### Example: Only the words

- **GIVEN** no rule
- **WHEN** `plan-rules --add "never switch during a meeting"` runs
- **THEN** the output has the text and the time

#### Scenario: A rule with options

- **WHEN** the user records a rule with `--at 90`
- **THEN** the output shows the option as what the rule stands for, and says that only Claude uses it

##### Example: Read for the next proposal

- **GIVEN** no rule
- **WHEN** `plan-rules --add "leave b early" --account b@example.com --at 90` runs
- **THEN** the output has `stands for: --account b@example.com --at 90`, says that Claude reads it before it proposes a queue, and does not say `carried out`

---
### Requirement: A recorded rule is never agreement

Recording a rule SHALL NOT set or change a queue or start a switch, and nothing that sets or changes a queue or switches SHALL read the recorded rules.

#### Scenario: There is a queue

- **WHEN** a rule is recorded while there is a queue
- **THEN** the queue goes on unchanged

##### Example: Only the command itself reads them

- **GIVEN** the sources of the program
- **WHEN** they are searched for the recorded rules
- **THEN** only the code of `plan-rules` uses them
