---
name: the-eleventh-final-audit-s-wrong-answers
description: "Eleventh final goal audit 2026-12-10 (read-only, run on Opus at the owner's request in place of Fable), heads 5e26ee08 / cc03a87b5: 202 probes (kc*) at T1's neighbours and uncovered memory-model shapes, 29 wrong in 2 producer classes, not the memory model, not in chalk's lib: U1 `.=` (multiconcat APPEND) on an assignment from an element/`our` writes the source; U2 `\\($t = $s)` refers to $s -- T1's fix one op short again, twice"
metadata:
  type: project
---

Eleventh final audit of the memory-model goal (2026-12-10;
docs/research/2026-12-10-memory-model-final-audit-11.md). Producer 5e26ee08,
chalk cc03a87b5. No code changed. 202 hand-written probes `kc001`-`kc202`:
SAME 110, REFUSED 63, LOUD 0, **WRONG 29**. Chalk has 172 as rows; the 29 and
kc183 (verifier: alias-not-private, loader L11) are in probes/kc.

- **U1 (23)**: `(my $x = $h{k}) .= 'z'`, `($x = $a[0]) .= ...`,
  `(my $x = $_[0]) .= ...`, `(my $x = $Y) .= ...` (`our`), `($o{x} = $h{k}) .= ...`:
  no `\` needed. perl makes a constant/interpolated `.=` a multiconcat APPEND;
  its handler pops the node under the operands (the sassign's source read) and
  keys on its class: Subscript/PostfixDeref -> element store, EntryDef ->
  package store. FromOptree.pm :13911, :13921, refusal gate :13928 skips them.
  `.= $h{k}` is a concat binop (T1's path): SAME. A `my` source: refused.
- **U2 (6)**: `my $t; \($t = $s)` with $s in memory (`\$s`, `$a[0]`) is `\$s`
  and $t is never stored; the refusal (:9258) fires only for an LVINTRO `my`
  target or substr/vec/pos.
- **Lesson: T1's rule lives in `_assigned_my_targ`, but a handler that does
  not call it still asks the stack.** Find every handler that pops a
  "destination" and decides by node class, not by the op that made it --
  multiconcat and srefgen were the two left after T1.
- Clean: in-place ops on elements/derefs/local, foreach aliases, element refs
  across stores, nested autoviv, magic ++, wantarray, sort/reverse in place,
  each/delete in loops, sprintf/join over aliased operands, chalk's `//=` memos.
  All 9 `splice` probes refused by T2.

Related: [[the-tenth-final-audit-s-wrong-answers]], [[an-in-place-op-on-an-assignment-writes-its-target]].
