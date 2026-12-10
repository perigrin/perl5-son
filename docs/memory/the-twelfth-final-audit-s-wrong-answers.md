---
name: the-twelfth-final-audit-s-wrong-answers
description: "Twelfth final goal audit 2026-12-10 (read-only, run on Opus at the owner's request in place of Fable), heads a24f2724 / 4d84c82ee: 476 probes (kd*), 77 wrong in 2 producer classes, both in the memory model, neither in chalk's lib: V1 a foreach over `(my $x = SRC)` / `($x = SRC)` / `(++$x)` is a copy written back at the pass's end (the body reads $x stale); V2 `s///`/`tr///` on a class field, and chop/chomp/op=/list match/$_[0] on `($field = SRC)`, never store into the field"
metadata:
  type: project
---

Twelfth final audit of the memory-model goal (2026-12-10;
docs/research/2026-12-10-memory-model-final-audit-12.md). Producer a24f2724,
chalk 4d84c82ee. No code changed. 476 hand-written probes `kd001`-`kd476`:
SAME 245, REFUSED 153, LOUD 1, **WRONG 77**. Chalk has 393 as rows; the 77
and six unverified wires are in probes/kd.

- **First round clean**: 212 probes over every remaining consumer of
  `($x = SRC)`, `(my $x = SRC)`, `($x ||= ...)`, `(local $Y = ...)`,
  `($h{k} = ...)`, `(++$x)` and splice/wantarray/string ++/each-delete/element
  refs/local on elements/nested stores: 0 WRONG. Audit 11's fix holds.
- **V1 (39)**: `for my $e (my $x = $h{k}) { $e .= 'z'; print $x }`, `for (my $x
  = $s) { s/^\s+//; print $x }`: the `my` iterator is a copy written back at
  the pass end (FromOptree.pm :20228, :20290); the stale-alias rule (:6880-6943)
  only demotes for stores BY NAME and `_handed_on_leaves` of an assignment
  item is the sassign, not its target. After-loop reads are right -- audit 11's
  probes printed after the loop. Plain `$x` item: T2 refuses (PadAccess).
- **V2 (38)**: `field $n = 'ab'; $n =~ s/a/A/` leaves $n: `_subst_target`
  (:27576) and tr (:8405) make `PadAccess targ` for a field's targ; chop
  (:27064) too; `_assigned_my_targ` (:19457) answers a field as a `my`, so
  `($n = $v) += 2` reads a versionless FieldAccess and stores nothing.
  `.= 'z'` and `++` on `($n = $v)` are SAME.
- **Lesson: probe each storage kind with each op, and read inside the loop,
  not only after it.** Fields were the storage kind no audit enumerated;
  "print after the loop" hid a write-back placed at the pass end.

Related: [[the-eleventh-final-audit-s-wrong-answers]], [[an-append-or-a-reference-to-an-assignment-is-its-target]], [[a-foreach-item-in-memory-is-read-through-its-alias]].
