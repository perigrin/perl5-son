---
name: self-compile-first
description: Run Chalk's self-compile first in a full validation; it found a regression that every other suite passed
metadata:
  type: feedback
---

2026-12-29: captures with a memory input passed 1,088 B::SoN files, 851 T2 files and
25,900 probes. T2 then refused its own source: `$d ? $2 : 1` after a call, with the match
inside an `&&`. The self-compile was the last step, three hours in.

**Why:** it is one large program with shapes nobody thought to test.
**How to apply:** start it first. It takes 25 minutes, and a refusal shows after 10.
`SON_WIRE_JOBS=3` makes wire-verify.t take 22 minutes, not 62. Related: [[a-match-keeps-its-groups-with-its-op]]
