## MODIFIED Requirements

### Requirement: The estimate never decides

No code that decides or carries out a switch SHALL use the estimate, the pace or the recorded use.

#### Scenario: A queue goes on without an answer

- **WHEN** the estimate says that the account is full soon
- **THEN** the background look still switches only by the percentages and reset times that cswap reports

##### Example: What decides does not know the estimate

- **GIVEN** the sources of the queue and of `switch-at`
- **WHEN** they are searched for the estimate, the pace and the recorded use
- **THEN** none of them uses one
