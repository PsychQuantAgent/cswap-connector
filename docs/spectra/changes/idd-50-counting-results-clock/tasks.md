## 1. Implementation

- [x] 1.1 "Frequent switching is prevented": a switch of `switch-at` that was taken back. Verify: `SwitchResultTests`, `QueueRandomTests`.
- [x] 1.2 "A switch by hand pauses the queue": a new queue, and a look in between. Verify: `SwitchResultTests`, `QueueRandomTests`.
- [x] 1.3 "The queue switches by itself at the limit" and "At 100 the limit itself is the threshold": the clock goes back. Verify: `SwitchAtQueueTests`, `SwitchAtStartTests`.
