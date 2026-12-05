---
name: an-op-assign-target-may-be-a-store
description: "f8-b R4: `(($x += 1) *= 2)` as a foreach/map item lost the body's store -- _alias_result_target looked only for a padsv kid; the inner store's %ALIAS_OPERAND target (already noted) is the outer one's"
metadata:
  type: feedback
---

`$_ .= "!" for (($x += 1) *= 2)` printed `4` for perl's `4!`.
`_alias_result_target` found the outer op='s target only if its first kid
was a padsv; otherwise it took the stack node (the inner op's value, no
Access), so `_note_alias_operand` noted nothing and the foreach list held a
value.

**Why:** the inner op ran first, so `$ALIAS_OPERAND{${$op->first}}` is
already its target (a targ or an lvalue node): the outer op stores the
same variable.

**How to apply:** follow a store kid's noted target before falling back
to the stack. The refusal "an assignment to an assignment ... no place"
now fires only where the outer op got no target noted. `($x = 3) .= "a"`,
`($x ||= 1) *= 2` and `($$r += 1) *= 2` refuse by other GAPs.
