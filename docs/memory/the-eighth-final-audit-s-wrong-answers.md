---
name: the-eighth-final-audit-s-wrong-answers
description: "Eighth final goal audit 2026-12-04 (read-only), heads 055bb5e4 / b425f556: gates hold; 10831 fresh probes (probes/t/tr*, mostly generated) found 436 silent wrong answers in 28 classes R1-R28; context is worked out from the tree's shape, not read from the op (77); a wrong-kind dereference dies only where an element is read (90); a foreach/@_ alias is a copy on both sides (54); read-only is checked on the wrong set (54); 6 are new with the fix cycle; the verifier flags 0 of 436"
metadata:
  type: project
---

Eighth final audit of the memory-model goal (2026-12-04;
docs/research/2026-12-04-memory-model-final-audit-8.md). Producer 055bb5e4,
chalk b425f556. No code changed. New probes `probes/t/tr*.pl` (10831): SAME
5147, REFUSED 5021, LOUD 227, **WRONG 436** (first round 302 of 10417, 2.9%;
second round 134 of 414). Audit 7's V5 and V6 are closed outright; the other
seven are closed in their own shape and open one shape over. At audit 7's
heads 430 of the 436 are wrong too.

**The classes** (report section 4; `t/_tr_classes.tsv` names each probe's):
- What a sub returns (121): R9 `sub r { do { (1, 2, 3) } }` returns 3; R10
  `return (0, reverse @x)` counts; R11 `keys %e`, a match, `localtime` after
  an early return are one value; R12 `sort(l())` is one value; R13 a match
  in a hash literal is a truth value; R14 (chalk; 6 new with the fix) a sub
  ending in `my $v = e0()` returns nothing; R15 an empty block or `if` as
  the tail returns the `shift`; R16 `COND ? "n" : $f->()`.
- Aliases (111): R3 `$_++ for defined $x` does not die; R4 `$_++ for
  $a[$#a]` is lost (the promoted `@a` is read); R5 `for my $e ($x) { $x .=
  "a"; print $e }` is stale; R28 `my @c = @_; @_ = ()` empties `@c`.
- The wrong kind of value (101): R1 `\@$n`, `\%$n`, `*$n`, a whole copy
  outside eval do not die; R2 legal `$$n` (a qr// object, undef as an
  lvalue) dies.
- Lists read later (51): R6 `printf` and `die` lists; R7 (chalk) `push @t,
  @$r, c()`; R8, R17, R18 a list assignment as a list; R19 `g($x--, c())`.
- Single areas (52): R20 a non-closure anonymous sub is one CV; R21 `local
  $x{k};` on a `my` hash has no node; R22 `chomp(my $e = $@)`; R23-R27.

**Lessons:**

- **Context is on the op; do not infer it.** Eight classes are the walker
  working out list or scalar from the tree's shape. `OPf_WANT` says it, and
  where it is unset the context is the caller's.
- **A check on the reader misses every other consumer.** V7's fix checks the
  kind where an element is read; `\@$n` and `*$n` read no element. Put the
  check on `rv2av`/`rv2hv`/`rv2sv`/`rv2cv`/`rv2gv`.
- **A per-shape fix moves the edge one shape.** Seven of nine classes: the
  shape audit 7 named is right, its neighbour is not. `return` was added to
  the operand rule's list by hand; `printf` and `die` were not.
- **A fix can cross the line the other way.** V4(b) forwards a callee's "no
  value"; it now forwards it through `my $v = e0()` (6 probes right before).
  The kind check stops 36 valid programs; the read-only check stops 11.
- **Generators need new rows, not more rows.** Eight generators, 9458
  programs, 284 wrong; the yield was in operands and consumers no audit had
  used (`$a[$#a]`, `defined $x`, `\@$n`). A hand set on a closed class
  (`tre`, 69) found 0.
- **The verifier still sees none of it:** 0 of 436 flagged; a store with no
  node (R21, R4) breaks no rule. The 14 it rejects chalk's loader refuses.
- `pre-scan-agrees-with-the-walk` and `loop-body-is-walked-once` take 53
  minutes with 23406 probes (4 jobs each). Four new probes disagree (in
  `unverified/`); `trs015` is the unsafe side: the scan misses `$e++` in a
  foreach inside an eval, and the walk refuses it by name.
- Prefilter the programs: perl must compile them, give one answer under six
  hash seeds, print no address, and not end in a signal (exit 129-160 under
  `timeout`). Three seeds let two hash-order probes through.
- `AuditProbe::run_all` reports a missing file as REFUSED; pass absolute
  paths. A memory Phi's own inputs are memory: a clause 3 scan must skip
  them or it reports false faults.
- The generators are in `docs/research/son-ir-audit-2026-11-19/tools/tr/`.
