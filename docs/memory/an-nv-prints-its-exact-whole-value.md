---
name: an-nv-prints-its-exact-whole-value
description: "chalk prints a whole NV within an IV/UV exactly where perl's %.15g reads back as another number; everything else is perl's %.15g; 25 probes declared correct: deviations"
metadata:
  node_type: memory
  type: feedback
  modified: 2026-12-07T00:00:00.000Z
---

**Rule (perigrin, 2026-12-07):** "Calculating the correct answer and throwing
it away due to formatting isn't actually calculating the correct answer.
Information is meaningless unless you can communicate it correctly."

chalk's NV stringification (`t2_num_str`, lib/Chalk/Target/LLVM/Runtime.pm --
the one place print, interpolation, join, `sprintf "%s"`, concat, hash keys
and `eq` all reach) prints perl's %.15g, except: a WHOLE number within an
IV/UV (-2^63 <= x < 2^64) whose %.15g reads back as another number prints as
its integer. `"1.0" + 1e15` prints 1000000000000001 every time; perl prints
1e+15 first and 1000000000000001 once it has cached the IV on the variable.

**Non-whole values keep %.15g (owner, same day):** the double behind 0.1+0.2
is itself only an approximation of 0.3, so 0.30000000000000004 would expose
rounding error, not show the answer; perl's 0.3 is better. Past 2^64 also
%.15g. (A first version printed the shortest %.16g/%.17g for non-whole values;
perl's precedent for that shape is B::Deparse's const(): `"$nv"`, then
`%.20g` if that does not read back. Dropped by the ruling.)

**Why:** chalk keeps no per-variable "read as an integer" history, so where
perl's form hangs on that history chalk prints the exact value every time.
Where perl prints the same value in another form (5.44's `"1.0" * 1e15`
second use: 1000000000000000 vs chalk's 1e+15) that too is a declared
same-value deviation.

**How to apply:**
- Every place this makes chalk differ is a `correct:` deviation, declared by
  name: t2-numeric-forms-deviate-only-when-exact.t (inline, judged by
  Harness::Deviation::judge), t/data/audit-probes/DEVIATIONS.tsv for probes.
- Probes now have a DEVIATES verdict (AuditProbe, owner-approved
  2026-12-07): a probe declared in DEVIATIONS.tsv passes only on its declared
  output with perl's exit status; an undeclared difference, another output or
  a stale declaration is WRONG (t/bootstrap/ir/audit-probe-deviations.t).
- Measured: 25 SAME probes became DEVIATES (2^63, -2^63, 2^53, 3^40, ...),
  each checked token by token: the changed token is an integer whose %.15g is
  perl's. 0 of 431 corpus cases (no e+15..e+19 in any perl output). Cheap
  prefilter: only a probe whose perl output has `\de\+1[5-9]` can change.

Related: [[a-num-to-str-coercion-that-drops-digits-is-a-type-change]], [[the-project-runs-on-perl-5-44]].
