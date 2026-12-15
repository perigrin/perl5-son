# Audit of the SoN IR against the SSA literature (2026-11-19)

- [REPORT.md](REPORT.md): the audit. Findings, the four areas (memory chain,
  loops, calls, cross-cutting), a table of every departure from the theory
  with a verdict, 59 new silent wrong answers in 10 classes, and a
  recommended order of work marking which steps change the wire format.
- `wrong_W*.md`: script-generated listings of each wrong-answer class.
- `probes/p/`, `probes/q/`: the 418 probe programs (perl in, compared with
  chalk's output), with the run logs (`_all.log`, `_run*.log`).
  `probes/w/`: programs whose wires the report quotes.
  `probes/a/`: the 288 one-line probes of the 2026-11-22 goal audit
  (../2026-11-22-memory-model-goal-audit.md, section 2), named `au` plus the
  audit's batch letter and number (`aun1` is its batch n, probe 1);
  `_run1.log` is their sweep at producer 2d67c84, chalk 287e5da1 (55 WRONG).
  `probes/l/`: lw1-lw96, a loop body writing an aggregate after reading it.
  `probes/r/`: the 499 probes of the 2026-11-23 re-audit
  (../2026-11-23-memory-model-goal-re-audit.md, section 3), in chalk's
  `t/data/audit-probes` as `re` plus their name (`a01.pl` is `rea01`).
  `probes/f/`: the 847 probes of the 2026-11-24 final audit
  (../2026-11-24-memory-model-final-audit.md, section 3); `_run1.log` is their
  sweep (111 WRONG), `_base.log` the wrong ones at the re-audit's heads.
  The three whose wires broke a verifier rule (a55, d61, o11) sat in
  `unverified/` until branch `final-audit` fixed the producer; they are in
  `f/` now. In chalk's `t/data/audit-probes` as `fa` plus their name
  (`a01.pl` is `faa01`), gated with WRONG 0 since `final-audit`.
  `probes/cpa/`: cpa01-cpa35, the fix probes of designs A and B1
  (docs/plans/2026-11-24-copy-and-local-unwind.md), copied from chalk's
  `t/data/audit-probes` beside the audit's own.
  `probes/z/`: the 828 probes of the 2026-11-25 second final audit
  (../2026-11-25-memory-model-final-audit-2.md, section 4); `_run1.log` is their
  sweep at producer 888d71b, chalk f1d9aa74 (57 WRONG). `zlib/` holds the two
  modules the package probes load. The two whose wires broke a verifier rule
  (pa79, un75) sat in `unverified/` until branch `audit2` fixed the producer
  (pa79) and the verifier (un75); they are in `z/` now. In chalk's
  `t/data/audit-probes` as `z` plus their name (`cp01.pl` is `zcp01`), gated
  with WRONG 0 since `audit2`.
  `probes/y/`: the 1373 probes of the 2026-11-25 third final audit
  (../2026-11-25-memory-model-final-audit-3.md, section 4); `_run1.log` is their
  sweep at producer 76f33aa, chalk eca706af (146 WRONG, and `ya57`, which is
  not counted). `ylib/` holds the modules the `yd` probes load. The 39 in
  `unverified/` break a verifier rule (30) or the pre-scan agreement test (9). Not in chalk's
  `t/data/audit-probes` yet.
  `probes/x/`: the 825 probes of the 2026-11-26 fourth final audit
  (../2026-11-26-memory-model-final-audit-4.md, section 4); `_run1.log` is their
  sweep at producer 7656d8ef, chalk 07111727 (72 WRONG). `min/` holds the
  minimized program of each class, `_nopromote.log` the 69 wires with a promoted
  node run again with `SON_NO_PROMOTE=1`, `_y_left_out.log` the 110 audit-3
  probes chalk's `BASELINE.tsv` leaves out, `_verify.log` SoN::Verify over the
  new wires. The 8 in `unverified/` break a verifier rule (1) or the pre-scan
  agreement test (7). Not in chalk's `t/data/audit-probes` yet.
  `probes/v/`: the 2576 probes of the 2026-11-27 fifth final audit
  (../2026-11-27-memory-model-final-audit-5.md, section 4); `_run1.log` is their
  sweep at producer 396aae40, chalk a2fe984d (301 WRONG), `_classes.tsv` the
  class (Q1-Q18) of each wrong one, `_nopromote.log` the 301 run again with
  `SON_NO_PROMOTE=1` (23 SAME), `_y_left_out.log` the 16 audit-3 probes still
  out of chalk's gate, `_verify.log` SoN::Verify, the pre-scan instruments and
  the clause 3 scan over the new wires. The 27 in `unverified/` break a
  verifier rule (17) or the pre-scan agreement test (10). Not in chalk's
  `t/data/audit-probes` yet.
  `probes/u/`: the 2337 probes of the 2026-11-30 sixth final audit
  (../2026-11-30-memory-model-final-audit-6.md, section 4); `_run1.log` is their
  sweep at producer 33a20eb2, chalk 11fc88db (259 WRONG), `_classes.tsv` the
  class (U1-U20) of each wrong one, `_nopromote.log` the 259 run again with
  `SON_NO_PROMOTE=1` (2 SAME), `_verify.log` SoN::Verify and the pre-scan agreement test over the new wires.
  The 30 in `unverified/` break a verifier rule (26; chalk's loader refuses all
  26) or the pre-scan agreement test (4).
  Not in chalk's `t/data/audit-probes` yet.
  `probes/t/`: the 2310 probes of the 2026-12-04 seventh final audit
  (../2026-12-04-memory-model-final-audit-7.md, section 4); `_run1.log` is their
  sweep at producer c61722d6, chalk 0281d9e7 (117 WRONG), `_classes.tsv` the
  class (V1-V9) of each wrong one, `_nopromote.log` the 117 run again with
  `SON_NO_PROMOTE=1` (2 REFUSED), `_verify.log` SoN::Verify and the clause 3 scan over the new wires.
  The 11 in `unverified/` break a verifier rule (10; chalk refuses all 10: the
  loader 9, an XS call 1) or the pre-scan agreement test (1, tk15).
  Not in chalk's `t/data/audit-probes` yet.
  `probes/t/tr*.pl`: the 10831 probes of the 2026-12-04 eighth final audit
  (../2026-12-04-memory-model-final-audit-8.md, section 4), in the same directory
  as audit 7's; their side files are `_tr_`: `_tr_run1.log` is their sweep at
  producer 055bb5e4, chalk b425f556 (436 WRONG), `_tr_classes.tsv` the class
  (R1-R28) of each wrong one, `_tr_base.log` the 436 at audit 7's heads (6 SAME),
  `_tr_nopromote.log` the 436 with `SON_NO_PROMOTE=1` (436 WRONG), `_tr_verify.log`
  SoN::Verify and the clause 3 scan over the new wires. 18 of them are in
  `unverified/`: 14 break a verifier rule (chalk's loader refuses all 14), 4 the
  pre-scan agreement test (trq102, trr18, trr56, trs015).
  `tools/tr/` has the eight generators (`gen_tr?.pl`), the filter that drops
  what perl does not answer one way (`prefilter.pl`) and `classify.pl`.
  Not in chalk's `t/data/audit-probes` yet.
  `probes/ka/`: the 13 of the 165 probes of the 2026-12-07 ninth final audit
  (../2026-12-07-memory-model-final-audit-9.md) that are not in chalk's
  `t/data/audit-probes`: the 12 WRONG (S1, S2) and, in `unverified/`, ka145
  (a verifier rule broken in List::Util's own subs). `_run1.log` is the sweep
  of all 165 at producer 64c4445b, chalk ab3a0807f. The other 152 are chalk's
  `ka*` rows. The 12 WRONG are rows too, SAME, under their own names since
  branch perl544 fixed S1 and S2 (`ka145` stays out).
  `probes/kb/`: the 11 of the 245 probes of the 2026-12-08 tenth final audit
  (../2026-12-08-memory-model-final-audit-10.md) that are not in chalk's
  `t/data/audit-probes`: the 10 WRONG (T1: an in-place op on `($x = $y)` with
  $y in memory writes $y) and, in `unverified/`, kb140 (a read of a file-scope
  `my @a` at no version in a named sub). `_run1.log` is the sweep of all 245
  at producer 6d622be3, chalk 0c4ca7760. The other 234 are chalk's `kb*` rows.
  `probes/kc/`: the 30 of the 202 probes of the 2026-12-10 eleventh final audit
  (../2026-12-10-memory-model-final-audit-11.md) that are not in chalk's
  `t/data/audit-probes`: the 29 WRONG (U1: a `.=` on an assignment from an
  element or a package scalar appends to the source; U2: `\($t = $s)` is a
  reference to $s) and, in `unverified/`, kc183 (a foreach alias read after a
  store, `alias-not-private`). `_run1.log` is the sweep of all 202 at producer
  5e26ee08, chalk cc03a87b5. The other 172 are chalk's `kc*` rows.
  `probes/kd/`: the 83 of the 476 probes of the 2026-12-10 twelfth final audit
  (../2026-12-10-memory-model-final-audit-12.md) that are not in chalk's
  `t/data/audit-probes`: the 77 WRONG (V1: a foreach over an assignment into a
  `my` is a copy written back at the pass's end, so the body reads the old
  value; V2: `s///`/`tr///` on a class field, and in-place ops on
  `($field = SRC)`, are not stored into the field) and, in `unverified/`,
  kd010 kd012 kd320 (a `return` in such a foreach) and kd380 kd396 kd442 (a
  field read at no memory version). `_run1.log` is the sweep of all 476 at
  producer a24f2724, chalk 4d84c82ee. The other 393 are chalk's `kd*` rows.
  `probes/ke/`: the 41 of the 330 probes of the 2026-12-10 thirteenth final audit
  (../2026-12-10-memory-model-final-audit-13.md) that are not in chalk's
  `t/data/audit-probes`: the 41 WRONG (W1: an `s///` or `tr///` through a `my`
  foreach iterator over a list that is not a place -- a call's list, `values`, a
  hash slice, a class field -- stores the count, not the new string).
  `_run1.log` is the sweep of all 330 at producer 32a3c632, chalk e05d33b4a.
  The other 289 are chalk's `ke*` rows.
  `probes/kf/`: the 63 of the 317 probes of the 2026-12-10 fourteenth final audit
  (../2026-12-10-memory-model-final-audit-14.md) that are WRONG, all through a
  `my` foreach or map alias over a list that is not a place: X1, a 4-argument or
  lvalue `substr` never reaches the item (23); X2, a sub writing `$_[N]` of the
  alias misses it (26); X3, an `s///` in a conditional arm never reaches the item
  (14). `probes/kf/unverified/`: kf105 kf106 kf115 kf204 kf205 kf285 kf286 kf287
  kf288, whose wires break a verifier rule (read-unversioned `$_`/`@_`; refused by
  the loader, L13). `_run1.log` is the sweep of all 317 at producer 0c04d3fe,
  chalk d579b178b. The other 245 are chalk's `kf*` rows.
  `probes/kg/`: the 46 of the 359 probes of the 2026-12-11 fifteenth final audit
  (../2026-12-11-memory-model-final-audit-15.md) that are WRONG: Y1, a `sprintf`
  with `%n` whose value is dead is dropped with its store (21); Y2, an `s///` in a
  loop body on a stacked subject (a package scalar, `$@`, an `our` iterator,
  `(my $t = $s)`) leaves the subject in a list beside the result (16); Y3, a sort
  comparator writing `$a` or `$b` never writes the element (9).
  `probes/kg/unverified/`: kg119 kg212, whose wires break a verifier rule
  (read-unversioned `$_`/`$g`; refused by the loader, L13). `_run1.log` is the
  sweep of all 359 at producer 05e500a4, chalk 17e70ce5a. The other 311 are
  chalk's `kg*` rows.
  `probes/kh/`: the 62 of the 400 probes of the 2026-12-11 sixteenth final audit
  (../2026-12-11-memory-model-final-audit-16.md) that are WRONG: Z1, a destructive
  `s///` or a `tr///` on a package scalar takes as its subject the value the walk
  last bound to the name, stale in a loop's later passes and after a write the
  walk does not bind (a sub, `$_[0]`, an arm, `eval`) (41); Z2, a code value
  called in a `$_` foreach, map or grep inside a sub: the anonymous callee sees no
  `$_` (15); Z3, a sort comparator calling a sub that writes `$a`/`$b` by name
  (6). `probes/kh/unverified/`: the 25 whose wires break a verifier rule
  (read-unversioned `$g`/`$_`; refused by the loader, L13). `_run1.log` is the
  sweep of all 400 at producer d7071645, chalk 4756d644e. The other 313 are
  chalk's `kh*` rows.
  `probes/m/`: the 130 probes of the 2026-12-15 audit 12
  (../2026-12-15-memory-model-final-audit-12.md): 22 WRONG at producer
  a0e5fab9 (G1 `$x = $x . E`, G2 sort outside package main, G3 sprintf map/grep
  and `$1`), all refused by name after.
  `probes/n/`: the 351 probes of the 2026-12-15 audit 13
  (../2026-12-15-memory-model-final-audit-13.md). `_run1.log` is their sweep at
  producer 7f4d3de3, chalk abb236784: 16 WRONG (H1 `$$r = $$r . E`, H2
  `$x = $x . ($x =~ tr///)`), and x05/x07, perl's own freed-SV garbage, not
  counted. `_wrong-confirm.log`: each WRONG run against perl twice.
- `tools/`: the audit's scripts -- `ch.sh`/`runp.sh` (run a probe: B::SoN,
  then chalk T2, then lli, against perl), `d.pl`/`dump.pl` (compact wire
  dump), `census.pl` (which effects are on the memory chain),
  `memcheck.pl` (memory-version kinds, Phi arity, agreement of the two
  orderings), `stats.pl`, `ti.pl`/`ti2.pl` (TypedInvariant on a wire),
  `gen_corpus.pl`/`gen_chalklib.sh` (make the wires).

The tools were run from `/tmp/claude-0/audit/` and still name paths there;
point them at a working directory before rerunning. Generated wires (`.json`)
and LLVM output (`.ll`) are not committed: the tools regenerate them.

Theory: [docs/research/ssa/](../ssa/README.md).
