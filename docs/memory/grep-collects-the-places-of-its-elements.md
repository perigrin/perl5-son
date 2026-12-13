---
name: grep-collects-the-places-of-its-elements
description: "grep's ListAppend now appends each kept element's PLACE (Subscript place of [list, index]) where its block may store something the list names (_grep_block_may_store_an_element: ModSets stores, own lexicals the list does not name excepted), else the value as before; chalk pushes the element's alias (arg_alias -> t2_elv_a_cell) onto a NewArgs list of aliases. Lifts 'a grep whose block writes $_, read as a list' except over a scalar's one-element wrapper or a hash (still refused by name). The deparser refuses a grep of places by name."
metadata:
  type: project
---

Found ranking chalk lib's producer refusals (2026-12-13): 50 subs refused "a
grep whose block writes $_". perl's grep returns the element scalars: a store
into one after the walk read it is seen -- `grep { $_ .= "x"; 1 } @a` gives
`px qx | px qx`, a callee storing into $a[0] while grep walks $a[1] gives `7,2`.
The old value-collector also gave a silent wrong answer without any $_ write:
`grep { $a[0] = 9 if $_ == 2; 1 } @a` printed `1 2` for perl's `9 2`.

**Why:** the refusal guarded a value collector; a place collector has no
window between the read and the return, so nothing to refuse. Places ONLY
where a store may reach an element: a first cut put places on every grep
whose block stored or called anything, and the deparser (which cannot spell
a list of aliases) then refused 23 test files' greps, `grep { !$seen{$_}++ }`
among them.

**How to apply:** the wire is unchanged in shape -- ListAppend collector=grep
[acc, Subscript place, predicate]. Chalk's loader L10 lets a Subscript place
be input 1 of a grep ListAppend; Control.pm makes the accumulator NewArgs when
a grep of places appends to it. The deparser cannot spell a list of aliases
(each `@phi = (...)` copies), so it refuses. `$_ *= 10 for grep {...} @a`
stays refused under "a foreach over what a call returns as aliases" (another
class). Tests: t/a-grep-collects-the-places-of-its-elements.t; chalk
t/bootstrap/ir/llvm-grep-returns-its-elements-scalars.t.
