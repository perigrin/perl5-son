---
name: a-bit-of-op-private-means-what-its-op-says
description: "`return $n ? $at->[$n] : 7` in a method gave undef, silently, on pu: bit 16 of op_private is OPpTARGET_MY on an add and OPpDEREF_AV on a padsv, so the read of a field was taken for a store to it; and the rule for such stores dropped the value"
metadata:
  type: project
---

`_arm_has_field_store` tested `$op->private & 16` on every op with a targ. On
a `padsv` that bit says the value is about to be used as an array reference.
So an arm that reads `$at->[$n]` through a field `stored a field`, and that
had a rule of its own: refuse the ternary where its value is assigned, and
where it is returned (OPf_WANT 0) merge to Undef. A silent wrong answer.

**Fixed twice.** `_stores_its_targ($op)` asks `%B::Op_private::bits` what the
bit means on that op. And the rule itself is gone: a stored field's value is
merged as any other arm's. The reason it gave (the residual has no stamp) had
stopped being true, and nobody had asked again.

**Lessons:**

- A bit of op_private is only known by the op's name. grep `private & 16`
  before writing another; most of the sites already exclude pad ops.
- A refusal that a program does not deserve is worth ten minutes: this one
  stood in front of a wrong answer in the next context over. Rewriting the
  caller so it is not met hides both.
- When a GAP names a reason, check the reason still holds.
- And check what else it stops: the one removed here also refused a `return` two
  ternaries deep, whose value is lost. The whole suite found that; the tests
  picked by name (`*ternary*`, `*field*`) did not.

**Not done:** an undef FIELD that a store through it should make an array
(`field $at; ... $at->[1] = 4`) stops at run time in T2 ("read through no
ARRAY reference"): the wire has no store of the new array into the field.
`my` variables have it.
