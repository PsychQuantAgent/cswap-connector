## MODIFIED Requirements

### Requirement: Rules are recorded in the user's words

`plan-rules --add <text>` SHALL store the text, optionally with `--rules`, `--account`, `--at` and `--after-reset`, and SHALL print what was stored. These options SHALL be checked, and only Claude SHALL read them, for the next queue that it proposes. A rule without options SHALL be shown as a note only. `--list` SHALL show every rule with its number, and `--remove <number>` SHALL remove one. Numbers SHALL NOT be used again. The rules SHALL be stored only in the plugin's data directory. A file that cannot be read SHALL be reported and not overwritten.

#### Scenario: A rule without an option

- **WHEN** the user records "never switch during a meeting"
- **THEN** the output says that it is a note only and that the program cannot carry it out

##### Example: A note only

- **GIVEN** no rule
- **WHEN** `plan-rules --add "never switch during a meeting"` runs
- **THEN** the output has the text and `note only`

### Requirement: A recorded rule is never agreement

Recording a rule SHALL NOT set or change a queue or start a switch, and nothing that sets or changes a queue or switches SHALL read the recorded rules.

#### Scenario: There is a queue

- **WHEN** a rule is recorded while there is a queue
- **THEN** the queue goes on unchanged

##### Example: Only the command itself reads them

- **GIVEN** the sources of the program
- **WHEN** they are searched for the recorded rules
- **THEN** only the code of `plan-rules` uses them
