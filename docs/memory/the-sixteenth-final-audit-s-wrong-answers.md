---
name: the-sixteenth-final-audit-s-wrong-answers
description: "Sixteenth final goal audit 2026-12-11 (read-only), heads d7071645 / 4756d644e: 400 probes (kh*), 62 wrong in 3 classes (57 WRONG at 4269aae8 too, 5 were refused there); one handler per op in every walker now, no store-into-argument builtin wrong; Z1 s///-tr on a package scalar reads its SSA binding (_subst_target :27656, tr :8501), stale in a loop's later passes and after a call/$_[0]/arm/eval write; Z2 a code value called in a $_ loop inside a sub: chalk's reads_topic misses anonymous subs (Builder.pm:392), the LocalAlias is a no-op; Z3 a comparator calling a sub that writes $a/$b by name is not refused (_comparator_writes_ab :26577)"
metadata:
  type: project
---

Sixteenth final audit of the memory-model goal (2026-12-11;
docs/research/2026-12-11-memory-model-final-audit-16.md). Producer d7071645,
chalk 4756d644e. No code changed. 400 probes `kh001`-`kh400`: SAME 163,
REFUSED 175, LOUD 0, **WRONG 62**. Chalk has 313 as rows; the 62 are in
probes/kh, 25 whose wires break L13 in probes/kh/unverified. The verifier
flags none of the 62.

- **The audit-15 fixes hold**, and the three walkers now name only `subst`
  outside control flow, all through `_translate_subst`; match, tr, substr,
  splice, push, local, assignments, chop/chomp, sprintf, join are `_step`
  everywhere. read/sysread/chomp-list/open-to-ref/pos/vec/4-arg substr/
  select/local $/ / each-keys/undef/study/utf8::*/reset/formline: SAME or
  refused by name.
- **Z1 (41)**: `our $g = "aa"; for (1, 2) { $g =~ s/a/b/ }` -- pass 2 runs on
  "aa". `_subst_target` (FromOptree.pm:27656) and tr (:8501) take a package
  scalar's subject from `$sim->lookup($key)`, the last value the walk bound
  (`our $g = "aa"` binds the Constant); nothing drops it at a loop head, a
  call, `f($g)` writing `$_[0]`, an arm, `eval {}`, `${"g"}`, `eval '...'`.
  Every other read of `$g` is an EntryDef at a memory version. 4 (kh136,
  kh138-140) were L13 refusals before the audit-15 fix moved the loop's
  s/// to the shared handler; kh298 a B::SoN refusal.
- **Z2 (15)**: `sub run { my $c = shift; $c->() for 1, 2 } run(sub { print $_ })`
  prints nothing. The wire is right (LocalAlias, then the indirect Call);
  chalk's Control.pm:305 lowers the alias only if `reads_topic` (:1340),
  which scans `_all_nodes` (Builder.pm:392): program + package subs, not
  anonymous subs. Any package sub reading `$_` makes it SAME.
- **Z3 (6)**: `sub bump { $a .= '.' } sort { bump(); $a cmp $b } @a` -- the
  Y3 refusal checks the comparator's own ops and calls handed `$a`/`$b`,
  not a callee writing the package `$a` by name.

**Lessons.**
- An SSA binding of a package variable is a register copy of memory: any
  op that asks the binding before memory is stale past a back edge or a
  call. Grep `lookup($key)` / `lookup(_stash_key` for package keys.
- A probe loop that runs once (kg213's `for my $i (1)`) cannot see a stale
  loop-carried value: loop at least twice and print every pass.
- Moving a handler onto the shared one can turn a refusal into a wrong
  answer (kh136: L13 before, WRONG after): re-run the old refusals' shapes
  after a "one handler" fix, not only the old WRONGs.
- A consumer's liveness scan must cover every graph a call can reach;
  anonymous subs are reached by code values, not by name.
- A refusal of "writes `$a`" must close over calls, like a ModSet does.

Related: [[the-fifteenth-final-audit-s-wrong-answers]], [[a-format-a-handler-and-a-comparator-each-say-what-they-store]].
