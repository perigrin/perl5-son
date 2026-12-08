---
name: the-tenth-final-audit-s-wrong-answers
description: "Tenth final goal audit 2026-12-08 (read-only, run on Opus at the owner's request in place of Fable), heads 6d622be3 / 0c4ca7760: 245 probes (kb*) over twelve memory-model areas, 10 wrong in 1 producer class T1, not in the memory model and not in chalk's lib: an in-place op (op=, ++/--, 4-arg/lvalue substr) on `($x = $y)` with $y in memory writes $y -- audit 9's S2 fixed for tr alone"
metadata:
  type: project
---

Tenth final audit of the memory-model goal (2026-12-08;
docs/research/2026-12-08-memory-model-final-audit-10.md). Producer 6d622be3,
chalk 0c4ca7760. No code changed. 245 hand-written probes `kb001`-`kb245`:
SAME 196, REFUSED 35, LOUD 4, **WRONG 10**. Chalk has 234 as rows; the 10 and
kb140 (verifier: unversioned `my @a` read in a named sub) are in probes/kb.

- **T1 (10)**: `($x = $y) += 5`, `(my $t = $s)++`, `++($x = $y)`,
  `substr(my $t = $s, 0, 1, 'J')`, `substr(my $t = $s, 1, 1) = 'E'`, with $y
  in memory (`\$y`, a counting tr; for ++ also `our $Y`): the handler takes the
  PadAccess/EntryDef of the source the sassign left on the stack as its slot,
  writes $y, and $x is $y's old value. FromOptree.pm ++ :12815/:13046/:12957,
  op= :15646 (prefers the stack's targ to `_assign_target`'s), substr :13300,
  :16056. Promoted $y: right or refused by name.
- **Lesson: a fix for one in-place op over a copy is one op short.** S2's fix
  (0b91abe8) taught only tr; the rule "an in-place op on an sassign writes the
  sassign's target" belongs to every in-place handler. Probe every in-place op
  when fixing one of them.
- Twelve areas were clean: package scalars in loops, dynamic methods,
  effectful builtins, may-fault division, eval/local/$@, back edges, aliasing,
  closures, short-circuit arms, element/slice stores, coercions.
- LOUD: `$o->$coderef()`/`$o->$m` from can (ka073 again), `$h{a}{b}[2] = 1`
  (two-level autoviv store stopped in chalk), `-"-foo"`.
