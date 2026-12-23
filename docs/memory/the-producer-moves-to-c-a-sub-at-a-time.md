---
name: the-producer-moves-to-c-a-sub-at-a-time
description: How B::SoN is ported to XS - an overlay replaces each Perl sub, SON_PP=1 is the answer key, and what a parity check has to pin or sort
metadata:
  type: project
---

A C sub `SoN::XS::PKG::name` replaces `PKG::name` when PKG ends with
`SoN::XS::overlay(__PACKAGE__)`. The Perl stays in `%SoN::XS::PERL`, and
`SON_PP=1` runs the producer all in Perl: that is the answer key. The port is
done when the wires are byte-identical, then the Perl bodies go.

What parity needs:

- **Pin the hash order**: `PERL_HASH_SEED=0 PERL_PERTURB_KEYS=0`, or two Perl
  runs differ from each other.
- **A summary is in ADDRESS order.** `_ekey` holds a cv's address, so
  `summary` and `op_effects` come in another order in each process. Compare
  them sorted; keep the order of `_stores`, `own_effects`, `_target_effects`.
- **Ask about Chalk's own modules** (`SON_CHALK`), not the producer's: a ported
  sub has no body to ask about. The owner's call: Chalk is covered completely.
- **Collect subs with `defined &{...}`**, not `*{...}{CODE}`: perl keeps a sub
  in the stash as a bare code ref, and most samples went unasked.
- **Mutate the C once** and see the test fail. That is how the last one showed.

In C: `table[f()]` may read `table` before `f` moves it. Take the index first.
`SvREFCNT_inc_simple_NN(f())` calls `f` twice: it counted one handle and
stored another, freed one. Keep the value in a variable first. (Met again in
son_types.c: grep new C for `inc_simple.*\(aTHX` before a debugger.) `Renew` may
ask its size twice too. Keep a glob, not its hash: `local %h` puts in another.

`sv_bless` refuses a feature class's stash; `SvOBJECT_on` and `SvSTASH_set`
do it. A `method` cannot read such an object, so every method of a class goes
to C at once.

**Know which producer a check ran.** `-Ilib` alone takes the installed SoN.so,
which lacks the new C, and falls back to Perl without a word. Put
`blib/arch` on PERL5LIB (`tools/corpus-roundtrip.pl`, chalk runs); ask
`$SoN::XS::PERL{"PKG::name"}`. gates.sh built without a new header once and
passed on Perl; it now stops when the C does not build.

**How fast** (the owner, 2026-12-23): under 100 times perl's own parse now,
under 10 times in the end; 5s a file was a guess. On that day, roughly:
Earley.pm 190 times, all of Chalk's lib 335 times.

Related: [[the-producer-owns-t1]]

**Sample on a timer, not with NYTProf,** whose cost per call makes small subs look
big: StackSim seemed next and was 2%. Compare CPU time with the previous build,
run in turn: the machine was a third slower an hour later.

**Look for a repeated scan before porting a small sub.** Rank by inclusive time,
not only by a sub's own: two whole-program questions asked again for each file
cost more than twelve small helpers put into C saved. A memo keyed by the file
hides one when its answer is the program's.

**Break the C on purpose, and count what the sample holds.** A random sample can
miss a whole rule: the wire test had no loop's Phi until a mutant lived.
