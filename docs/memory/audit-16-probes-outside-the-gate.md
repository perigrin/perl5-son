# Audit 16 probes outside the gate

2026-12-14. Of the 23,928 probes under docs/research/son-ir-audit-2026-11-19/probes,
2,830 were not in chalk's gate set (t/data/audit-probes). Run directly, they gave
39 silent WRONG answers that no gate saw. All 1,601 missing ones (yp13 dropped)
are now mirrored into chalk's gate set, so a regression in them fails the gate.

## The five classes and what was done

| Class | Shape | Fix |
|---|---|---|
| A (10) | tr/// or `$_` s/// on a package scalar in a loop or after a writer | `_package_subject_now`: the Z1 rule (memory read unless alias or loop Phi) for every in-place subject |
| B (15) | a code value called in a sub's foreach/map/grep over `$_` | chalk `_all_nodes` walks anon sub bodies (via `$anon->sub->graph`); `reads_topic` had missed them |
| C (6) | a sort block calling a sub that writes `$a`/`$b` | refused by name; `_scalar_stored` is `_scalar_written` without call arguments, so `sort { $a->v cmp $b->v }` still lowers |
| D (7) | `sprintf("%s %s", $g, $g++)` | refused by name when an op between the read and the call writes the scalar |
| E (1) | `@_` read after `shift @a` where `f(@a)` passed the elements | refused by name in a sub some call passes array elements to directly |

## Lessons

- **A probe outside the gate is a probe nobody checks.** My own 1620382c (the
  FAKE-multiconcat read rule) turned the %s cases of class D from a loader refusal
  into a silent wrong. The gate passed because no gated probe had that shape.
- **Measure perl before writing a refusal's scope.** perl frees a removed array
  element from `@_` when the call passed it directly (`f(@a)`, `f(@$r)`), not when
  a map or foreach alias passed it (`map { f($_) } @a` keeps it). The first,
  callee-only version of the E refusal broke an existing lowered case.
- **Check that perl itself is deterministic.** yp13 iterates `values %h`, and its
  output depends on hash order: perl prints 8 or 9 from run to run. Screen new
  probes by running perl 5 times before gating them.
- **The program-wide write scan missed bare code refs in the stash.** A sub that
  nothing names as a glob (`sub f2 { ... }` called only from another sub) is a CODE
  ref in `%main::`, not a GLOB. `_package_scalars_written` skipped it, so its
  writes were found only later, lazily.
- **An AnonSub's body is `$anon->sub->graph`.** `$anon->graph` is undef for a
  wire-loaded node.
