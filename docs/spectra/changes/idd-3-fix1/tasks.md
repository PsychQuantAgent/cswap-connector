## 1. Reader

- [x] 1.1 "Reader invokes only read-only cswap commands": the reader runs only a member of the closed list. Verify: `ReaderTests` checks the list, that the runner is called from one place, and every row of the example.
- [x] 1.2 "Reader fails open with one message per failure": a line break in cswap's message stays on one line. Verify: the test marked for "a line break in cswap's message", seen failing first.
- [x] 1.3 "Reader decodes the switch settings": exact integers, `(unreadable)`, and unrelated rows skipped. Verify: the tests marked for "numbers and unreadable values" and "rows outside autoswitch", seen failing first.
- [x] 1.4 "Reader decodes each account's own switch settings": an unexpected type does not fail the list. Verify: the test marked for "unexpected types on an account", seen failing first.

## 2. Tool and skill

- [x] 2.1 "cswap_settings reports the switch settings as cswap reports them": one line per entry. Verify: the test marked for "a line break in a setting", seen failing first.
- [x] 2.2 "Tool failures are reported as tool errors": no call after a failed one. Verify: the settings failure test checks the call log, and a later request on the same connection is answered.
- [x] 2.3 "Claude proposes switches and never runs them unasked": the shipped skill holds the rule and the fallback commands. Verify: `SkillTests`.

## 3. Tests that checked less than their example

- [x] 3.1 The second proposal of a session, the SessionStart hook without cswap on PATH, exit code 3 without output, and the type of every content item are checked. Verify: `swift test` passes, 45 tests.
