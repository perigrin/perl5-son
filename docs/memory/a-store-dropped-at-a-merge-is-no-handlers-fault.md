---
name: a-store-dropped-at-a-merge-is-no-handlers-fault
description: audit 6 U3-U9: `my @e = LIST if C` was stored in the arm and dropped by the join; a one-sided slot in any merge is a `my` with a skip value or nothing; a store op's handler must change bindings, memory or the chain
metadata:
  type: project
---

Audit 6's "stores with no node" were two different holes. The /g match in a
loop body (U9) was a handler that made its node and placed it nowhere: pinned
on the main walk only. `my @e = (7, 8) if $c` (U3) was NOT: the aassign
handler bound @e in the arm's snapshot correctly, and every merge after it --
the void `and`'s TernaryExpr, StackSim::merge's Phis, the loop body's guard
merge -- kept only slots both sides bound (or, in one loop merge, kept the
arm's value on both paths). A guard after the handler could never see it.

**Why:** the drop was at the join, so the rule belongs at the join. Now
StackSim::merge asks $ONE_SIDED for every slot one side lacks:
FromOptree::_arm_intro_skip_value answers with what the pad holds where the
arm was skipped (undef / empty literal), only for a `my` whose nearest
branch-or-block ancestor is the branch (a block's `my` is gone at the join),
and refuses by name where perl's pad keeps an older value (a re-entered
scope -- sub or loop -- and any other write: the `my $x if 0` static, which
perl 5.42 really does: f(0) f(0) f(1) f(0) gives 1 2 3 1).

**How to apply:** when a value goes missing after a branch, look at the merge
before the handler. For a store op, _step now refuses an sassign/aassign/
padsv_store/`/g` match whose handler changed no binding, no memory and no
chain end (t/a-store-op-whose-handler-made-no-store-is-refused.t makes that
guard fail on purpose by switching placement off). Other merge-shaped losses
of the same audit: a multi-exit sub's valueless exit (U5: give it the bare
`return` shape), a foreach `last` edge carrying the iterator (U7: rewrite
every break record the loop made, its own and outer frames' past a mark).

Related: [[a-silent-drop-is-worse-than-a-refusal]], [[the-sixth-final-audit-s-wrong-answers]].
