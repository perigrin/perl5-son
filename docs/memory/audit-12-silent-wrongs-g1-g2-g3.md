---
name: Audit 12 silent wrongs G1, G2, G3
description: 2026-12-15 Opus audit 12 found 22 WRONG in three producer classes; all refused by name; .= is APPEND with its target first
type: project
---

Audit 12 (Opus, docs/research/2026-12-15-memory-model-final-audit-12.md,
probes in docs/research/son-ir-audit-2026-11-19/probes/m/) found 22 silent
WRONG, all older than the week's work:

- G1: `$x = $x . E` where E writes $x (STACKED multiconcat; target is the LAST kid).
- G2: a sort block outside package main whose $a/$b a callee may write
  (perl sorts with the current package's $a/$b).
- G3: sprintf with a later map/grep (aliases elements) or a match that sets $1.

All three are refused by name in FromOptree (fd5d80db). Result: 64 SAME,
66 REFUSED, 0 WRONG on the 130 probes; y17 moved SAME to REFUSED (its write
changes nothing).

**Lesson:** `$x .= E` is a multiconcat with OPpMULTICONCAT_APPEND and its
target is the FIRST kid; perl appends after the operands run, and chalk
already gets it right. The first G1 refusal read the last kid as the target
and lost gated SAME xxu59; b0e4c32b skips APPEND.

**How to apply:** before refusing an op form, check every flag variant of the
op (APPEND, TARGMY, FAKE) for where its target sits, and run the gated
probes before pushing.
