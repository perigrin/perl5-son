---
name: a-prototype-sets-an-argument-s-context
description: Test::Chalk's is/isnt/ok carry `$` prototypes; an argument there is in scalar context (B::SoN Coerce List->Scalar), not a list of unknown count
metadata:
  type: feedback
---

`is((LIST)[0], ...)` looked like "a list passed to a sub". The real
cause was `is :prototype($$;$)`: the slice is in scalar context, and the
wire marks it with a Coerce from List to Scalar. Two other "lists" were
not lists either. `is(qx(...), $want)` was a list-context qx (a latent
test bug: output of two lines shifts the arguments; now `scalar qx`).
And `is_deeply(f(), ...)` calls a sub that returns one value.

**Why:** the refusals named the symptom (a list where a scalar goes),
not the context.

**How to apply:** before lowering "a list passed", read the callee's
prototype and the wire's Coerce and stamps. A List stamp is the context
B::SoN saw. A call of a T2-made sub without listret is one value. A bare
`return;` is still a list (empty), so it stays refused.
