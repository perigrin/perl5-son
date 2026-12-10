---
name: the-thirteenth-final-audit-s-wrong-answers
description: "Thirteenth final goal audit 2026-12-10 (read-only, run on Opus at the owner's request in place of Fable), heads 32a3c632 / e05d33b4a: 330 probes (ke*), 41 wrong in 1 class, W1: s/// or tr/// through a `my` foreach iterator over a list that is not a place (a call's list, values, a hash slice, a class field) stores the op's count into the iterator and the item -- the producer stores the pinned in-place node as a value (its doc: the subject), chalk reads that node as the count; V1/V2 hold"
metadata:
  type: project
---

Thirteenth final audit of the memory-model goal (2026-12-10;
docs/research/2026-12-10-memory-model-final-audit-13.md). Producer 32a3c632,
chalk e05d33b4a. No code changed. 330 hand-written probes `ke001`-`ke330`:
SAME 180, REFUSED 108, LOUD 1, **WRONG 41**. Chalk has 289 as rows; the 41
are in probes/ke.

- **V1/V2 hold**: every storage kind (field, `our`, element, deref, closure
  `my`, `$_[0]`, `local`, `state`) x every aliasing construct (foreach,
  map, grep, sort, @_, several items, nested, last/next/redo/return),
  printing inside the pass, after exits, in called subs: SAME or refused.
- **W1 (41)**: `for my $e (f()) { $e =~ s/./X/; print $e }` prints `1`.
  A non-place list makes the iterator a demoted copy; the loop-body s///
  (FromOptree.pm :22072) and tr (:8598) BIND the pinned in-place node, the
  bind fires `$store_at_write` (:20384) which stores that node into the
  element and slot. Chalk reads a pinned RegexSubst/Transliterate over a
  PadAccess as its count (Values.pm:1047-1050, is_in_place); the producer's
  RegexSubstCount.pm says RegexSubst is the subject. Failed match stores
  "" (s///) or 0 (tr). `$_` iterators, `.=`/`+=`/chop/chomp are SAME.
  The main walker's s/// does not bind an in-place node (:27987).
- LOUD ke325: `for my $e ("$x") { $e =~ s/// }` -- `"$x"` folded to a
  Constant with no Copy; chalk dies "read-only".
- **Lesson: a node with two results is a contract with two readers.** When a
  fix makes a new site hand a node on as a value (audit 12's write-back at
  the write), check what each consumer takes that node's value to be; the
  verifier checks threading, not which result a value is.

Fixed (W1, ke325): [[an-in-place-op-is-no-value-its-variable-read-after-it-is]].

Related: [[the-twelfth-final-audit-s-wrong-answers]], [[a-field-is-its-own-storage-and-a-foreach-over-an-assignment-is-its-alias]], [[an-empty-arm-is-the-empty-list-and-a-copys-tr-is-not-pinned]].
