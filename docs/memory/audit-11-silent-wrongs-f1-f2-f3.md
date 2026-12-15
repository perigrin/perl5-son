---
name: Audit 11 silent wrongs F1, F2, F3
description: 2026-12-15: three silent wrong classes from the final memory-model audit 11, how each was closed, and the printf over-refusal the gates caught
type: project
---

Audit 11 (docs/research/2026-12-14-memory-model-final-audit-11.md) found three
silent wrong classes after audit 16. All three are closed; m6/m7 (map over an
array a callee shrinks) are perl reading freed memory and are not fair wrongs.

- **F1 (chalk):** a feature-class `new` read a package scalar argument at
  program entry, before its store. `construct` in Builder/Calls.pm now reads a
  place argument at the call through its alias (NewArgs + APushAlias + AGet).
- **F2 (producer):** `sprintf` passes its scalars themselves, so a later
  argument's write shows. `_argument_written_later` refuses by name: a call,
  the topic's s///tr, any element store, a passed package scalar written.
- **F3 (producer):** a sort block handing `$a`/`$b` to a callee that may write
  `$_[0]` is refused (`_ab_handed_to_a_writer`).

**Why:** no silent wrong answers.

**How to apply:** `printf` is NOT `sprintf`. Chalk reads printf's list by alias
when it runs, so elements and calls in printf's list are already right. The
first cut refused them too and the gates lost two SAME probes (ttra368,
ttrs148) and three chalk tests. Before widening a producer refusal, check what
chalk already lowers for that op (run the old producer against the case).
