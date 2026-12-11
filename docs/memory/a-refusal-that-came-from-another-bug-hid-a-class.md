---
name: a-refusal-that-came-from-another-bug-hid-a-class
description: "Audit 16's five regressions (kh136 kh138-kh140 kh298) fixed (audit-16, 2026-12-11): their refusals were side effects of Y2 (the loop body's own s/// left the stacked gvsv in the list: an unversioned EntryDef, L13; in grep, two values: 'no single predicate value'); audit 15's fix removed the side effect and exposed Z1 (_subst_target's package branch took the subject from the walk's SSA binding). Fixed at the root: the subject is an EntryDef at the current memory version; 26 other Z1 s/// probes print perl's answer too (left in probes/kh, out of scope)"
metadata:
  type: project
---

Branch audit-16 (producer), audit-16-c (chalk: the five kh rows).

- **Cause.** d7071645 sent the loop body's `s///` through `_translate_subst`,
  which pops the stacked subject. The old copy left the `$g` its gvsv pushed
  on the stack: in a list it rode along as an `EntryDef` at no memory version
  (the loader refused it, L13: kh136 kh138-kh140); as a grep predicate it was a
  second value (B::SoN refused it: kh298). With the stack right, the wire
  verified and the real bug under it showed: `_subst_target`'s package branch
  took the subject from `$sim->lookup($key)`, the value bound before the loop
  (Z1), so every pass after the first substituted into it.
- **Fix.** `_subst_target` (FromOptree.pm, the GV branch) reads the subject
  by the gvsv read's rule: a binding the key holds as a foreach alias or a
  loop-carried Phi (`@ALIAS_BOUND_KEYS`, `@LOOP_PHI_KEYS`) is the variable;
  otherwise `EntryDef($g, mem => $sim->memory)` with the binding's stamp. The
  first cut read memory always and lost 3 SAME (kf282 kf283 kh377: an `our`
  foreach iterator is the pass's alias, which memory does not hold). Test:
  t/an-s-on-a-package-scalar-reads-it-from-memory.t (the subject on the wire;
  the deparser spells `$main::g =~ s///` from the EntryWrite whatever the
  subject is, so it is no witness).
- **Wider than the five.** The rule is shared: 26 of the 57 other kh WRONG
  (Z1 `s///` on `our $g`/`$main::g` in a loop or after an unbound write) print
  perl's answer now. They stay in probes/kh, not rows (that task fixed only
  the five). Still WRONG: Z1's `tr///` (the `tr` handler's own lookup) and
  `$_` (the `$main::_` branch's lookup), Z2, Z3.

**Lessons.**
- A refusal that is the side effect of another bug guards nothing once that
  bug is fixed: before a "one handler" fix, ask why each refused neighbour
  refused, and re-run them after.
- A deparsed round trip cannot see a wrong subject input when the deparser
  spells the store from the name: test the wire.

Related: [[the-sixteenth-final-audit-s-wrong-answers]], [[a-format-a-handler-and-a-comparator-each-say-what-they-store]].
