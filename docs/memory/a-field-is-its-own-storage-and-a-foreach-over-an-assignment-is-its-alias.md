---
name: a-field-is-its-own-storage-and-a-foreach-over-an-assignment-is-its-alias
description: "Audit 12 V1/V2 (audit-12, 2026-12-10): a foreach/map over `(my $x = SRC)` stored its alias at the pass's end -- now where written ($at_write for a place wrapper) and the stale rule sees an assignment item as its `my`; a class field as an in-place op's subject was a PadAccess of its targ -- now one rule, _field_slot/_field_now/_field_store, in s///, tr///, chop/chomp, op=, undef, a call's assignment argument; a stacked match was taken as an op= (B::PMOP isa B::BINOP), so `my @m = ($x = $v) =~ /(.)(.)/` was ($x) for a `my` too; 77 WRONG + 1 LOUD -> SAME"
metadata:
  type: project
---

Branch audit-12 (producer), audit-12-c (chalk: the 77 kd rows, kd469, and the
six probes/kd/unverified wires, which now verify).

| class | was | now |
|---|---|---|
| V1 store through the alias | `$at_write` left out every one-element `ArrayLiteral [PadAccess]` wrapper (`foreach ($l)` rebinds $l), so the place wrapper of `(my $x = SRC)` was written back at the pass's end | only a non-place wrapper is left out: a place's alias is stored where the body writes it (`_translate_foreach_array`) |
| V1 store by name | the stale-alias rule took an assignment item's leaf as the `sassign`, which no arm matches | a leaf with `_assigned_my_targ` is its target padsv (`_refuse_aliased_call_list`), so the iterator is demoted: its element, read at its version |
| V2a s/// tr/// on a field | `PadAccess targ` subject; the store a rebind of the targ | `_field_slot($cv, $targ)` first: subject `_field_now` (a FieldAccess at the memory), store `_field_store` (Assign into the field), no binding -- both s/// walkers, tr's targ and copy arms |
| V2b chop/chomp, op=, undef, `g($n = $v)` | a bare PadAccess / a pad rebind of the field's targ | `_chomp_target_node` returns the field's place, `_make_chomp` stores it; op= `$field_target` makes it the `$field_compound` arm; `undef $n` stores; a call's argument is the field read now |
| list match on `($x = $v)` | `_alias_result_target` took any `isa('B::BINOP')` with STACKED as an op= -- a PMOP isa LISTOP isa BINOP -- so the aassign re-read the subject's target in place of the RegexMatch: `@m` was `($x)`, for a `my` too (not only a field) | `B::class($op) eq 'BINOP'` |

Bonus: `chop $n` / `chomp $n` on a field (kd329, kd476, refused before) lower;
kd380 kd396 kd442 (unversioned field read) verify and are SAME; kd010 kd012
kd320 (`return` in a foreach over a `my` copy) verify and T2 refuses them by
name ("a loop body that ends neither going round nor leaving").

Still refused by name: a field as a foreach/map item through an assignment
(`for ($n = $v)`) -- "an assignment to a class field ... the wire has no place
for a field"; `chomp($n = "$v\n")` (a multiconcat target, as for a `my`).

**Lessons.**
- `isa('B::BINOP')` is true of every LISTOP and PMOP. Ask `B::class` for a
  binop; the loose test called a stacked match (and a print with a handle) an op=.
- A field is a storage kind of its own; every handler that turns an op's targ
  into a place asks `_field_slot` first. Grep for `make('PadAccess'` whose targ
  is not guarded by `addr_taken` (fields are never in it): those are the ones a
  field reaches.
- A foreach alias read inside the pass, not only after it: the write-back at
  the pass's end is invisible to a probe that prints after the loop.
- (audit 13) The value a write-back at the write stores is what the variable
  holds, never an in-place s///-tr node (chalk: its count): bind `_slot_now`.
  And a demoted copy's slot is stored, not bound, so the write-back listens to
  slot stores too (`%ON_SLOT_STORE`) -- [[an-in-place-op-is-no-value-its-variable-read-after-it-is]].

Related: [[the-twelfth-final-audit-s-wrong-answers]], [[an-append-or-a-reference-to-an-assignment-is-its-target]], [[a-foreach-item-in-memory-is-read-through-its-alias]].
