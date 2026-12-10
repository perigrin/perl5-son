---
name: an-in-place-op-on-an-assignment-writes-its-target
description: "Audit 10 T1 (audit-10, 2026-12-08): op=, ++/--, 4-arg and lvalue substr on `($x = $y)` / `(my $x = $y)` took the read of $y the assignment left on the stack as the slot and wrote $y; now one rule, _assigned_my_targ (the assignment's `my` target) + _pad_slot (what an lvalue padsv of it pushes), used by ++, op=, substr and tr; a non-`my` target refuses by name; a bound read (`my $t = $Y; $t++`) is a value, not a place; 10 WRONG -> SAME"
metadata:
  type: project
---

Branch audit-10 (producer), audit-10-c (chalk: the 10 kb rows).

| op | was | now |
|---|---|---|
| `++`/`--` | popped operand (PadAccess $y / EntryDef $Y) was the slot | `_copy_slot_targ($op->first)` -> `_pad_slot` of $x; an EntryDef/FieldAccess reached through a pad binding with a memory input (`$bound_read`) is a value, not a name to store into; the demoted-slot store needs `$old->targ == $targ` |
| `op=` | `$lvalue_targ` from `$inputs[0]` (PadAccess $y) | `$first->targ` when `$inner_target`; the demoted-slot store needs the PadAccess's targ to be `$lvalue_targ`; `$field_compound` not over a binding |
| 4-arg / lvalue substr | pinned over PadAccess $y | `inputs[0]` = `_pad_slot` of $x; `_address_taken` demotes the assignment's `my` target |
| `tr///` (S2) | own `$lv->last` padsv test | `_assigned_my_targ` too (its S2 unpinning stays) |

`_assigned_my_targ` = `_assign_target` when that is a padsv, padsv_store or a TARGMY op (`$t .= $s`). A target that is no `my` scalar (`($X = $y)++`, `($a[0] = $y)++`, `substr($T = $s, ...)`) refuses: "GAP: an increment of / a mutating substr of an assignment into <op> is not yet lowered" -- these were silent WRONG too with $y in memory. op= into a package scalar or element already had design 3.

**Lessons.**
- A pad's binding is a value. `my $t = $Y; $t++` wrote $Y (WRONG before T1, outside the audit's probes): the `++` arms keyed on the node TYPE of the bound value, and a read EntryDef looks like the name token. Tell a place from a value by `mem_operand`, not by class.
- Fix the in-place rule once, at "which slot does this op write", and route every in-place handler through it -- S2 fixed one op and left four.
- Not fixed: `my $t; ($t = $n) += 3` on a class field in a method emits `my $$?0` (deparser) and chalk refuses it (PadAccess `$$?0`) -- the same before this change.

- Audit 11 found two more consumers of the shape (U1 multiconcat APPEND, U2 srefgen): the rule is now `_its_target` (an assignment, a pre-inc/dec, a package `.=`) under `_assigned_my_targ`, and every handler that takes an assignment operand as a place asks it -- see [[an-append-or-a-reference-to-an-assignment-is-its-target]].

Related: [[an-empty-arm-is-the-empty-list-and-a-copys-tr-is-not-pinned]], [[the-tenth-final-audit-s-wrong-answers]].
