---
name: compile-chalk-s-tests-not-one-liner-parity
description: "Owner's priority (2026-12-11): the headline metric is how much of chalk's own t/** (and the corpus) compiles and runs like perl, not one-liner probe parity; no more edge-case audit loops; rank work by test files unblocked. Baseline: 1 of 72 sampled t/ files passes, 82 of 227 lib modules lower fully"
metadata:
  type: feedback
---

The owner, 2026-12-11: "Being able to parse the corpus is a better test than
iterating over tens of thousands of one liner probes. We are still working
toward self-hosting the subset rather than total perl parity."

- **Why.** Audits 10-16 found 10-77 WRONG each in ever narrower classes; each
  fix was new correctness work, not validation of the change. The goal is
  self-hosting the subset chalk is written in.
- **How to apply.** Rank work by how many chalk `t/**` files it unblocks.
  Edge-case WRONG probes go to the backlog unless one blocks a test file.
  A fix still gets TDD and the gates; just do not launch audit loops.
- **Baseline** (self-host measurement, heads d7071645 / 4756d644e): 72 of
  1,010 t/ files sampled (fixed seed): 1 passes (TAP same as perl); first
  failures B::SoN 21, loader 41, T2 9. lib/: 82 of 227 modules lower and run;
  974 of 1,695 subs lower. Top blockers by files: a call argument read via
  `@_` (18), file-level code beyond `our` data (11), `Harness::LLI::lli`'s
  exits merging an unknown call (8, one sub), T2 slices (9), string eval (7).
- **Cascade.** One refused sub in any module a test loads makes the loader
  refuse the program, so fix B::SoN refusals in shared modules first.
