---
name: a-threaded-context-is-not-a-copy-again
description: "f8 merge chalk fixes (2026-12-06): `want: caller` must not bring back per-context copies (trl102 went WRONG); the interval oracle's LOST rows were renames by its global seen-set; a choice returned in the caller's context is made in branches; a deref that stood is its store's check"
metadata:
  type: feedback
---

Chalk gate failures after the f8 merge, most from f8-a alone (its own pair
already failed them; bisect each chalk x producer pair first).

- **Never make per-context copies for `want: caller`.** The interval oracle
  lost 19 rows; teaching JSON.pm's `_returned_unknown_calls` that `caller`
  means "no context" restored them, and made trl102 (`sub v { w() }`, w reads
  wantarray) WRONG: `s` for `l`. f8-a threads the caller's context (the
  owner's rule: never guessed or duplicated). The 19 were **renames**: the
  test's walk marks a node seen across graphs, so a callee's node is listed
  under the first graph that reaches it (`__PROGRAM__#0`, not `main::f#0`)
  once no copy stands between. Check by node id within the case before
  calling a row lost; drop renamed rows by hand (re-recording drops real
  losses too).
- **A returned choice made in the caller's context (ctxpick) was a Select of
  both ways**: a capture in the taken way was read where its match failed
  (t2-regex-qr). Each way now in its own block, with `_rx_arm`, as value()
  makes a ?:.
- **`ctx_way` took any call's value as a list reference** in list context; a
  sub made giving one value (`sub g { 5 }`) gives that in either: wrap it.
- **A merge of scalars inside a returned merge** (`return 1 if ...; return 0`
  beside `return g()`, Test::Chalk's isa_ok) is one value, not refused.
- **f8-c R1/R2 lowered, not refused (16 ttri probes)**: a pinned `$$n` that
  stood with its own Exc makes the Assign's store through it unable to die
  (same t2_sderef_cell): no second way out. WireCheck passes an unread pinned
  deref whose operand (through `bless`) is a reference of a kind perl dies on
  (chalk TypeLibrary::deref_dies_of) -- reference half only: `$ENV{K}` is
  stamped Str but may be undef (u3 went LOUD with the strict half). `\&$n` of
  a code reference is the code (srefgen hands it on: %CODE_ITSELF); of a known
  undef or integer, perl's stub `main::` / `main::5` (chalk refuses a call of
  it by name).
- chalk's grammar does not parse `grep( {BLOCK} LIST )`; write `( grep {BLOCK} LIST )`.

**How to apply:** after a merge, bisect a chalk failure by pairs before
editing; when a fix restores a ratchet, run the side's own context tests
before believing it -- a ratchet number is not an answer.
