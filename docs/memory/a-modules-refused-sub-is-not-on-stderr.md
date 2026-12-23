---
name: a-modules-refused-sub-is-not-on-stderr
description: T1 was never complete - B::SoN prints only the PROGRAM's refused subs, a followed module's go into the wire's `refused` alone, so a count of stderr read 0 where the lib has 78
metadata:
  type: project
---

2026-12-23: chalk's whole lib, compiled through a program that loads every
module, has 78 refused subs of 41 kinds (44 in Target::LLVM::Builder, 12 in
IR::Analysis). Commit 4b13757b says "T1 holds every sub of chalk's lib"; that
is wrong. The pure Perl producer refuses the same 78: the C port did not
cause them.

**Why:** `_warn_skipped` warns unless the sub is a followed module's
(`_cv_module`). The count filtered stderr for GAP|dropped|skipped.

**How to apply:** count `keys $wire->{refused}->%*` of the decoded wire, never
stderr.

Measured the same day, 72 random chalk tests: producer 46% of the time, lli
20%, chalk's own perl about 10%. One hello-world program: loading B::SoN
0.25s of the producer's 0.34s; lli 0.14s, 0.06s with --jit-kind=orc-lazy.
Compiling chalk can speed an ordinary test by that 10% at most. A self-hosted
T2 test costs about 32s in the producer and 37s in the loader before it is
refused.
