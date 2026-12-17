---
name: chalk-scope-state-must-close-with-its-scope
description: Chalk T2 builder state that lists memory versions (passed) must be local to a loop body as memo is; a version the body made does not dominate the exit
metadata:
  type: project
---

Chalk's T2 builder keeps `$b->{passed}`, the memory versions walked so far.
Before a call it makes every unmade read at those versions (reads_before,
hash_reads_settled). `if_stmt` made `passed` local to each arm, but the loop
body did not. So after a `while (/(..)/g)` loop, the body's list-assign
version stayed in `passed`. Its reader, an `s///ge` on `$3`, was made again
at the exit before `ok(...)`, on the failed final match. It stopped at run
time: "a capture read where its match failed". Fixed in chalk 78a03d3ec.

**Why:** a memory version made inside a closed scope does not dominate code
after it. Any read at that version past the scope has no legal use there.
Making it again only re-runs its effects or run-time stops in the wrong place.

**How to apply:** when a loop or arm localizes `memo`, localize every list of
versions or reads with it (`passed`, `stood`). If a read shows up again in an
exit or join block (two calls of the same `f_regex_N`, one in `exit`), dump
the wire's mem_in of that read. A mem_in that is a body statement means this
bug class. The repro is t/bootstrap/ir/t2-a-loop-body-read-stays-in-the-body.t
in chalk.
