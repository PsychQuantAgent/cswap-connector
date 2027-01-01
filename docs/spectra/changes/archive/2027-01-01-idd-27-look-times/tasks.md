Every Example has a test, with the marker `spectra-scenario: <capability> / <Scenario> / <Example>`.

## 1. The times

- [x] 1.1 "The time to the next look follows the distance", used by "An ordinary end of an answer costs almost nothing", "The question comes at a break" and "A queue can go on without an answer". Verify: `LookTimesTests`.
- [x] 1.2 "The time between two reads", "Arguments are checked before watching starts" and "It can outlive the terminal and the session". Verify: `LookTimesTests`.

## 2. Reads in the background

- [x] 2.1 "Reader bounds every cswap call by a timeout", "Reader fails open with one message per failure" and "A look in the background holds up nobody". Verify: `LookTimesTests`.

## 3. Text

- [x] 3.1 README, skill, changelog. Verify: read them.
