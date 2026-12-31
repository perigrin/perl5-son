---
name: a-slower-compiled-run-is-a-finding
description: A fix that was right made the compiled T2 far slower and every test passed; compare the CPU time of a self-compile with the last one, and sample its stack when it differs
type: feedback
---

B::SoN began to take a reference to `$h{K}` in `$h{K} //= CALL`, as perl picks the element first. T2 keeps
a hash with such an element in another storage, whose lookups walked every pair. No test failed: the
compiled T2 had used 71 minutes of CPU, where the whole run took 39 before, and was not done.

**Why:** the right answer at a new cost looks the same as the right answer.
**How to apply:** look at the CPU time (`ps -o time`), not at how long it has run beside other work. Then
`gdb -p PID -batch -ex 'thread 2' -ex 'bt 60'` a few times: the same function each time is the cause.
A special case in T2's runtime for "the ordinary storage" needs a look at each other storage.
