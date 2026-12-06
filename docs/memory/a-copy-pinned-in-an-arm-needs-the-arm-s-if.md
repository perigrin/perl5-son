---
name: a-copy-pinned-in-an-arm-needs-the-arm-s-if
description: "f8 merge, probe u/uo16: `my @e = @_ if $c` -- the aassign handler pins a `my` aggregate's copy of a container, the and/or arm scan took the sole `my` target for a rebinding and built no If (control-fork + control-sink); fourth time the scan and the handler disagreed"
metadata:
  type: feedback
---

`sub f { my $c = shift; my @e = @_ if $c; "@e" }` broke `control-fork` and
`control-sink` after the f8 merge: the copy ArrayLiteral hung off the
control beside the modifier's merge, made whether or not `$c` held.

**Why:** the aassign handler pins `my @e = SRC` where SRC names a container
(`$copies_container`: a pad aggregate, @_ in a sub that changes it -- "a
copy is a location"). `_arm_advances_control_from` answered from
`_op_places_a_store`, which says a sole `my` aggregate target is a
rebinding (no If). f8-b (e8dc48c7) made @_ a copied container in a sub that
shifts @_, which brought it to uo16; `my ($c, @a) = @_; my @e = @a if $c`
and `my %h = %o if $c` were already dirty at f7 (055bb5e4) and in no probe.

**How to apply:** the scan now also asks `_aassign_copies_a_container($op)`
(optree mirror of the handler's node test; over-approximates a pad
aggregate whose literal flattens -- an If whose arm pins nothing, which
verified and ran SAME). Same lesson as
[[a-new-placed-store-must-be-told-to-the-arm-scan]]: any new `_pin` in a
handler reachable from an and/or arm must be told to the scan in the same
commit. Check `X if $c`, `X unless $c`, `$c and X` in a sub and at top
level with SoN::Verify. Test:
t/a-my-aggregate-copied-under-a-modifier-is-in-its-arm.t.

Related: [[the-arm-scan-asks-what-the-walk-pins]],
[[a-store-dropped-at-a-merge-is-no-handlers-fault]].
