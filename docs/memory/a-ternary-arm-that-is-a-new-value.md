---
name: a-ternary-arm-that-is-a-new-value
description: A ?: argument whose other arm is a new value ([], a concat) is a ?: of places, like one with a const arm
metadata:
  type: project
---
`$class->new(inputs => (defined $v ? $v : []))` was refused ("a call's argument
perl hands on as an SV (padsv) ... a callee not known here"). `_refuse_args_handed_on`'s
`$var_arms` took const, stub and array arms beside places, but not `[]`, so the
`my $v` only this sub names lost the "no other name reaches it" exemption.
This blocked Chalk::IR::NodeFactory::make and 18 chalk t/ files.

**Why:** a new value (`[]`, `{}`, a concat's result) is a temporary no caller or
callee names, so the callee's store through @_ into it is as invisible as into
a const arm. The check is `B::SoN::EffectTable::pushes_new_value`, the Perl fact.

**How to apply:** when a ?: argument is refused, check each arm with
`_handed_on_leaves`. If the only arm outside the list is a new value, it belongs
with const. A captured or referenced variable in the other arm stays refused
(the test's `$x = [1,2,3]` case).
