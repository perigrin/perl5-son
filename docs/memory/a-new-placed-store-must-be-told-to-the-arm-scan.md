---
name: a-new-placed-store-must-be-told-to-the-arm-scan
description: f6 merge regression: U9 placed a /g match on the chain wherever walked, the and/or arm scan (_arm_advances_control) was not told, so `while ($d && $t =~ /\G../gc)` hung the match off the Loop (2 successors, a control sink); chalk's Actions.pm:2830 wire failed verify
metadata:
  type: project
---

Third time for the same shape (see [[a-bless-only-arm-loses-its-if]],
[[the-arm-scan-asks-what-the-walk-pins]]): a handler starts placing a node on
the chain, and the arm scan that decides "this and/or arm needs an If" still
answers from its old list. With no If the placed node follows the control
before the test, beside the If (or the loop's condition If): two successors,
the node a control sink, and it runs even when the left side is false.

**Why:** f6-b (376f37a8, U9) pinned every /g match (`$pin ... || /g/`);
`_arm_advances_control_from` knew only `_op_places_a_store`, not the new
`_what_it_stores` rule in _step. Its own tests were loop bodies and if arms,
never the right of an `and`.

**How to apply:** when a handler starts placing/pinning something, add it to
the arm scan in the same commit (or better, make the scan ask the same
predicate the handler uses -- the fix calls `_what_it_stores($op)` there).
Check with SoN::Verify on `$c && <op>` and `while ($c && <op>)`.
Test: t/a-g-match-behind-and-runs-only-when-the-and-goes-on.t.
