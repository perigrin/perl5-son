---
name: a-postfix-while-in-a-loop-body
description: `EXPR while COND` is detected at its `enter` by a search of both edges of every and/or; every walker that meets an `enter` must ask before taking it for a block
metadata:
  type: project
---
`EXPR while COND` compiles to enter/leave, with no enterloop. Its body ends in an `unstack` that jumps back to the condition head (enter->next). `_is_postfix_while` searches both ways out of every and/or, up to the scope's `leave`, for that back edge. The loop-body walk now asks it at `enter`, before the "body block" and do-block readings, and hands the loop to `_translate_while_loop`, as the main walk does.

**Why:** the loop-body walk took the modifier's `enter` for a do-block and its `and` for a guarded statement. The arm then ran through the `unstack` to the outer loop's `iter`, and WireInvariant::check was refused (loader-checks-a-place.t). The old `_is_postfix_while` followed only the first and/or's arm. With `while $x && $x > 2`, that arm is the second test, which leaves through `leave`, so the loop was missed. A modifier that is a body's last statement has its `leave->next` at the body's `unstack`, so the "body block" test claimed it first.

**How to apply:** a walker that dispatches `enter` asks `_modifier_loop` (it replaced `_is_postfix_while`; [[a-modifier-loop-is-known-at-its-enter]]) first (see #44, the three walkers). A condition is a graph of and/or ops, not a chain: search it, don't follow it.
