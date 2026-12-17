---
name: a-ternary-list-arm-must-not-get-an-if
description: Forcing real control flow (If/Proj) onto a ?: whose arms are alias lists turns the list into a Phi of copies; writes through the aliases are lost.
metadata:
  type: project
---
Forcing an If onto a `?:` arm (adding a rule to `_arm_advances_control` or the
cond_expr `$mem_branch` list) so the arm could pin an allocation made the
foreach/call list a Phi. Chalk then refused ("a list perl may alias (Phi)"),
and the deparse round-trip printed a WRONG answer
(`for ($c ? @$x : ()) { b() }`, b writing `$_`: `1 23` for perl's `1! 2!3`).

**Why:** a TernaryExpr list keeps each arm's aliases; a Phi merges values.

**How to apply:** never widen the arm-needs-an-If predicates for anything an
alias list can hold. To make something in such an arm, find a way that keeps
the TernaryExpr (or refuse by name). Check t/deparse-a-ternary-list-arm-passed-by-alias.t.
