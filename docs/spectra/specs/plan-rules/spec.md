# plan-rules Specification

## Purpose

The user's own rules for the use of their accounts, kept on this Mac for the next proposal.

## Requirements

### Requirement: Rules are recorded in the user's words

`plan-rules --add <text>` SHALL store the text, optionally with `--rules`, `--account`, `--at` and `--after-reset`, and SHALL print what was stored. Options that a plan would refuse SHALL be refused. A rule without options SHALL be shown as a note that the program cannot carry out. `--list` SHALL show every rule with its number, and `--remove <number>` SHALL remove one. Numbers SHALL NOT be used again. The rules SHALL be stored only in the plugin's data directory. A file that cannot be read SHALL be reported and not overwritten.

#### Scenario: A rule without an option

- **WHEN** the user records "never switch during a meeting"
- **THEN** the output says that it is a note only and that the program cannot carry it out

---
### Requirement: A recorded rule is never agreement

Recording a rule SHALL NOT start or change a plan, and nothing that runs a plan SHALL read the recorded rules.

#### Scenario: A plan is running

- **WHEN** a rule is recorded while a plan runs
- **THEN** the plan goes on unchanged
