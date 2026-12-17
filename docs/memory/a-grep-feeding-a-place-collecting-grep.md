---
name: a-grep-feeding-a-place-collecting-grep
description: A grep whose result is the one list item of a place-collecting grep collects places too, so grep-over-grep under a storing foreach aliases the element scalars
metadata:
  type: project
---
`for (grep {...} grep {...} @a) { call() }`: the inner grep collects its elements' places because the outer grep does (`_grep_feeding_grep`, used in `_grep_walked_by_a_storing_foreach`). The outer grep then appends those places. The two alias refusals skip an inner grepwhile like that: "what a call returns as aliases" and "the scalars sort, grep or reverse hand on".

**Why:** the owner's decision 3 (2026-12-17) is that a list is taken once, as perl's stack takes it: a list of the element scalars, not of their values. WireInvariant::check's `$gap->(...) for grep {...} grep {...} ...` was refused, so loader-checks-a-place.t was blocked. Chalk appends each place's cell, so a store a call makes into an element the walk hasn't reached yet is seen (perl `[1][3][9]`).

**How to apply:** SoN::Deparse can't spell a list of places (render returns undef). Test this shape on the wire (each grep ListAppend's kept input is a Subscript place), as t/a-foreach-over-a-grep-walks-its-elements.t does, and check it through chalk with a probe.
