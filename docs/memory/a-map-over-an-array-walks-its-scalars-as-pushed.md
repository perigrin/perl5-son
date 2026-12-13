---
name: a-map-over-an-array-walks-its-scalars-as-pushed
description: "A map or grep over ONE array whose block may move it (an unknown callee, a push/shift) was refused (`an array flattened into a call's or a map's list ... after a later operand may move`; 53 chalk lib subs, Chalk::IR::UseInfo::id). The wire now says what perl does: an AliasList node of the array, made before the loop -- its element scalars (aliases); the loop counts it and reads its elements by memory. Chalk lowers it as an args (alias) array, NewArgs + AAppendAlias. Owner chose this design (new wire op) on 2026-12-13. The deparser refuses it by name"
metadata:
  type: project
---

Found ranking chalk lib's producer refusals (2026-12-13). The wire's loop
re-read the live array each pass (Count and Subscript at the loop's memory
Phi): with the refusal bypassed chalk printed `1,3 left 1` where perl prints
`1,2,3 left 0` (a callee shifting @$r). Stores through an element (`1,2,99`)
and a block writing $_ were already right; only reshapes differed.

**Why:** perl pushes the element SVs before the block runs. A snapshot of the
cells (not of their values -- AAppend copies values, AAppendAlias keeps cells)
is exactly that list. Caveat: on a non-RC-stack perl (5.44 default) a shift or
`@$r = ...` in the block FREES the pushed SV and perl reads freed memory
(`1,1,8`, or a panic); chalk reads the scalar it took, which is what an
RC-stack perl answers. The m2 probe matches perl only because the freed SV was
not reused.

**How to apply:** only where the old refusal would fire, and only for a lone
array (`_refuse_moved_handed_on(snap => 1)`, %SNAP_LIST keyed by the
mapstart/grepstart op). A foreach over one array still walks it live (perl
does). A list of several items (`grep {...} (@$x, $o->m)`, Chalk::IR::Graph::
component) stays refused: its AliasList would have to be made where the item
stands, before the later operand's call -- chalk floats it. Tests:
t/a-map-over-an-array-walks-its-scalars-as-pushed.t (producer),
t/bootstrap/ir/llvm-a-map-walks-the-scalars-it-pushed.t (chalk, through lli).
