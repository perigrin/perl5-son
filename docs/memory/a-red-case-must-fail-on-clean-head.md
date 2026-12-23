---
name: a-red-case-must-fail-on-clean-head
description: "A test case added after the fix, or guessed from the fix's shape, can pass on HEAD; run it on a clean worktree of HEAD before trusting it"
metadata:
  node_type: memory
  type: feedback
  modified: 2026-12-22T00:00:00.000Z
---

A Chalk refusal often needs a combination of program facts, not the one the
fix names. Fixing "an argument perl aliases (Phi) passed where a sub writes
@_" for `for (1 .. $n)`, my first two test programs (a $_ write; a sub
writing $_[0]) passed on HEAD: the refusal needed the loop body to call a sub
that shifts @_, and `$_ *= 2` in the body sent it down another path.

Keep a clean worktree of HEAD (`git worktree add /tmp/.../sh-chk HEAD`), copy
the new test there, and see it fail for the expected reason before counting
it as RED. Shrink the original failing program rather than writing a new one
from the fix's description.
