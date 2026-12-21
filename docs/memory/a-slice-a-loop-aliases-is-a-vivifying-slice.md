---
name: a-slice-a-loop-aliases-is-a-vivifying-slice
description: `grep/map/for` over `@a[LIST]` / `@h{LIST}` creates the elements (aslice/hslice OPf_MOD); on the wire one Slice with vivify, a memory version -- owner decision
metadata:
  type: project
---
A slice a foreach, map or grep aliases makes every element it names exist:
`grep {defined} @f[0..4]` grows a 2-element `@f` to 5. In the optree this is
only the `M` flag (OPf_MOD) on the same `aslice`/`hslice` a read uses;
`pp_aslice` passes it to `av_fetch` as lval. With run-time indices there is
no fixed count of elements to unroll.

The owner chose ONE NODE: `Slice` with `vivify => 1` (no `place`), put on
the memory chain with `_place` (mem_in + mem_out) where it stands. Chalk lowers
it to `t2_aslice_alias_viv` / `t2_hslice_alias_viv` (elv_a_viv / elv_h_viv per
index); chalk's wire invariant L10 accepts `vivify` on such a Slice. The
deparser spells it `(grep { 1 } @a[...])` -- a bare `@a[...]` reads and
creates nothing (silent wrong; its deparse test caught it).

**Why:** found self-hosting chalk's tools/self-host.pl
(`grep {defined} @fail[ 0 .. ( $next || 10 ) - 1 ]`). The wire already had
vivifying Subscript places for one element; a slice needed the list form.

**How to apply:** `_alias_slices_made($cv, $loop, $sim)` names the slices a
loop would make elements of; the slice handler in `_step_op` builds the
vivifying Slice for them and marks `%SLICE_VIVIFIED`; `_alias_list_gap` still
refuses any it did not build, and every slice passed to a CALL (chalk's call
argument path is separate -- lower it there before lifting that refusal).
