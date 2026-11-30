---
name: the-sixth-final-audit-s-wrong-answers
description: "Sixth final goal audit 2026-11-30 (read-only), heads 33a20eb2 / 11fc88db: gates hold; 2337 fresh probes (probes/u) found 259 silent wrong answers in twenty classes U1-U20; an op with an op-map row and no handler (cmpchain) is outside the fail-closed table; `my @e = LIST if COND` and a `/g` match in a loop get no node; the verifier flags 0 of 259 and the loader refuses all 26 verifier-dirty wires"
metadata:
  type: project
---

Sixth final audit of the memory-model goal (2026-11-30;
docs/research/2026-11-30-memory-model-final-audit-6.md). Producer 33a20eb2,
chalk 11fc88db. No code changed. New probes `probes/u/` (2337): SAME 1269,
REFUSED 790, LOUD 19, **WRONG 259** (first round 61 of 1380, 4.4%; rounds
aimed at each wrong 198 of 957). Audit 5's Q1-Q18 are closed as probed.

**The classes** (report section 4; `u/_classes.tsv` names each probe's):
- U2 (10) `1 < $x < 3` is `1 < 3`: cmpchain_and / cmpchain_dup have a row in
  OpMap.pm:510 and no handler. U1 (17) a signature `$x //= 5`: the wire says
  `default_when`, chalk ignores it.
- Stores with no node and no GAP: U3 (29) `my @e = (7, 8) if $c` (perlsyn
  calls a `my` under a modifier undefined; perl runs it); U4 (3)
  `my @e; @e = (7, 8) if $f` prints `2`; U9 (15) `$s =~ /a/g;` as a statement
  in a loop is a floating RegexMatch, `pos` never set; U20 (2) a `join` that
  keeps only its separator.
- Fifth-audit fixes one shape short: U5 (14) a sub ending in `()` after a
  possible `return` returns undef; U10 (7) `g(scalar(@$x))` passes `$x`;
  U12-U14 (59) `?:` and `$$r` as arguments, foreach over `$$r` or a slice, a
  `map` list's `//`, `do`, `sort`, `grep` items; U6 (13) an ADJUST block's
  store to an outer `my` (the program graph reads it as a constant); U17 (2)
  `f(local($x), $x = 9)` promoted, V14 passes, SAME with SON_NO_PROMOTE=1.
- Never probed before: U7 (12) `for $j (...) { last }` leaves the iterator in
  the outer `my`; U8 (5) the count of `my ($p) = $s =~ /(z)/` is 1; U11 (18)
  `s///r` beside a call storing its target (chalk); U15 (14) a hash's values
  as arguments; U16 (24) an element by index after `unshift`/`push`; U18 (11)
  `%$aref` does not die (chalk); U19 (4) NaN `<=>`.

**Lessons:**

- **A table row is not a meaning.** The fail-closed check covers flags. An op
  with a stack-effect row and no handler lowers to whatever its neighbours
  left on the stack. Refuse an op no handler names.
- **"Did the handler store" must be asked of every store op,** not only of
  TARGMY and `local`: an `aassign` under a modifier and a void `/g` match
  left memory and every slot untouched and nothing noticed.
- **The verifier checks threading, not values.** 0 of 259 flagged; eight
  classes are wrong values on a well-formed wire. Only the differential run
  sees them.
- **The loader now refuses what the verifier rejects** (L12-L14): all 26
  verifier-dirty wires were refused by name. Audit 5's gap is closed.
- **A generator finds more per hour than hand-written probes** (110 operand
  expressions x 6 consumers: 118 of the wrongs), but perl's stack is not
  reference counted: 65 generated programs read a freed scalar in perl itself
  (14 segfault). Filter those by hand or by rule before counting.
- **A probe at 0.3 s is cheap.** Run each batch as it is written; write the
  second round from the first round's log, not from a plan.

Related: [[the-fifth-final-audit-s-wrong-answers]],
[[the-producer-fails-closed-by-flag-and-by-operand]],
[[a-folded-comparison-lives-in-a-flag]].
