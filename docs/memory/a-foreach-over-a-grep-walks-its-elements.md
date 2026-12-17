---
name: a-foreach-over-a-grep-walks-its-elements
description: "A foreach whose one item is a grep, and whose body may store anything, walks the grep's list of element places (not an ArrayLiteral copy); the grep sees the body's effects (AliasList where it may move the array); chalk skips grep_places_read_out's copy when only Count/Exists/Subscript read the list. A body storing its own alias stays refused by name."
metadata:
  type: project
---

Found compiling chalk's lib/ (2026-12-17, the self-host ratchet's blocker):
`for my $n (grep { $live{...} } $nodes->@*) { ...calls... }` in
Chalk::IR::ReferenceFlow::_index was refused as "a foreach over what a call
returns as aliases". perl's foreach aliases what grep returned, the element
scalars: a call storing into a later element is seen (`1 9 3`), and a shift
moves nothing grep pushed (`1 2 3`).

**Why:** #56 (grep-collects-the-places-of-its-elements.md) already made a
grep's list the elements' places, but only where its own block may store; a
foreach's body runs after grep returns, so the list held values, and the
foreach flattened it into an ArrayLiteral, and chalk copied it at grep's exit.

**How to apply:** _grep_walked_by_a_storing_foreach picks places;
_refuse_aliased_call_list adds the foreach body's effects to the grep's (so
an AliasList snapshot is taken where the body may move the array); the
foreach's list-literal path walks the grep's list itself; chalk's
grep_places_read_out keeps the aliases when only Count/Exists/Subscript (and
the loop's own Phi/ListAppend) read it. A body that stores its alias
(`$x *= 10`) is refused by name: the walk stored its own slot and the array
read as its literal (`1 2 3` for `1 20 30`, silently, before this).

A `?:` OF AN ARRAY AND A GREP, the foreach's one item (ReferenceFlow ADJUST:
`$wake->($_) for $any ? @subs : grep {...} @subs`): _foreach_walking_cond
finds it (at least one grep arm); _handle_cond_expr wraps each array arm in an
AliasList at that arm's memory (a `my` array has no AliasList of its own
otherwise -- it is an SSA value, so the AliasList must name its version: L13),
the grep arm collects places, and the foreach walks the merged Phi. Chalk:
an AliasList's input is a place use (WireReads), the AliasList is an own
array (_own_array), and a non-loop Phi of AliasLists and grep-built lists is
an %Array*. Tests:
t/a-foreach-over-a-grep-walks-its-elements.t; chalk
t/bootstrap/ir/llvm-a-foreach-over-a-grep-walks-its-elements.t.
