# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

**A queue is a switch queue now: it switches by itself at the limit.** Until now a queue asked at 80%, 95% and 98% and, without an answer, stayed with the account. That it could switch by itself was hidden behind a rule (#49).

- **Switch queue, limit, reminder.** The queue switches at the *limit* of the account in use, without a question. A *reminder* is a tag on one account, such as `queue remind a@example.com 80 90`, and only tells. With `--before-reset` it also tells 2 days, 1 day and 12 hours before quota of that account expires unused
- **Nothing is said without a reminder** about percentages or quota that expires, so a limit that you set is reached in silence (#48). You still hear of what needs you: a login, a pause, a weekly limit below 100% without another account, a switch that has failed more than once, a new order after an extra reset. The line about a limit without another account now also comes at the default limit
- **Breaking:** the questions are gone, and so are `queue rules`, `--ask-at`, `--go-on` and `--wait`, and for the tool the action `rules` with `askAt`, `goOnWithoutAnswer` and `leaveAt`. `--leave-at` is now `queue limit --default <pct>`, for the tool `defaultLimit`. The old forms are refused with what takes their place
- **Breaking:** in the JSON of `cswap_queue`, `defaultLimit` and the `reminder` of each account take the place of `rules` and `question`
- **After the update,** a queue that was set to wait for your answer is paused and says so once. It goes on, and then switches by itself, only after you have agreed. A queue that switched by itself already goes on as before. Sessions that are still open with 0.10 do not know reminders: when one of them changes the queue, the reminders are lost
- `queue switch` refuses an account at its limit, because the queue would leave it again at once. Raise the limit first
- The dialog says what you agree to in the first 45 characters of its first line, so that it can be read on a phone
