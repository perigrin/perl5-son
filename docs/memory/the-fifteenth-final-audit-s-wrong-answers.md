---
name: the-fifteenth-final-audit-s-wrong-answers
description: "Fifteenth final goal audit 2026-12-11 (read-only), heads 05e500a4 / 17e70ce5a: 359 probes (kg*), 46 wrong in 3 classes, none new with the audit-14 fixes (all WRONG at 4e1dc301 too); the fixes' neighbours (OPf_MOD-on-read ops through an alias, consumers not the next op) all SAME or refused; Y1 a dead sprintf with %n is dropped with its store (EffectTable %PURE :146, the reads_its_operands shortcut); Y2 an s/// in a loop body on a stacked subject leaves it on the stack (loop-body handler :22057 lacks the main walker's pop :27993); Y3 a sort comparator writing $a/$b never writes the element"
metadata:
  type: project
---

Fifteenth final audit of the memory-model goal (2026-12-11;
docs/research/2026-12-11-memory-model-final-audit-15.md). Producer 05e500a4,
chalk 17e70ce5a. No code changed. 359 probes `kg001`-`kg359`: SAME 156,
REFUSED 157, LOUD 0, **WRONG 46**. Chalk has 311 as rows; the 46 are in
probes/kg, 2 whose wires break L13 in probes/kg/unverified. The verifier
flags none of the 46. All 46 are WRONG at 4e1dc301 too.

- **The audit-14 fixes hold**: printf/sprintf/say/print/join/pack/die/push
  through a foreach/map/grep alias with a write before or after;
  `printf "%s %s", $e, $h{$e}`, `?:`, `//`, `||`, `&&`, list slices,
  nested calls, method and element arguments, interpolated subscripts.
- **Y1 (21)**: `sprintf("abc%n", $x)` whose value is dead (void, an unused
  `my`, a concat, a list, a sort block) is not in the graph:
  `EffectTable.pm:146` `%PURE` lists sprintf; the `shortcut:` at :233 said
  "upgrade when one is probed". Chalk refuses `%n` (Values.pm:1557) only
  where it emits the sprintf: printf %n and a used sprintf %n are REFUSED.
- **Y2 (16)**: in a foreach/while/map body, `s///r` (or destructive in list
  context) on `our $g`, `$@`, an `our` iterator, `(my $t = $s)` puts the
  subject in the list before the result: `print $@ =~ s/\n//r` prints it
  twice. The main walker pops the stacked subject (FromOptree.pm:27993) and
  passes `$r_value_ok`; the loop-body walker's own handler (:22057-22167,
  :22085) does neither. Not memory: a stack error.
- **Y3 (9)**: `sort { $a .= '.'; $a cmp $b } @a` leaves @a and the result
  unchanged. The comparator stores the package `$a` (EntryWrite); nothing
  makes it a store into the list, `_sort_comparator_name` (:26648) refuses
  only `local`; chalk's ASortBy sorts APush'ed value copies
  (Containers.pm:358-376).

**Lessons.**
- A `shortcut:` comment is a WRONG waiting for its probe: grep them
  (ponytail-debt) at the start of an audit and probe each one.
- A consumer's refusal that sits behind dead-code removal guards nothing:
  if the producer may drop the op, the refusal must be the producer's.
- A probe whose write never fires proves nothing (kf271's `s/z/Z/` on
  `('b', 'a')`): make the write happen, then print before and after.
- Two handlers for one op drift in stack discipline as well as stores
  (W1, X3, Y2): diff the walkers' handlers op by op.
- Under `perl -i`, a helper's `<>` (or `local @ARGV; <>`) edits the files
  it reads too, and a `die` mid-run leaves the target empty: read with
  `open`, write to `.new`, then `mv`.

Related: [[the-fourteenth-final-audit-s-wrong-answers]], [[a-write-back-hears-every-version-of-its-slot]], [[the-effect-table-is-the-one-statement]].
