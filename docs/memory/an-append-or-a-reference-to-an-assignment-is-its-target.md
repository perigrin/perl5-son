---
name: an-append-or-a-reference-to-an-assignment-is-its-target
description: "Audit 11 U1/U2 (audit-11, 2026-12-10): a `.=` (multiconcat APPEND) on `(my $x = SRC)` and `\\($t = SRC)` took the node the assignment left on the stack (the read of SRC) as the place and wrote / referred to SRC; both now ask T1's rule through `_its_target` (assignment, pre-inc/dec, package `.=`); `.=` appends to a `my` target as a TARGMY `.=`, else refuses by name; `\\(...)` is to a `my`'s `_pad_slot`, an element's or package scalar's store target, else refused; `\\(++$x)`, `\\($a[0] = 7)`, `\\($G = 7)` were refs to temporaries; 29 WRONG -> 26 SAME + 3 REFUSED; the deparser masks U1, test the graph"
metadata:
  type: project
---

Branch audit-11 (producer), audit-11-c (chalk: the 29 kc rows).

| op | was | now |
|---|---|---|
| multiconcat APPEND, stacked (`(my $x = $h{k}) .= 'z'`, `($x = $Y) .= "-$n-"`) | popped the node under the operands and dispatched on its CLASS: Subscript/deref -> element store, EntryDef -> package store, else refused | `_its_target($op->first)` defined -> `_copy_slot_targ(.., 'an append')`; the handler's `$dtarg`/`$stacked` make it the TARGMY `.=` of that `my` (cell, memory, field, binding paths as they were); an element/`our` target refuses by name |
| srefgen/refgen of one item (`\($t = $s)`, `\(++$x)`, `\($a[$i] .= 'z')`, `\($G = 7)`, `\(local $_ = $x)`) | Ref over the stack's top (the copied value); refused only for an in-place `my` / substr/vec/pos | a `my` target: `_pad_slot` (`_address_taken` puts it in memory); an element or package target: the place the assignment's own store (`$sim->memory`, an Assign/EntryWrite whose value is the stack's top) names, an element's Ref placed as `\$h{k}`'s, a localized name's a read at this version as `\$g`'s; else refused; several items with one assignment refused |

`_its_target` = `_assign_target`, else a pre-inc/dec's operand or a stacked (package) multiconcat's destination; undef for aassign (`_assign_target` gave it a null op). `_assigned_my_targ` (so `_copy_slot_targ`) go through it: one rule for "the place a store-that-is-its-target names". `_address_taken`'s srefgen arm takes the referent as `_its_target($kid) // $kid`.

Refused by name: `($X = $h{k}) .= ...`, `($o{x} = ...) .= ...` ("an append of an assignment into rv2sv/helem"), `\($$r = ...)`, `\($t = $s, $u)`. The `my`-source `.=` probes refused before ("an assignment used as the target of an op=", final audit class D) are lowered (kc003 kc004 kc159 kc186 kc197 kc202 SAME). Chalk refuses a scalar deref of a package scalar's reference, so `\($X = $s)` (kc198) and `\(local $_ = $x)` (ttrb496, SAME before only because `ref()` of a copy is SCALAR too) are chalk REFUSED.

**Lessons.**
- The deparser is no witness here: it spells the source's read as a copy taken before the store, so the round trip printed perl's answer for 18 of the 23 U1 probes, and it prints the old value for `\$G` after a `local` even on the existing path. The test asserts the graph: no Assign into an element/deref, no EntryWrite, beyond the program's own; the Ref of `\($t = ...)` is over PadAccess $t; a local's Ref over an EntryDef read at a version.
- Grep for "pop the destination, then `isa`" finds the handlers T1 missed. Two were left (multiconcat APPEND, srefgen); `\(++$x)`, `\($G .= ...)` and `\($a[0] = 7)` were the same fault through `_returns_its_target`'s other members, hidden from the sweep only because chalk refused the deref or the probe only asked `ref()`.
- The element/package place is the assignment's store, found as the memory version it made -- checked to have stored the stack's top, so an older store is never taken for it.

- Audit 12 found the rule's storage kind missing: `_assigned_my_targ` answers a class field's targ too, and `_pad_slot` / a rebind of it is no field. Every handler asks `_field_slot` first (s///, tr///, chop/chomp, op=, undef, an argument), and a foreach item that is an assignment is its `my` to the stale-alias rule -- see [[a-field-is-its-own-storage-and-a-foreach-over-an-assignment-is-its-alias]].

Related: [[an-in-place-op-on-an-assignment-writes-its-target]], [[the-eleventh-final-audit-s-wrong-answers]].
