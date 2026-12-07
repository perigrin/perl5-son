---
name: a-num-to-str-coercion-that-drops-digits-is-a-type-change
description: "A Num->Str coercion that drops digits loses information; Num <: Str needs it one-to-one; constants perl coerced at compile time arrive as Str and load as Str"
metadata:
  node_type: memory
  type: feedback
  modified: 2026-12-07T00:00:00.000Z
---

**Rule (perigrin, 2026-12-07):** a Num->Str coercion that drops digits is a
type change that loses information, not rounding within a type. Num <: Str
needs that coercion to be one-to-one. Constants perl coerced at compile time
arrive as Str and load as Str. ("Calculating the correct answer and throwing
it away due to formatting isn't actually calculating the correct answer.")

**Why:** perl turns some constant NVs into strings while compiling, with its
lossy %.15g: a constant hash key (`$h{2**63}` -- the multideref holds the
shared PV "9.22337203685478e+18"; op.c hekifies it and frees the NV) and a
folded string op (`"k" . 2**63` is const[PV "k9.22337203685478e+18"] s/FOLD).
The NV is gone from the optree; B::SoN's wire has `const_type: string`, and
chalk loads it as that Str. The same number computed at run time prints
exact, so chalk has two keys (`9.22337203685478e+18`, `9223372036854775808`)
where perl has one, and `"k" . 2**63 eq "k$t"` is false. Declared `correct:`
(owner): the optree hands chalk a Str made by a lossy coercion, and
perlnumber says "If the source number can be represented in the target form,
that representation is used".

**How to apply:**
- Never "recover" a number from a constant Str, and never refuse one for
  looking like a rounded number: it is the Str perl made.
- Tested in t2-numeric-forms-deviate-only-when-exact.t (4b). In the 23,430
  probe optrees one folded PV holds an e+15..e+19 form (yyg42, `1e+15|1e+16`,
  exact values): no probe or corpus case reaches the split.
- To scan optrees for such constants: `perl -MO=Concise,-exec F` and grep
  `(const\[PV|multideref).*[0-9]e\+1[5-9]`.

Related: [[an-nv-prints-its-exact-whole-value]], [[concise-is-a-rendering-not-the-optree]].
