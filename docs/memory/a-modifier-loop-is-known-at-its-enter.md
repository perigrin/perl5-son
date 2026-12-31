---
name: a-modifier-loop-is-known-at-its-enter
description: EXPR while COND and do {...} while COND are recognised by perl's tree at their enter, in every walk; found by the self-compile, by no test or probe
type: feedback
---

Three walks (the main one, an if's arm, a loop's body) each knew these loops by the order the
ops run in, and each differently. In an arm, or after a `next`, the condition ran once before
the loop and nothing tested what it gave. In a loop's body, a `do {...} while` ended that body.
Both gave wrong answers without a word. `_modifier_loop` now asks the tree, once, at the
`enter`; `_loop_at_enter` translates it for all three.

**Why:** the self-compile found it, in one line of Flow.pm that a `next` precedes. 22,409
probes and both suites had not: none has a condition with an effect in that place.
**How to apply:** a construct with a scope is known at the op that opens it, by its tree. When
one walk learns a construct, grep the other walks for it. Do not rewrite the source that shows
the bug. See [[a-postfix-while-in-a-loop-body]].
