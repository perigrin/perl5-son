---
name: a-list-effect-arm-merges-arrays
description: "e877b01c (f6-a) made every and/or effect arm's value a Phi; in list context that Phi merged a List with a scalar and chalk refused it (pvm 089, c089). Each way is now a fresh ArrayLiteral (the arm's list, the left side alone), so the Phi merges arrays. The old And form was SAME only by luck: it ran the arm's call twice (`my @r = @x && f()` printed f twice)."
metadata:
  type: project
---

A value Phi in LIST context must merge lists, not a list and a scalar: perl's
`L && R` there is R's list or L alone (an array its count) as one element.
chalk merges fresh arrays (ArrayLiteral stamped Array) arm by arm; a Phi
stamped List is refused. The arm's Call is not yet stamped when the and-handler
runs (Unknown, want list), so ask `want`, not only the stamp.

A regression that turns SAME into REFUSED may be the fix exposing an old silent
wrong: before blaming the fix, run the same shape with an observable effect in
the arm (here: a sub that prints). `@ARGV && sort c ...` was SAME only because
c printed nothing.

Test: t/a-list-and-whose-arm-calls-merges-each-ways-list.t.
