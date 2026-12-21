---
name: topic-viv-skips-unnamed-lists-of-aggregates
description: "B::SoN's gvsv vivify of the topic read through (`$_->[0]{op}` in grep, OPpDEREF under OPf_MOD) stores DefinedOr(read, new ref) into the element; it skips an unnamed list holding no call (`[4,20],[1]` never undef; `@F` no variable to store through) -- a list of subs' results is the case that needs it"
metadata:
  type: project
---

FromOptree.pm gvsv handler (topic-viv, 2026-12-21): `$_` aliased to an
element and read through with OPpDEREF_AV/HV becomes
`Assign(Subscript(c, i), DefinedOr(Subscript(c, i), [] or {}))` first, as
perl vivifies the element. Also new: `E // return X` in a loop body
(`$c = $g->{$k} // return 0 while ...`) is an If on Not(Defined(E)) whose
taken arm exits the sub (`_walk_loop_body`); before, the whole sub was skipped.

- Skip rules tried: every unnamed list (broke `map { $_->{n} } @F` with @F a
  sub's); only lists holding an `@`/`%` variable (stored into `[..],[..]`
  lists the deparser cannot name: 3 deparse tests). Kept: skip an unnamed list
  holding no Call, and ArgsSource and tied names.
- The loop-body `//` exit scan must stop at the join (`$op->next`):
  `_is_loop_control_or_exit` runs on to the sub's leavesub, so a value
  fallback in a sub's last statement looked like an exit (census case 177).
- Chalk's side: a list of only non-lvalue subs' results (`sub_copies`) is
  leavesub's copies -- element_place stores through `list_read_array`, the
  cells grep keeps, so the vivify is seen through the kept place
  (`2ARRAY`, not `2`).

**Why:** perl vivifies through the alias; without the store chalk read undef
where perl had a new array.

**How to apply:** a vivify store needs a place both the store and every later
read reach; where the list has no such place, refuse or GAP rather than store
into a copy.
