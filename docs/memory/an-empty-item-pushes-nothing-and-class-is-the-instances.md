---
name: an-empty-item-pushes-nothing-and-class-is-the-instances
description: "audit 7 V4 V5 tk45 (branch f7-b): a sub's last list took one value per item, but `()` pushes none (pop above the list's mark); a single valueless exit that IS the empty list carries the bare-return faces so a caller's merge sees no item; a tail call of an unknown callee merged with another exit is refused (chalk took it as one value, even for a list); __CLASS__ is ref($self); perl runs CHECK after queued compile errors, $? says so"
metadata:
  type: project
---

Seventh audit, three producer fixes (branch f7-b).

**V4, the empty list not spelled `()`.** Three holes, one rule each:

- `((), ())`, `("a", ())`, `((), undef)`: the elided-return path popped one
  value per list item. A `stub` pushes nothing, so it took the `shift` an
  earlier statement left below the list's mark. Now it pops only above
  `$sim->mark_depth`; a shortfall that the `()` items do not account for is a
  GAP by name. The scalar face of a list whose last item is `()` is undef.
- `do { () }`, `eval { () }`, `sub { }`, a list of only `()`: the residue
  again. `_sub_ends_in_empty_list` looks through null/scope/leave/leavetry.
- A sub whose one exit is the empty list had `Return [undef] valueless`. A
  caller merging `return "t" if $x; e0()` took the undef as one item. Now that
  Return also carries `[ArrayLiteral [], undef]` (the bare `return` shape),
  but ONLY when the sub ends in the empty list itself: a sub ending in a
  foreach is valueless too and returns one false item (the deparser tests
  caught the over-wide first try at once).
- A tail call of a code reference or a method (no stated `want`) merged with
  another exit is one value on the wire whatever it returns: chalk printed
  `167` for perl's `367` with `return $o->items` beside `return 7`. Refused by
  name ("exits merge a call of an unknown callee"). A call stated in scalar
  context (`my $v = $o->n; return $v`) is one value and is not refused.

**V5.** pp_classname reads PADIX_SELF's class. Folded to the stash it was the
parent's name in an inherited method. It is a RefType of $self's binding now;
a field default reading it is refused (that graph has no edge to $self).

**tk45.** Perl queues some compile errors, finishes the parse, says "had
compilation errors" and still runs CHECK, so -MO backends run. `$?` is the
failure status there; B::SoN dies on it (shortcut: a BEGIN whose system()
failed is refused too). The verifier and the chalk-lib round trip pass
`partial`: chalk's Node/*.pm do not compile alone (a class reopened) and
their wires were always of what compiled. The suite found it at once
(`wire-verify-dropped-wire.t`), and one producer test had fed B::SoN a
program perl rejects (`use 5.42.0` forbids a bareword handle).
Formerly SAME now REFUSED: chalk's `ref19` (a recursive anon sub ending in
`$f->($k-1)` beside `return 0`).

**How to apply:** "pop only what the arm pushed" holds for every list a
handler collects by count: compare with the mark, not 0 and not the arity.
A fact that lives on a callee's Return (`valueless`) does not reach a caller's
merge; put it in the value. Run producer tests with `prove -l` (plain prove
loads the installed SoN and fails tests that pass).

Related: [[pop-only-what-the-arm-pushed]], [[a-store-dropped-at-a-merge-is-no-handlers-fault]], [[the-seventh-final-audit-s-wrong-answers]].
