---
name: the-seventh-final-audit-s-wrong-answers
description: "Seventh final goal audit 2026-12-04 (read-only), heads c61722d6 / 0281d9e7: gates hold; 2310 fresh probes (probes/t) found 117 silent wrong answers in nine classes V1-V9; the operand rule is not asked of a `return` list or a list assignment used as an argument; `s///r` that matches nothing hands its target on; a sub's empty last value after a possible return; chalk's `undef $x` is not a store; the verifier flags 0 of 117"
metadata:
  type: project
---

Seventh final audit of the memory-model goal (2026-12-04;
docs/research/2026-12-04-memory-model-final-audit-7.md). Producer c61722d6,
chalk 0281d9e7. No code changed. New probes `probes/t/` (2310): SAME 1389,
REFUSED 785, LOUD 19, **WRONG 117** (first round 9 of 2000, 0.45%; rounds
aimed at each wrong 108 of 310). Audit 6's U1-U20 are closed as probed,
U17 and the operand rule one shape short.

**The classes** (report section 4; `t/_classes.tsv` names each probe's):
- Sixth-audit fixes one shape short: V1 (19) `return (@$r, c())` reads the
  array before the call stores; V3 (5) `f($x, (($x, $y) = ($y, $x)))` passes
  one node three times; V6 (26) `s/z/9/r` that matches nothing hands on its
  target (`subst` is in %NEW_VALUE, EffectTable.pm:258; U11 only fixed the
  matching case); V4 (18) a sub with an early return ending in `((), ())`, a
  call or `do` or `eval` that returns empty, returns undef for the empty
  list; V9 (2) `f(local($x), $x++)` passes the raw read for the old value
  (undef, perl 0), wrong with SON_NO_PROMOTE=1 too.
- New: V2 (21, chalk) `undef $x` in an anonymous sub handed `$x`: `$_[0]` is
  still 1; V5 (7) `__CLASS__` in an inherited method is the defining class
  (FromOptree.pm:8698); V8 (10, chalk) `main->can("f") == \&f` is false.
- Also one shape short: V7 (9) a slice through the wrong kind of reference
  does not die (U18 was the whole aggregate).

**Lessons:**

- **A rule asked at the call sites you listed is not asked everywhere.** The
  operand rule is asked of call arguments, print, join, list constructors;
  `return` and a list assignment's value were not on the list. Ask it where
  a list is made, not where one is consumed.
- **"New value" is a property of the op and its flags and its outcome.**
  `s///r` makes a new value only when it matches (perl copies either way;
  the wire hands the target on when nothing matched).
- **Fail closed, then lower worked.** Audit 6's generator found 118 wrong in
  1258; the same idea with 70 operands and 17 new consumers found 3 in 1156.
  The wrongs are now at the edges of rules, found by hand.
- **The verifier still sees none of it:** 0 of 117 wrong wires flagged; the
  10 it rejects are all refused by chalk. Wrong values are well-threaded.
- B::SoN writes a wire for a program perl refuses to compile (`tk45`), and
  chalk runs it. `my %inv = reverse %h; $inv{$_}` is stopped LOUD by the U18
  kind check (`tj70`): a valid program.
- Probes that break a verifier rule or the pre-scan agreement test go in `probes/t/unverified/`: three
  producer tests glob `probes/*/*.pl`.
