---
name: a-flattened-array-in-push-is-read-where-it-stands
description: "f8-b R7: te0276 (`push @x, @x, f()`) went SAME->REFUSED under the moved-handed-on rule; where the walk already flattened every array into its literal's elements (no live @-Access, PostfixDeref or named ArrayLiteral left in the inputs), push's list is read where it stands and the rule must not fire"
metadata:
  type: feedback
---

The push/unshift branch refused any list whose later operand may move an
array's elements (`_refuse_moved_handed_on ... arrays => 1`). te0276 was
SAME before the R7 copy and REFUSED after: the walk had already turned the
array into its elements (more inputs than kids, `@k != @inputs`), so
nothing is read late and there is nothing to refuse.

**Why:** a refusal rule keyed on the ops (`@k`) must also look at what the
walk built (`@inputs`): an array flattened in the IR is a copy already.

**How to apply:** before refusing on ops, check whether an input is still a
live array (an `@` Access/PostfixDeref, or an ArrayLiteral with a symbol);
only then refuse. Copying the ArrayLiteral again in `_array_copy_here` is the
wrong fix: its inputs were already flattened.
