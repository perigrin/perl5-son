---
name: check-an-analysis-as-the-program-runs
description: How the wrong types of Chalk's flow analysis were found - a run-time check of each value, T2's own suite, None as an alarm, and perl's real values, not the marked corpus alone
type: reference
---

Chalk's flow analysis (Chalk::IR::Analysis::Flow, 2026-12) gave every mark of the 472 corpus programs
a sound type, and still had more than twenty wrong rules. What found them, best first:

- **A build that checks each value against its type** (`CHALK_T2_CHECK_TYPES=1`), over all of T2's suite.
- **None as an alarm.** None says "never evaluated". A value that has one and is evaluated proves a
  rule wrong, and None on one value hides wrong types on all that read it.
- **perl's real values** at each mark, rather than what the mark says.
- **The subs that perl enters**, against those the analysis calls unreached. One call of a method by a name
  in a variable makes all of them reached, and the check says nothing.
- **Types of two versions compared** over a large real program (T2 itself).

What the rules missed was mostly a form nobody had listed: list every kind of assignment target, every
node kind the analysis never names, every sub that perl itself calls.

- "Nothing known yet" and "cannot be known" must differ, or the answer depends on the order.
- What the wire leaves out (a second parent class) reads as "not known", never as "none".
- A sub that leaves its caller's block by `last` never comes back, but the block's end is reached.
- A conversion that may run the program's own code is no pure node: do not share it.
- A type is not a representation: text `12` and the number 12 are one Int, and differ under `&`.

**Test runs:** a shell variable leaks into the program under test. `N=600` made census programs that
read `$ENV{N}` loop for ever: a false alarm. And do not edit a tree that a run reads.

**None is for a call that never comes back (owner, 2026-12-30).** Code that nothing calls has no value either,
but None there wrote over what T1 knew (`\%h` is a HashRef). It keeps T1's type, or is any value.
"DCE is different from the type": whether code runs is Flow's `is_reached`, for a later pass; a type says what the value is.
**Known gap:** undef handed in as an argument and then used as an array (`sub f ($r) { push $r->@*, 1 } f(undef)`):
perl makes the array, T2 stops with a message, and Flow calls what follows None. Mend both together.
