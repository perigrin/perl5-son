---
name: a-list-slice-of-an-empty-grep-is-no-element
description: "chalk join_jumps: `( grep {...} 0..$#p )[0]` inside a map yields NOTHING for a way no arm reached, so @pred_of got shorter and later ways shifted onto the wrong arms; returns from two loops merged into B::SoN's one exit Region were joined before the last way arrived (TypeLibrary::join_types)"
metadata:
  type: project
---

Found self-hosting chalk's t/ (2026-12-17, boolean-is-not-a-str.t, the first
file the ratchet passes). `for (...) { return A if ... } for (...) { return B if
... } return C` was refused: "a loop body that ends neither going round nor
leaving".

**Why:** B::SoN merges every `return` into one exit Region. The return in the
second loop reached it while the second loop's own exit had not, and
chalk's join_jumps merged anyway. Its check for a way no arm reached never
fired, because a list slice of an empty grep inside a `map` is an empty
list, not undef. @pred_of was silently one shorter, and phi inputs after the
missing way were paired with the wrong arms, which could have been a silent
wrong answer.

**How to apply:**
- Write `my ($k) = grep ...; $k` inside a map, never `(grep ...)[0]`.
  merge_at already said so.
- A join with a way not yet reached is one more recorded jump (join_jumps
  returns undef). The merge is made when the last way arrives.
- Tests: chalk t/bootstrap/ir/llvm-returns-from-two-loops-merge.t, and
  llvm-an-array-of-an-argument-filled-in-a-loop.t for the same file's other
  gap, agg_settle taking an argument binding as made.
