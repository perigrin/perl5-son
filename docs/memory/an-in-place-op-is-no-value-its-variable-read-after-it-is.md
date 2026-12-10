---
name: an-in-place-op-is-no-value-its-variable-read-after-it-is
description: "Audit 13 W1 fixed (audit-13, 2026-12-10): s///-tr in place on a `my` foreach copy (list not a place) bound the pinned node, which the write-back stored and chalk reads as the count -- now bound to _slot_now (the slot read after it), the loop-body walker's s/// and tr (both walkers); a handler's store into the copy's slot is its item's too (%ON_SLOT_STORE in _place: `$e =~ s///; $e .= '!'` lost the `!` in the item); `\"$x\"` of a Str Constant is a Copy (ke325 LOUD); 41 WRONG, 20 more WRONG and 4 LOUD (ke325, kew46-48) found -> SAME"
metadata:
  type: project
---

Branch audit-13 (producer), audit-13-c (chalk: the 41 ke rows, 48 kew rows).

| what | was | now |
|---|---|---|
| s/// (loop-body walker) and tr (`_step`, both walkers) in place on a `my` | `$sim->define(targ, $node)`: the pinned in-place node as the variable's value; a demoted foreach copy's ON_DEFINE (`$store_at_write`) stored it into the item and the slot, and chalk reads that node as its count (`1` for `Xb`, `""`/`0` on no match) | bound to `_slot_now` -- the slot read at the memory after the op, what the main walker's s/// leaves (it binds nothing); the write-back skips the slot store of the slot's own read |
| a store a handler makes into a demoted copy's slot (`.=`, `=`, chomp, `x=`, `++` after an s///-tr demoted it) | reached the slot, never the item: the write-back runs only on a bind (ON_DEFINE), and a demoted slot is stored, not bound | `%ON_SLOT_STORE{targ}` (local per CV walk and per foreach): `_place` of an `Assign [PadAccess targ, v]` stores v into the item; a bind right after its own slot store does not store twice |
| `"$x"` of a known Str in a foreach list (ke325) | `_coerce_to_str` folded it to $x's Constant -- the stack top before the step -- so `_mark_copy`'s "a new node" test skipped it; chalk kept it read-only and died | `stringify` is new even when it is its operand: a Copy |

The doc said the opposite of the wire: RegexSubstCount.pm "the subject, which is
what the RegexSubst itself is". True only for one of a value (/r, a copy's,
unpinned); an in-place one is no value on the wire. Docs now say so
(RegexSubstCount.pm, TransliterateCount.pm, docs/wire-transliterate.md).

Other in-place handlers checked: every `define(` site; chop/chomp bind a Chomp
(chalk: the new string), op=/++/sassign bind their new value, the main
walker's s/// binds nothing and pushes RegexSubstCount; `substr` 4-arg / lvalue
through such a copy is refused by name ("a written foreach iterator over a list
a call returns"). Only the three RegexSubst/Transliterate make sites build an
in-place node.

**Lessons.**
- A node with two results: grep the `make` sites, then every place the node
  goes as a value (bind, push, store). The bind is a store too where a hook
  (ON_DEFINE) listens.
- A write-back that listens to binds misses the stores: a demoted slot is
  stored, not bound. Fixing the value (W1) uncovered the second one; probe
  "the op, then another write" not only "the op".
- A probe over `values %h` with two keys depends on hash order: one key.
- Over a place (`@a`, `($x = $h{k})`) the iterator is its element: the tr
  subject is a Subscript (ITER_ELEMENT), not a slot, and that node is the new
  string. `_slot_now` of it died ("targ" via Subscript), masked as "no program
  graph": 13 SAME lost in the first sweep. A rule over "the subject" asks what
  kind it is.

Related: [[the-thirteenth-final-audit-s-wrong-answers]], [[a-field-is-its-own-storage-and-a-foreach-over-an-assignment-is-its-alias]].
