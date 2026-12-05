---
name: a-foreach-item-in-memory-is-read-through-its-alias
description: "f8-b R5: a foreach item the body stores by name is read through perl's alias by putting the `my` iterator and each `my` item in memory (_address_taken's stale-alias scan): the demoted iterator is then its element, read at its version; the topic re-reads its Subscript where stored since; chalk reads a list with an array in it through alias_list"
metadata:
  type: feedback
---

`for my $e ($x) { $x .= "a"; print $e }` printed `1` (perl `1a`): the walk
bound $e to the value where the pass began. The machinery to read through
the alias already existed and only needed the variables in memory:

- a `my` iterator in ADDR_TAKEN is a demoted iterator; over a list of
  places it is `$iter_is_element` -- every read is `Subscript(list, i)` at
  the read's memory (`_pad_scalar_now` / `%ITER_ELEMENT`);
- a `my` item in ADDR_TAKEN is a place (PadAccess place=1) on the list, so
  chalk's alias list holds the variable, not a copy;
- the topic and a package iterator already re-read their Subscript where
  memory was stored since (`_at_memory` in the gvsv arm).

**Why:** ADDR_TAKEN is fixed before the walk (`_address_taken`), so the
scan runs the stale-alias rule itself: `_refuse_aliased_call_list` under
`local $STALE_ALIAS_SCAN` dies "stale alias" with the `my` items, and the
scan marks them and the iterator. A recursion guard is needed: the rule
calls back into `_address_taken`.

**How to apply:** lowered where the item is its own place on the wire: a
variable or element in the list or a ?:'s arm (each arm its place, the
arm padsv no store -- design note 2026-12-05-wire-a-ternary-arm-may-be-a-
place.md); under the topic or a package iterator an array or a list
assignment's; under a `my` iterator `values %h` alone with no delete,
clear or call in the body (a "values-alias:OPADDR" key in ADDR_TAKEN makes
the iterator its element over that call's list). Still refused: an array
under a `my` iterator (a list of temporaries: the iterator is a copy), a
package iterator the body also writes (a rebinding). Chalk reads
`Subscript(list, i)` at a version through `alias_list` (with no @_
written) when the list has an array or a ?: in it and no call's list.
