# Eighth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-04)

Producer worktree `au8-p`, branch `audit8`, 055bb5e4. Chalk worktree `au8-c`, detached at b425f556. No code was changed. The commit is this file, the probes in `docs/research/son-ir-audit-2026-11-19/probes/t/` (`tr*.pl` and the `_tr_*` side files), one README line and one memory note. It follows the seven final audits; read `2026-12-04-memory-model-final-audit-7.md` first.

## Verdict

**The gates hold and audit 7's nine classes are closed in the shapes audit 7 probed. The goal's first sentence still does not hold: 10831 new probes found 436 silent wrong answers in 28 classes. This is the largest probe set of any audit and the first that is mostly generated.**

- Audit 7's 117 wrong probes are rows in chalk's gate now. The gate is WRONG 0. That is the gate run handed to this audit; I did not re-run the sweep.
- 10831 new one-line probes: SAME 5147, REFUSED 5021, LOUD 227, WRONG 436 (4.0%). All 436 were run twice and reproduced. Each probe was run under perl with six hash seeds and gave one answer.
- First round, 10417 probes: 302 wrong (2.9%). Second round, 414 probes written around the first-round wrongs: 134 wrong. 15 second-round programs repeat a first-round program word for word; 12 of the 436 are such repeats, so 424 distinct wrong programs.
- **The fix cycle caused 6 of the 436.** Run at audit 7's heads (producer c61722d6, chalk 0281d9e7), 430 are wrong there too and 6 are right. The 6 are one shape: a sub that returns early and ends in `my $v = e0()` or `scalar(e0())`, where `e0` returns nothing. Chalk now forwards the callee's "no value" through a scalar assignment (R14).
- **Two of audit 7's classes are closed outright.** `__CLASS__` (V5): 0 wrong in 69. `s///r` that matches nothing (V6): 0 wrong among its 12 shapes in 12 consumers.
- **Seven are closed in their own shape and open one shape over.** The `return` list asks the operand rule now; `printf` and `die` do not (R6). A list assignment as an argument is refused; as the list of a `map`, a `foreach`, or beside another item it is not (R8). The sub that ends in `e0()` is right; the sub that ends in `do { (1, 2, 3) }`, `keys %e`, a match, `{ ; }` or an empty `if` is not (R9, R11, R15). Slices through the wrong kind of reference are refused; `\@$n`, `\%$n`, `*$n` and a whole copy outside `eval` are not (R1). `$x++` after `local($x)` is right; `$x--` beside a call that stores is not (R19).
- **Three areas no audit had probed are the largest new classes.** A write through a `foreach` or `@_` alias is lost when the element is `$a[$#a]` or a slice to `$#a` (R4, 30). A `foreach` alias read after the body stores to the variable is stale (R5, 24). A store to a read-only value (`$_++ for defined $x`) does not die (R3, 54).
- **Valid programs are stopped at run time.** 36 programs with an anonymous sub that copies `@_` after storing to a captured variable are stopped with "an array element read through no ARRAY reference" (`trf`, the shape of audit 7's `tj70`). 11 programs that modify a temporary (`$_ .= "!" for ($x++)`, `set(1 + 1)`) are stopped with "Modification of a read-only value attempted"; perl runs them.
- **The verifier flags none of the 436 wrong wires.** It flags 14 of the 10831 wires and none of the 14 is wrong: chalk's loader refuses all 14 by rule (L2, L11, L13, L14).
- 65 longer programs, 68 programs on files and formats, and 69 on `class`: 0 wrong.

Five short examples:

- `my @a = (1, 2, 3); $_++ for $a[$#a]; print "@a\n"` prints `1 2 3` for perl's `1 2 4`.
- `my $x = 1; for my $e ($x) { $x .= "a"; print "$e\n" }` prints `1` for perl's `1a`.
- `sub r { do { (1, 2, 3) } } print join(",", r()), "\n"` prints `3` for perl's `1,2,3`.
- `sub l { (3, 1, 2) } my @s = sort(l()); print "@s\n"` prints `2` for perl's `1 2 3`.
- `my $x = 1; $_++ for defined $x; print "alive\n"` prints `alive`; perl dies ("Modification of a read-only value attempted").

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for the audit's probes as a whole** | The gate as handed over: 12608 probes, SAME 8647, REFUSED 3890, LOUD 71, WRONG 0. `t/data/audit-probes/BASELINE.tsv` (chalk) has 12608 rows with those counts (counted here). Audit 7's probes are in it as `tt*`. | 436 new wrong answers (section 4). 47 valid programs are stopped at run time by a kind check or a read-only check (`trf`, `trb110`, `trk0428`, `trs024`). 6 wrong answers are new with the fix cycle (R14). |
| (2) Producer placement is mechanical | **MET for what reaches the constructor; NOT MET for stores and lists that never reach it** | One constructor: `_place` `lib/SoN/FromOptree.pm:934`, `_pin` `:943`, `_seat` `:987`. May-fault division: `_may_fault` `:993`. List-assign targets by storage: `_target_storage` `:25506`. Package scalars through memory: `_entry_live_value` `:16220`, `_key_lives_in_memory` `:16241`. Dynamic method: `dispatch_kind => 'dynamic_method'` `:6686`. Effect table: `B::SoN::EffectTable::on_chain` (`lib/B/SoN/EffectTable.pm:192`), asked at `FromOptree.pm:15025`, `:21692`, `:21830`. The fail-closed flag check: `%FLAG_READERS` `:7275`, `_step` `:7371`; `_boolean_index` `:7336`. The operand rule: `_refuse_unread_sv` `:27263`, `_refuse_list_stored_later` `:27362` (new, for V1), `_refuse_args_handed_on` `:27448`, `EffectTable::pushes_new_value` (`EffectTable.pm:271`), with `subst_r_target` `:247` for V6. `__CLASS__` is refused where it cannot be `ref($self)` (`FromOptree.pm:8788`). | `local $x{k};` on a `my` hash or array writes no node at all: the wire of `my %x = (k => 1); local $x{k}; print defined $x{k}` has no store between the literal and the read (R21). A write through an alias of `$a[$#a]` writes no node the later read of `@a` sees: the `join` reads the literal's constants (R4). `chomp(my $e = $@)` is an `EntryWrite` to `$@`, not a store to `$e` (R22). `printf` and `die` lists are not asked the operand rule: `die $x, c()` is `Unwind [the read of $x at the memory before the call, Call]` (R6). The list of consumers is still written by hand; audit 7 asked for it to be derived from the op table. |
| (3) Wire v2 | **MET** | My scan of the 10831 new wires (26437 graphs, `t/_tr_verify.log`): all are version 2; every `Return`, `Unwind`, `EntryWrite`, `CellWrite`, `Delete` and sub `Call` has `mem_in`; the 232 `Assign`s with no `mem_in` are records and binds the verifier allows (it reports no `record` violation); no `MemStart` or memory Phi is in a value's `inputs`. chalk `lib/`: `Phi::is_memory` is one comment (`lib/Chalk/IR/Node/Phi.pm:42`); `is_placed`, `WireUpgrade`, `MEM_MIN_INPUTS` and `memory_input` do not occur. | Caveats, not breaches. The wire has no word for context: an item of a list is stamped, and a `Call keys` among the items of a `return` list is stamped as a count (R10, R11). The wire has no word for "read-only" (R3). An `AnonSub` node does not say whether it closes over anything, and perl makes one code value for those that do not (R20). |
| (4) Checked | **MET on the three named sets** | `SoN::Verify`: `write-unreachable` (rule V3, `lib/SoN/Verify.pm:356`, `:525`), `read-unversioned` `:23`, `:702`, V12 `_alias_private` `:64`, V14 `_promoted_private` `:240`. Runs in both suites: producer `t/wire-verify-ratchet.t` (`%HELD` `:38`), chalk `t/bootstrap/ir/wire-verify.t` (must-run, the producer's `tools/gates.sh:56`). Loader: `WireInvariant` L1-L10, `WireAliases` L11 (`lib/Chalk/IR/Serialize/JSON.pm:1368`-`1372`), `WireReads` L12-L14 (`JSON.pm:1475`). 14 of the new wires break a verifier rule; none is wrong (section 3). | The verifier and the loader see none of the 436 wrong wires. Most are a wrong value or a missing store on a wire that threads memory correctly; a store with no node (R21, R4) breaks no rule because there is no node to break one. |
| (5) Verified and pushed | **MET as handed over; spot-checked** | Gate numbers are the ones given to this audit: producer suite 882 files 0 failing; chalk suite 971 files 0 failing; census ROUNDTRIP 426 DIFFERS 0 LLI_FAIL 0; corpus gate-green 222; probes SAME 8647 REFUSED 3890 LOUD 71 WRONG 0 over 12608; ratchet pass; deparser ROUNDTRIP 429. Here: `BASELINE.tsv` counted (12608 rows, WRONG 0). Section 3 lists the producer tests run here with `tr*` in place. The deparser floor 429 is `DEPARSE_MIN` in `tools/gates.sh:49`. | I did not run either full suite, the census, the corpus gate, the deparser round trip or the chalk-lib ratchet. |

## 2. Against the literature

Only real gaps are listed.

**Perl's own context propagation (`op.c`: `scalar()`, `list()`, `OPf_WANT`).** Perl decides the context of every op at compile time and writes it in the op's flags. A sub's last statement, a `return` list and a `do` block get the caller's context at run time (`G_WANT`). The producer works context out again from the shape of the tree and gets it wrong in eight classes: a `do` block or bare block as the last statement gives its last item (R9); `reverse`, `keys` and `values` among the items of a `return` list are counts (R10); `keys`, a match, `localtime` and `caller` after an early return are counts (R11); a sub call as the list of `sort` or `reverse` is one value (R12); a match in a hash literal is a truth value (R13). 77 wrong. The flag is on the op; read it, and where it says "the caller's" make the value a list or refuse.

**Aliasing (Fortran reference parameters; C++ references).** `foreach` and `@_` bind a name to a place. Audit 7's V2 was one store (`undef $x`) under one such binding. The general statement fails in both directions: a read of the alias after a store to the variable is stale (R5, 24), and a store through the alias is lost when the place is `$a[$#a]`, a slice to `$#a`, a hash in list context, or `(COND ? @a : ())` (R4, 30). The wire for R4 treats `my @a` as never written. A promoted aggregate whose element is handed out as a place is not private; that is rule V14's subject, and the verifier does not see it because the alias is an element at a computed index.

**Value categories (Clang: prvalue, xvalue, lvalue; perl: `SvREADONLY`, `SVs_PADTMP`).** Perl has three kinds of thing a `foreach` or `@_` can alias: a variable (written through), a temporary (written, then dropped), and an immortal such as the true and false of `defined`, `!`, `==` (dies). Chalk has the check and applies it to the wrong set: it dies on temporaries perl lets pass (11 LOUD) and passes immortals perl dies on (R3, 54).

**Total translation; a consumer list derived, not written.** Audit 7's recommendation 2 was to derive the set of list consumers from the op table. `return` was added by hand. `printf` and `die` take a pushmark list too and are not asked (R6). `push`'s and `foreach`'s lists are asked, and the answer for an array beside a call that grows it is to read the array late; perl flattened it before the call (R7).

**CompCert: a value-returning construct has one denotation per result.** Audit 7's V3 again, at the consumers the fix did not reach. A list assignment in a `map` list, a `foreach` list, or beside another argument is still its first target or nothing (R8); its count with `undef` among the targets is 1 (R17); `\(@a = ...)` is one array reference where perl gives one reference per element (R18).

**Braun et al.; a value per exit.** The join of exits is still a scalar Phi wherever the last statement is not a stub, a call, or one of the empty lists audit 7 found. An empty block, an `if` with an empty arm and `eval { die }` leave nothing; the Return takes what was on the walker's stack before, the value of `shift` (R15, as V4(a)). The other direction is new: chalk forwards a callee's "nothing" where the wire says one scalar (R14).

**Error semantics (Java's definite exceptions; perl's `rv2av`, `rv2hv`, `rv2gv`).** A dereference of the wrong kind dies in perl whatever is done with the result. The check sits on reads of elements and on slices. Taking a reference (`\@$n`), a glob (`*$n`), a glob slot, and a whole copy outside `eval` pass (R1, 90). The reverse also occurs: `$$n` through a `qr//` object or through undef in an lvalue context is legal perl and chalk dies (R2, 11).

**Translation validation.** As in audits 6 and 7: the verifier checks memory threading. All 436 wrong wires pass it. Only the differential run sees them.

**Testing compilers (Csmith; EMI).** This audit is mostly generated: eight generators made 9458 of the 10831 programs. They found 284 wrong; 1373 hand-written programs found 152. A generator's yield depends on its consumers and operands being new: `gen_trk` (105 operands, 16 writers through an alias) found 57, `gen_tri` (10 wrong-kind values in every dereference) found 100, the 69 hand probes of a closed class (`tre`) found 0. Perl's own freed-scalar reads and segmentation faults were 6 programs after two operand rows were removed.

## 3. Verifier and suite checks on the new probes

| check | result |
|---|---|
| `SoN::Verify` over 10831 new wires, 26437 graphs (`t/_tr_verify.log`) | 18 violations in 14 probes: `effect-floating` 6, `read-unversioned:args` 5, `alias-not-private` 3, `read-unversioned:package` 2, `version-off-chain` 1, `memory-order-disagrees` 1. Moved to `t/unverified/`. |
| of those, WRONG | **0.** Chalk's loader refused all 14 by name: L13 7 (`trf434`, `trj080`, `trj081`, `trj083`, `trj085`, `trj090`, `trn093`), L14 5 (`trc792`-`trc796`), L11 1 (`trc589`), L2 1 (`tre55`). |
| WRONG wires the verifier does not flag | **436 of 436.** By class in section 4.2. |
| structure (clause 3 scan) | 0 faults |
| second run of the 436 wrong | 436 WRONG |
| the 436 at audit 7's heads (`t/_tr_base.log`) | 430 WRONG, 6 SAME (`trd0766`, `trd0768`, `trd0769`, `trd0841`, `trd0843`, `trd0844`; all R14). |
| `SON_NO_PROMOTE=1` on the 436 wrong (`t/_tr_nopromote.log`) | 436 WRONG. No class is promotion's. |
| producer tests with `tr*` in place | 7 of 8 pass: `loop-body-is-walked-once`, `placement-one-constructor`, `wire-verify-rejects-hand-broken-wires`, `effect-table`, `effect-table-has-a-row-for-every-builtin`, `wire-list-assign-places-by-storage`, `gates-script`. `pre-scan-agrees-with-the-walk` failed on four new probes: `trq102` (`ITER $main::_ scan=1 walk=0`, `SLOTS extra=13`), `trr18` (`SLOTS extra=15`), `trr56` (`SLOTS main::place extra=18`), all the scan's safe side, and `trs015` (`ITER 2 scan=0 walk=1`: the scan missed a write to the iterator in `for my $e (1, 2) { $e++ }` inside an `eval`; B::SoN refuses the program by name). None of the four is wrong (2 SAME, 2 REFUSED). They are in `t/unverified/` now and the test was not run again (it takes 53 minutes with 23406 probes). `wire-verify-ratchet` was not run. |

## 4. New probes

10831 programs: 10813 in `probes/t/`, 18 in `probes/t/unverified/` (14 break a verifier rule, 4 the pre-scan agreement test). Each was run under perl 5.42.0 and through B::SoN, chalk T2 and `lli` by `AuditProbe::run_all`, the harness of chalk's `tools/audit-probes.pl`. Verdicts are in `t/_tr_run1.log`, the class of each wrong probe in `t/_tr_classes.tsv`. Audit 7's side files (`_run1.log`, `_classes.tsv`, `_nopromote.log`, `_verify.log`) are as they were.

Not counted, and not in `t/`: 129 of 10960 generated programs. 43 perl does not compile, 47 print an address, 33 differ by hash seed, 4 end in a signal in perl, 2 make perl warn of a freed scalar. Two operand rows (`$r = [7, 8]` beside a flattened `@$r`; `$x[0] = [9]` beside `$x[0][0]`) were taken out of the generators before the final run because perl itself reads freed scalars there.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| tra | 799 | 162 | 619 | 3 | 15 |
| trb | 852 | 591 | 235 | 6 | 20 |
| trc | 838 | 490 | 339 | 0 | 9 |
| trd | 1677 | 807 | 828 | 0 | 42 |
| tre | 69 | 50 | 18 | 1 | 0 |
| trf | 903 | 434 | 424 | 36 | 9 |
| trg | 102 | 72 | 28 | 0 | 2 |
| trh | 866 | 787 | 47 | 0 | 32 |
| tri | 1854 | 577 | 1011 | 166 | 100 |
| trj | 122 | 45 | 70 | 3 | 4 |
| trk | 1669 | 655 | 954 | 3 | 57 |
| trl | 122 | 53 | 67 | 0 | 2 |
| trm | 81 | 60 | 16 | 2 | 3 |
| trn | 128 | 98 | 28 | 1 | 1 |
| tro | 96 | 14 | 77 | 1 | 4 |
| trp | 68 | 9 | 59 | 0 | 0 |
| trq | 106 | 35 | 69 | 0 | 2 |
| trr | 65 | 51 | 14 | 0 | 0 |
| trs | 414 | 157 | 118 | 5 | 134 |
| **all** | **10831** | **5147** | **5021** | **227** | **436** |

What each group is aimed at:

- First round, at audit 7's classes one shape off (8082, 233 wrong). All but `tre`, `trg` and `trj` are generated. `tra` (V1) 16 aggregates beside a call that stores an element, each in 50 ops that take a list: `return` in eleven forms, `push`, `unshift`, `splice`, `sprintf`, `printf`, `die`, `print`, `reverse`, `sort`, `x`, anonymous arrays, slices, `goto &f`, `&f`, `map`, `grep`, `foreach`, `do`, `?:`. `trb` (V3) an assignment (list, array, hash, scalar, `substr`, `local`, `my`, op-assign, `++`) used as a value in every place a value goes. `trc` (V6) 70 ops that may hand on their operand (`s///r`, `tr///r`, `//`, `||`, `?:`, `do`, a list slice, `scalar`, `${\ }`, `eval`, an lvalue sub, `substr`, `$#x`, `delete`, `values`, `$x++`, `chomp`, `$1`, `pos`) beside a later store, in 12 consumers. `trd` (V4) 114 last statements, in three sub forms (after an early return, after `and return`, alone) and five call contexts. `tre` (V5) `__CLASS__` in methods, fields, ADJUST, signatures, closures, with one and two levels of inheritance. `trf` (V2) 66 stores to a variable (`undef`, `=`, `.=`, `++`, `s///`, `chop`, `local`, a list assignment, `@x = ()`, `delete`, `splice`) in 14 callees that were handed it. `trg` (V8) identity of code, scalar, array and glob references, of closures, `can`, `\&{"name"}`, `*f{CODE}`, `defined &f`. `trh` (V9) `++` and `--`, pre and post, of every kind of place after `local`, `my`, `undef`, `delete`, and twice in one argument list. `tri` (V7) ten wrong-kind values (a hash, array, scalar and code reference, undef, a string, a number, an object, a `qr//`) through every dereference syntax, read and written, in and out of `eval`, with and without `strict`. `trj` the neighbours of `tj70`, `tf56`, `tk45`, `tn60`, `tn117` and of the refused tail call.
- First round, new areas (2335, 69 wrong). `trk`, generated: 105 operands handed to 16 writers through an alias (`$_[0] = `, `$_[-1] = `, `$_++ for`, `map { $_ *= 2 }`, `s///` for, an anonymous sub, `\ `, `local`), with every variable printed after. `trl` special variables under `local`, `$@` after nested evals, `caller`, `wantarray`. `trm` `sort` with every kind of comparator and list. `trn` `pack`, `unpack`, `sprintf` flags and vectors, numeric strings. `tro` `overload`, `tie`, `DESTROY`, `AUTOLOAD`, `can`, `isa`. `trp` files on disk, directory handles, `BEGIN` and `END`, formats. `trq` globs, prototypes, `state`, lvalue subs, `@_`, closures. `trr` 65 longer programs.
- Second round (`trs`, 414, 134 wrong), around each first-round wrong.

### 4.1 Is each of audit 7's classes closed?

The classes' own probes are rows of chalk's gate (`tt*`, WRONG 0 as handed over). The counts below are the new neighbours.

| class | probes here | SAME | REFUSED | LOUD | WRONG | closed? |
|---|---|---|---|---|---|---|
| V1 a `return` list beside a later store | `tra` | 162 | 619 | 3 | 15 | **`return` yes, refused by name; `printf` and `die` no (R6); `push` and `foreach` of `@$r` beside a call that grows it no (R7); a `do` block as the tail and `reverse` in the list are wrong for another reason (R9, R10)** |
| V3 a list assignment as an argument | `trb` | 591 | 235 | 6 | 20 | **as an argument alone yes; with `split` or a call on the right, in `map` or `foreach`, beside another item no (R8, R17, R18)** |
| V6 `s///r` that matches nothing | `trc` rows 1-12 (144) | | | | 0 | yes; refused by name |
| V6's rule, other ops | `trc` rest (694) | | | | 9 | `?:` in a `foreach` or `map` list (R5); `$x--` (R19); a match (R13) |
| V4 a sub ending in an empty list | `trd` | 807 | 828 | 0 | 42 | **`((), ())`, `e0()`, `do { () }` yes; `keys %e`, a match, `{ ; }`, an empty `if` no (R11, R15); `my $v = e0()` is new with the fix (R14)** |
| V5 `__CLASS__` | `tre` | 50 | 18 | 1 | 0 | yes |
| V2 `undef $x` under an alias | `trf` | 434 | 424 | 36 | 9 | **`undef` yes; a `foreach` alias read after `.=`, `s///`, `tr`, `chop` no (R5); 36 valid programs stopped at run time** |
| V8 `can` and `\&name` | `trg` | 72 | 28 | 0 | 2 | **yes; an anonymous sub that closes over nothing no (R20)** |
| V9 `$x++` after `local($x)` | `trh` | 787 | 47 | 0 | 32 | **yes; `$x--` twice in one list no (R19); `local $x{k};` on a `my` hash no (R21)** |
| V7 a slice through the wrong kind | `tri` | 577 | 1011 | 166 | 100 | **slices yes, refused or stopped; `\@$n`, `*$n`, whole copies outside `eval` no (R1); legal `$$n` dies (R2)** |
| `tj70`, `tf56`, `tk45`, `tn60`, `tn117`, the tail call | `trj` | 45 | 70 | 3 | 4 | yes for each named probe's neighbours; `?:` with a call that returns nothing in one arm no (R16) |

What came through clean:

- `__CLASS__` everywhere it was tried (`tre`): a value, an invocant, a field initialiser, ADJUST, a comparison, through `SUPER::`, two levels down. One LOUD (`tre25`, a signature default).
- `s///r` with no match in all 12 consumers, with `/g`, `/i`, a pattern in a variable, on an element, a package scalar, `$$rx`.
- `tk45`'s neighbour (`sub o :lvalue { my $x } o(7) = 8`) and the `goto &$f` tail calls: refused by name.
- Files on disk, directory handles, `BEGIN`/`END` order, formats (`trp`): 0 wrong, 59 of 68 refused by name.
- The 65 longer programs (`trr`): 0 wrong, 51 SAME.
- `pack`, `unpack`, `sprintf` (`trn`): 1 wrong in 128 (`%05s`).
- Special variables under `local`, `$@`, `caller`, `wantarray` (`trl`): 2 wrong in 122.

227 LOUD:

| probes | program (short) | what chalk says |
|---|---|---|
| `trf` 36 | `my $x = 1; my $g = sub { $x = 9; my @c = @_; join ",", map { $_ // "u" } @c }; print $g->($x)` and the same with the other stores | **refused at run time: an array element read through no ARRAY reference. The program is valid.** Audit 7's `tj70` in another shape. |
| `trb110`-`trb112`, `trb706`, `trb707`, `trb804`, `trk0428`, `trk0429`, `trk0431`, `trm30`, `trs024` | `$_ .= "!" for ($x++)`; `set(1 + 1)`; `set(do { @a })`; `map { [$_, tr/a//] } qw(...)` | **Modification of a read-only value attempted. Perl runs all 11.** |
| `tri` 166, `trj102`, `trj103`, `trj105`, `trs333`-`trs335` | a dereference of the wrong kind inside `eval` | refused at run time: an array (hash) element read through no ARRAY (HASH) reference; a call of what is not a code value; a store through an undefined scalar reference. Perl dies inside the eval and goes on. 3 (`tri0705`, `tri1688`, `tri1728`) end with perl's own message (`Not an ARRAY reference`, `Not a SCALAR reference`) as a fatal error where perl goes on. |
| `trs381` | `main->can("NAME")->()` for a `use constant` | refused at run time: a call of what is not a code value |
| `tra644`, `tra648`, `tra649` | `map { @$_ } @x, "" . c()`: a string dereferenced without `strict` | refused at run time: a string as a reference (no strict) |
| `trn127` | `"$o->{n}[$i]"` with `$o->{n}` a string, no `strict` | refused at run time: an array element read through no ARRAY reference |
| `tre25` | `method m ($x = __CLASS__) { $x }` | refused at run time: a call of a signature of another arity |
| `trm70` | `sort { $a->cmp($b) }` over objects | Can't locate object method "cmp" via package "P" (the method exists; audit 5's `vk139`, audit 6's `uf16`, audit 7's `tl11`) |
| `tro57` | a tied array in a string and a `foreach` | Can't locate object method "EXISTS" via package "TA" (perl does not call it) |

### 4.2 The 28 wrong classes

| class | what | n | side | verifier flags | at audit 7's heads |
|---|---|---|---|---|---|
| R1 | A dereference of the wrong kind of value does not die: `\@$n`, `\%$n`, `\$$n`, `\&$n`, `*$n`, `*{$n}{ARRAY}`, a whole copy outside `eval`. | 90 | not traced | 0 | wrong |
| R2 | Chalk dies where perl lives: `$$n` of a `qr//` object; `f($$n)`, `defined $$n`, `\$$n` through undef. | 11 | not traced | 0 | wrong |
| R3 | A store to a read-only value does not die: `$_++ for defined $x`. | 54 | producer and chalk | 0 | wrong |
| R4 | A write through an alias is lost: `$_++ for $a[$#a]`, `set(@a[1 .. $#a])`, `map { $_ *= 2 } %h`. | 30 | producer | 0 | wrong |
| R5 | A `foreach` or `map` alias read after the body stores to the variable is stale. | 24 | producer | 0 | wrong |
| R6 | `printf` and `die` lists are not asked the operand rule. | 5 | producer | 0 | wrong |
| R7 | `push @t, @$r, c()` and `for (@$r, c())` where `c` grows the array: the new element is read. | 2 | chalk | 0 | wrong |
| R8 | A list assignment's value as a list, outside a plain argument. | 21 | producer | 0 | wrong |
| R9 | `do { (LIST) }` or a bare block as a sub's last statement returns the last item only. | 19 | producer | 0 | wrong |
| R10 | `reverse`, `keys`, `values` among the items of a returned list are in scalar context. | 11 | producer | 0 | wrong |
| R11 | After an early return, a last statement of `keys`, `values`, a match, `localtime`, `caller` is a count or one value. | 21 | producer | 0 | wrong |
| R12 | A sub call as the list of `sort` or `reverse` is one value. | 17 | producer | 0 | wrong |
| R13 | A match with captures in a hash literal, a list assignment or a `sort` list is a truth value. | 9 | producer | 0 | wrong |
| R14 | A sub ending in `my $v = e0()` or `scalar(e0())` returns nothing for one value. | 22 | chalk | 0 | 16 wrong, **6 right** |
| R15 | A sub ending in an empty block, an empty `if` or `eval { die }` returns one value for none. | 18 | producer | 0 | wrong |
| R16 | `COND ? "n" : $f->()` as the last statement, the call returning nothing: one value for none. | 4 | producer | 0 | wrong |
| R17 | The count of a list assignment with `undef` among its targets is 1. | 3 | producer | 0 | wrong |
| R18 | `\(@a = (7, 8))` is one ARRAY reference; perl gives a SCALAR reference per element. | 4 | producer | 0 | wrong |
| R19 | A post-decrement's value is read late: `g($x--, c())`, `f($x[0]--, $x[0]--)`, `f(++$$r, ++$$r)`. | 16 | producer | 0 | wrong |
| R20 | An anonymous sub that closes over nothing is one code value in perl; chalk makes one per evaluation. | 8 | chalk | 0 | wrong |
| R21 | `local $x{k};` with no value on a `my` hash or array element does nothing. | 23 | producer | 0 | wrong |
| R22 | `chomp(my $e = $@)`, `chomp(my $e = $g)`: the copy is not chomped. | 5 | producer | 0 | wrong |
| R23 | `scalar(P::w())` where `w` ends in `caller()` is 3 for `main`. | 2 | not traced | 0 | wrong |
| R24 | `%05s` is padded with spaces; perl pads with zeros. | 3 | chalk | 0 | wrong |
| R25 | `use overload '+' => "add"` (a method name, not a code reference) is not called. | 3 | not traced | 0 | wrong |
| R26 | A tied scalar's FETCH runs once for several reads; `$h{a}++` on a tied hash stores the wrong value. | 5 | not traced | 0 | wrong |
| R27 | `defined &$n` and `defined &{"nope"}` are true for a sub that does not exist; `can("NAME")` of a constant is false. | 3 | not traced | 0 | wrong |
| R28 | `my @c = @_; @_ = ();` empties `@c` too. | 3 | producer | 0 | wrong |
| **all** | | **436** | | **0** | 430 wrong, 6 right |

"Side" is where the wire first goes wrong. I read the wire of one probe per class marked producer or chalk. "chalk" means the wire says what perl does and chalk's output does not; I did not trace chalk's lowering. With `SON_NO_PROMOTE=1` every one of the 436 is wrong.

### 4.3 R1 and R2: the wrong kind of value (101)

```perl
use strict; my $n = {a => 1}; my $v = eval { my $c = \@$n; 1 }; print defined $v ? "v" : "died", "\n";   # perl died, chalk v
use strict; my $n = 5; my @c = @$n; print "alive\n";                                                      # perl dies, chalk alive
use strict; my $n = undef; sub f { } my $v = eval { f($$n); 1 }; print defined $v ? "v" : "died", "\n";   # perl v, chalk died
```

Audit 7's V7 (slices) is refused by name or stopped at run time now. The check is on what reads an element. What only makes a reference or a glob passes. By shape, with the values that pass: `*$n` 14, `*{$n}{ARRAY}` 13, `\%$n` 12, `\$$n` 9, `\&$n` 9, `\@$n` 8, `f(@$n{"a"})` 5, `my @c = @$n` and `$n->@*` outside `eval` 6 (`$n` a number, undef, a code reference), `sprintf "%s", %$n` 3, `my %c = %$n` 4, eight more shapes once each, mostly with `$n` a `qr//` object.

R2 is the other direction. `$$n` of a `qr//` object is legal (8 probes: read, stored, in a string, `defined`). Through undef, `f($$n)`, `\$$n` and `defined $$n` are legal: the first two make the reference (perl prints `SCALAR` after), the third is false.

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| t/tri1079 | R1 | `use strict; sub f { } my $n = 5; my @c = @$n; print "alive ", ...` | dies | `alive plain` |
| t/tri1204 | R1 | `use strict; sub f { } my $n = 5; my $c = \%$n; print "alive ", ...` | dies | `alive plain` |
| t/trj023 | R1 | `use strict; my $n = [1]; my $v = eval { my $c = sprintf "%s", %$n; 1 }; print defined $v ? "v" : "died", "\n";` | `died` | `v` |
| t/tri0808 | R2 | `use strict; sub f { } my $n = undef; my $v = eval { f($$n); 1 }; print defined $v ? "v" : "died", " ", ref($n) \|\| ...` | `v SCALAR` | `died undef` |
| t/tri1609 | R2 | `use strict; sub f { } my $n = qr/x/; my $v = eval { my $c = $$n; 1 }; ...` | `v Regexp` | `died Regexp` |

### 4.4 R3, R4, R5, R28: aliases (111)

**R3 (54). Read-only values.**

```perl
my $x = 1; $_++ for defined $x; print "alive\n";      # perl dies, chalk alive
my $x = 1; for (!$x) { $_ = 5 } print "alive\n";      # perl dies, chalk alive
```

`defined`, `exists`, `!`, `!!`, `==`, `<`, `eq` and `wantarray` push perl's immortal true or false. A `foreach`, a `map` or a callee that writes `$_[0]` then writes a read-only scalar and perl dies. The wire is `Assign [Subscript [ArrayLiteral [Defined]]]`, a store to a list of a value; nothing says read-only. Chalk has a read-only check and it fires on the wrong set (the 11 LOUD above).

**R4 (30). A write through an alias that is lost.**

```perl
my @a = (1, 2, 3); $_++ for $a[$#a]; print "@a\n";                                   # perl 1 2 4, chalk 1 2 3
my @a = (1, 2, 3); sub set { $_[0] = 9 } set(@a[1 .. $#a]); print "@a\n";            # perl 1 9 3, chalk 1 2 3
my %h = (a => 1); my @m = map { $_ *= 2 } %h; print "$h{a}\n";                       # perl 2, chalk 1
```

`$a[2]` and `$a[-1]` in the same place are refused by name. With the index computed from the array (`$#a`, `@a - 1`, `scalar(@a) - 1`, `$#a - 1`) the wire's later `join` reads the constants of `my @a = (1, 2, 3)`: the array is promoted and the store through the alias is not a store to it. The same for a slice to `$#a`, for `%h` in a `map` or `grep` that writes `$_` (values are aliased), for `(COND ? @a : ())`, and for `for (($x += 1) *= 2)`.

**R5 (24). A read of an alias after a store to the variable.**

```perl
my $x = 1; for my $e ($x) { $x .= "a"; print "$e\n" }                # perl 1a, chalk 1
my %x = (k => 1); for my $e ($x{k}) { $x{k}++; print "$e\n" }        # perl 2, chalk 1
```

The wire's loop reads `Subscript [ArrayLiteral [Constant 1]]`: the list is a copy. Audit 7's V2 is this with `undef $x` in a callee; that one is refused now. In a `foreach` body: `.=`, `=`, `++`, `s///`, `tr`, `chop` on a scalar, a hash element, an array element. Also where the store is in a called sub and the list is `(COND ? $x : "d")` (`trc196`).

**R28 (3).** `sub f { my @c = @_; @_ = (9); "@c|@_" }` prints `9|9` for `1 2|9`. The wire binds `@c` to the `ArgsSource` node and then assigns to that node.

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| t/trs001 | R3 | `my $x = 1; $_++ for defined $x; print "alive\n";` | dies | `alive` |
| t/trs003 | R3 | `my $x = 1; for (!$x) { $_ = 5 } print "alive\n";` | dies | `alive` |
| t/trs043 | R4 | `my @a = (1, 2, 3); $_++ for $a[$#a]; print "@a\n";` | `1 2 4` | `1 2 3` |
| t/trs056 | R4 | `my @a = (1, 2, 3); s/3/X/ for $a[$#a]; print "@a\n";` | `1 2 X` | `1 2 3` |
| t/trs095 | R5 | `my $x = 1; for my $e ($x) { $x .= "a"; print "$e\n" }` | `1a` | `1` |
| t/trs113 | R5 | `my %x = (k => 1); for my $e ($x{k}) { $x{k}++; print "$e\n" }` | `2` | `1` |
| t/trs386 | R28 | `sub f { my @c = @_; @_ = (9); "@c\|@_" } print f(1, 2), "\n";` | `1 2\|9` | `9\|9` |

### 4.5 R6, R7, R8, R17, R18, R19: lists read later (51)

**R6 (5).** `eval { die $x, c(), "\n" }` and `printf("%s-%s\n", $x[1], c())` where `c` stores: the wire reads the scalar at the memory before the call. `print`, `push` and `return` with the same operands are right; `sprintf` is refused by name.

**R7 (2).** `push @t, @$r, c()` where `c` does `push @$r, 9`: chalk `1 2 9 c`, perl `1 2 c`. The wire flattens `@$r` before the call, which is what perl does; chalk reads it after. The same in a `foreach` list.

**R8 (21).** Audit 7's V3 at the consumers its fix did not reach.

```perl
my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = ($y, $x), $x)), "\n";   # perl 5,5,1,5  chalk 5,5,5,5
my $x = 1; my $y = 5; sub f { join(",", @_) } print f((($y, $x) = split(/,/, "7,8"))), "\n";  # perl 7,8      chalk ,
my %h = (k => 1); my @m = map { $_ . "m" } (%h = (k => 7)); print "@m\n";                     # perl km 7m    chalk km
```

In the second the call's arguments are the two targets as places and the answer is empty; with `($y, $x)` on the right it is right. Not traced further.

**R17 (3).** `my $n = () = (($x, undef, $y) = (7, 8, 9))` is 1 for 3. **R18 (4).** `\(@a = (7, 8))` is `Ref [ArrayLiteral]`, one ARRAY reference; perl's `\(@a)` is a reference to each element. `\(substr($x, 0, 1) = "z")` is SCALAR for LVALUE.

**R19 (16).** A post-decrement's value.

```perl
my $x = 1; sub c { $x = 9; "c" } sub g { join(",", @_) } print g($x--, c()), "\n";        # perl 1,c   chalk 9,c
my @x; sub f { join ",", map { $_ // "u" } @_ } print f($x[2]--, $x[2]--), "\n";           # perl u,-1  chalk -2,-2
```

The wire hands the call the read of `$x` itself (`PadAccess mem_in=` before the store), not a copy, and chalk passes a read of a variable by alias. `$x++` in the same places is refused or right; audit 7's V9 fix covers `++`. Also `f(++$$r, ++$$r)` (`1,2` for `2,2`: perl's pre-increment hands on the variable).

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| t/tra419 | R6 | `my $x = 1; sub c { $x = 9; "c" } eval { die $x, c(), "\n" }; print $@;` | `9c` | `1c` |
| t/trs148 | R6 | `my @x = (1, 2); sub c { $x[1] = 9; "c" } printf("%s-%s\n", $x[1], c());` | `9-c` | `2-c` |
| t/tra464 | R7 | `my $r = [1, 2]; sub c { push @$r, 9; "c" } my @t; push @t, @$r, c(); print "@t\n";` | `1 2 c` | `1 2 9 c` |
| t/trs206 | R8 | `my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = ($y, $x), $x)), "\n";` | `5,5,1,5` | `5,5,5,5` |
| t/trs221 | R8 | `my $x = 1; my $y = 5; for my $e (($y, $x) = split(/,/, "7,8")) { print "$e," } print "\n";` | `7,8,` | `,,` |
| t/trs222 | R17 | `my $x = 1; my $y = 5; my $n = () = (($x, undef, $y) = (7, 8, 9)); print "$n\n";` | `3` | `1` |
| t/trs229 | R18 | `my @a = (1, 2); my $rf = \(@a = (7, 8)); print ref($rf), "\n";` | `SCALAR` | `ARRAY` |
| t/trs235 | R19 | `my $x = 1; sub c { $x = 9; "c" } sub g { join(",", @_) } print g($x--, c()), "\n";` | `1,c` | `9,c` |
| t/trh583 | R19 | `my @x; sub f { join ",", map { $_ // "u" } @_ } print f($x[2]--, $x[2]--), "\n";` | `u,-1` | `-2,-2` |

### 4.6 R9 to R16: what a sub returns (121)

```perl
sub r { do { (1, 2, 3) } } print join(",", r()), "\n";                                             # R9   perl 1,2,3  chalk 3
my @x = (1, 2); sub r { return (0, reverse @x) } print join(",", r()), "\n";                       # R10  perl 0,2,1  chalk 0,21
my %e; sub r { my $x = shift; return "t" if $x; keys %e } my @a = r(0); print scalar(@a), "\n";    # R11  perl 0      chalk 1
sub l { (3, 1, 2) } my @s = sort { $a <=> $b } l(); print "@s\n";                                  # R12  perl 1 2 3  chalk 2
my $x = "a"; my %t = (v => $x =~ /(a)/); print $t{v}, "\n";                                        # R13  perl a      chalk 1
sub c1 { my $v = e0() } sub e0 { () } my @a = c1(); print scalar(@a), "\n";                        # R14  perl 1      chalk 0
sub c1 { my $x = shift; if ($x) { } } my @a = c1(0); my @b = c1(1); print scalar(@a), scalar(@b), "\n";   # R15  perl 10  chalk 11
sub t { my ($f, $x) = @_; $x ? "n" : $f->() } my @a = t(sub { () }, 0); print scalar(@a), "\n";    # R16  perl 0      chalk 1
```

**R9 (19).** The wire of `r` is `Return [the last item]`. With `do { 1; (@x, 3) }`, a bare block `{ (1, three()) }`, in an anonymous sub. `sub r { (1, 2, 3) }` is right.

**R10 (11).** In the wire the `Call reverse` (or `keys`, `values`) inside the `ArrayLiteral` of the returned list is stamped as a scalar. Alone (`return reverse @x`) it is right. With or without the word `return`, first or last in the list.

**R11 (21).** The join of the exits is `Phi ["t"-side, Call keys]`, one value. `keys %e` of an empty hash gives 1 item for 0; a match with two captures 1 for 2; `localtime(0)` 1 for 9; `caller` 1 for 3; `(reverse e0())` 1 for 0. Audit 7's V4(b) with ops for the call.

**R12 (17).** `sort(l())`, `sort { } l()`, `sort { } &l`, `reverse l()`, `reverse sort { } l()`, with a method or a code reference for `l`: one item, the callee's last. `my @t = l(); sort @t` is refused by name.

**R13 (9).** `RegexMatch` in a `HashLiteral` or beside another item is stamped Boolean. `my ($p) = $x =~ /(a)/` alone is right.

**R14 (22).** The wire of `c1` is `Return [Call e0 want=scalar]`: one value. Chalk returns none. 16 are wrong at audit 7's heads too (a sub with one way out); the 6 with an early return were right there. With `my $v = e0(); $v`, `my $v; $v = e0()`, `our $g = e0()`, `scalar(e0())`; with `e2` returning two, 2 items for 1.

**R15 (18).** `{ ; }`, `if ($x) { }`, `unless ($x) { }`, `eval { die "x\n" }` as the last statement. The wire's Return takes the value of `shift`, what was on the walker's stack (audit 7's V4(a) shape).

**R16 (4).** `COND ? "n" : $f->()` and `$x ? t($x - 1) : ()` as the last statement: `Phi ["n", Call]`, one value. With `return "n" if $x; $f->()` the sub is refused by name (the fix). A `?:` with the call in one arm is not asked.

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| t/trs128 | R9 | `sub r { do { (1, 2, 3) } } print join(",", r()), "\n";` | `1,2,3` | `3` |
| t/trs143 | R9 | `sub three { 3 } sub r { { (1, three()) } } print join(",", r()), "\n";` | `1,3` | `3` |
| t/trs175 | R10 | `my @x = (1, 2); sub r { return (0, reverse @x) } print join(",", r()), "\n";` | `0,2,1` | `0,21` |
| t/trs179 | R10 | `my %x = (k => 1); sub r { return (keys %x, 0) } print join(",", r()), "\n";` | `k,0` | `1,0` |
| t/trs184 | R11 | `my %e; sub r { my $x = shift; return "t" if $x; keys %e } my @a = r(0); print scalar(@a), "\n";` | `0` | `1` |
| t/trs198 | R11 | `sub r { my $x = shift; return "t" if $x; localtime(0) } my @a = r(0); print scalar(@a), "\n";` | `9` | `1` |
| t/trm34 | R12 | `sub l { (3, 1, 2) } my @s = sort(l()); print "@s\n";` | `1 2 3` | `2` |
| t/trs270 | R12 | `sub l { (3, 1, 2) } my @s = reverse l(); print "@s\n";` | `2 1 3` | `2` |
| t/trs248 | R13 | `my $x = "a"; my %t = (v => $x =~ /(a)/); print $t{v}, "\n";` | `a` | `1` |
| t/trs280 | R14 | `sub c1 { my $v = e0() } sub e0 { () } my @a = c1(); print scalar(@a), "\n";` | `1` | `0` |
| t/trd0766 | R14 | `... sub c1 { my $x = shift; return "t" if $x; my $v = e0() } my @a = c1(0); print scalar(@a), ...` (right at audit 7's heads) | `1:u` | `0:` |
| t/trs303 | R15 | `sub c1 { my $x = shift; if ($x) { } } my @a = c1(0); my @b = c1(1); print scalar(@a), scalar(@b), "\n";` | `10` | `11` |
| t/trs338 | R16 | `sub t { my ($f, $x) = @_; $x ? "n" : $f->() } my @a = t(sub { () }, 0); print scalar(@a), "\n";` | `0` | `1` |

### 4.7 R20 to R27: single areas (52)

**R20 (8).** `sub mk { sub { 1 } } print mk() == mk() ? "same" : "diff"` is `diff` for `same`. Perl makes one code value for an anonymous sub that closes over nothing. Audit 7's V8 (`can`) is right now. In a `map`, a `push` in a loop, a sub called twice; as a hash key.

**R21 (23).** `local $x{k};` with no value on a `my` hash or array.

```perl
my %x = (k => 1); local $x{k}; print "<", ($x{k}++ // "u"), ">\n";   # perl <0>, chalk <1>
use strict; my @a; local $a[5]; print scalar(@a), "\n";               # perl 6, chalk 0
```

The wire has no node for the `local`. `local $x{k} = 5` on a `my` hash is right; `local $x{k}` on a package hash is refused by name.

**R22 (5).** `chomp(my $e = $@)`: the wire is `Chomp [the read of $@]` and `EntryWrite [$@, the chomped value]`; `$e` is the unchomped read. Also from `our $g`. `my $e = $@; chomp $e` is right.

**R23 (2).** `scalar(P::w())` where `w` ends in `caller()`: 3 for `main`. **R24 (3).** `%05s`: spaces for zeros. **R25 (3).** `use overload '+' => "add"`, a method name: chalk prints a number made from an address, or `V=HASH(0x...)` for `'""' => "str"`. **R26 (5).** A tied scalar read three times in a loop calls FETCH once; `$h{a}++` on a tied hash. **R27 (3).** `defined &$n` and `defined &{"nope"}` are true; `__PACKAGE__->can("NAME")` for a `use constant` is false.

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| t/trg019 | R20 | `sub mk { sub { 1 } } print mk() == mk() ? "same" : "diff", "\n";` | `same` | `diff` |
| t/trh855 | R21 | `my %x = (k => 1); local $x{k}; print "<", ($x{k}++ // "u"), ">\n";` | `<0>` | `<1>` |
| t/tri1812 | R21 | `use strict; my @a; local $a[5]; print scalar(@a), "\n";` | `6` | `0` |
| t/trs352 | R22 | `eval { die "ab\n" }; chomp(my $e = $@); print "<$e>\n";` | `<ab>` | `<ab` newline `>` |
| t/trl099 | R23 | `package P; sub w { caller() } package main; print scalar(P::w()), "\n";` | `main` | `3` |
| t/trn037 | R24 | `printf "%5s\|%-5s\|%05s\n", "abcdefg", "x", "y";` | `abcdefg\|x    \|0000y` | `abcdefg\|x    \|    y` |
| t/trs374 | R25 | `package V; use overload '+' => "add"; sub add { "V::add" } sub new { bless {}, shift } package main; print V->new + 1, "\n";` | `V::add` | a number made from an address |
| t/tro63 | R26 | `package Cnt; sub TIESCALAR { my $v = 0; bless \$v, shift } sub FETCH { ++${$_[0]} } package main; tie my $c, "Cnt"; for (1 .. 3) { my $v = $c } print $c, "\n";` | `4` | `1` |
| t/trq025 | R27 | `my $n = "nope"; { no strict "refs"; print defined &$n ? "d" : "u", defined ${$n} ? "d" : "u", "\n" }` | `uu` | `du` |

## 5. Recommendations, ranked

1. **Context from the op's flags (R9, R10, R11, R12, R13: 77 wrong).** Read `OPf_WANT` on each item. Where it is list, the item is a list. Where the op has no flag of its own (a sub's last statement, a `return` list, a `do` block's last statement) the context is the caller's: make the value a list, or refuse. One rule in place of the per-shape fixes of U5 and V4.
2. **R1: put the kind check on the dereference, not on its reader (90).** `rv2av`, `rv2hv`, `rv2sv`, `rv2cv`, `rv2gv` each die on the wrong kind whatever takes the result. R2 (11) is the same table read the other way: `rv2sv` of a `qr//` object is legal, and of undef under `OPf_MOD` or as an argument it makes the reference.
3. **R3 and the 11 LOUD: one definition of read-only (54 + 11).** The immortals (`defined`, `!`, comparisons, `exists`, `wantarray`) are read-only; a temporary is not. Refuse a `foreach`, `map` or aliasing call over an op that pushes an immortal when the body may write.
4. **R4 and R5: a place handed to an alias is not private (54).** A `foreach` or `map` over a variable, or a call with it, when the body or callee stores: the promoted copy must not be used on either side. `$a[$#a]` and `@a[1 .. $#a]` are places of `@a`. Refuse where the element cannot be named.
5. **R21: `local` with no value on a lexical aggregate's element needs a node (23).** Or a refusal by name.
6. **R14 (chalk): a `Return` of a `Call want=scalar` is one value (22, 6 of them new with the fix).** The "no value" of a callee passes only through a call in the caller's context.
7. **R15, R16: the Return takes only what the last statement pushed (22).** Audit 7's recommendation 3, for the statements that push nothing and for `?:`.
8. **R8, R17, R18: a list assignment used as a list is refused at every consumer (28).** It is refused in a plain list and as a lone argument already; ask at `map`, `foreach`, `\( )`, and where it has neighbours.
9. **R19: a post-decrement's value is a copy (16).** As the V9 fix did for `++`.
10. **R6: ask the operand rule at `printf` and `die` (5).** Better, at every op with a pushmark, by a test over the op table. Asked for in audit 7.
11. **The 36 `trf` programs: the kind check must not stop a right program.** `my @c = @_` in an anonymous sub after a store to a captured variable. Audit 7's `tj70` was fixed for its own shape.
12. Small ones: R20 one code value per non-closure `AnonSub` (8); R22 `chomp(my $e = ...)` stores to `$e` (5); R28 `my @c = @_` copies (3); R24 `%05s` (3); R7 flatten before the call (2); R23, R25, R26, R27 (13).
13. Still open: a generator in the gate. This audit's eight are in `docs/research/son-ir-audit-2026-11-19/tools/tr/` with the filter that drops what perl does not answer one way; none runs in a gate. From audits 4 and 5: sources as memory slices on the wire; boxes for elements.

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, nor the chalk-lib ratchet. The gate numbers in section 1 are the ones handed to this audit. The gated probe sweep was not re-run.
- Chalk's lowering was not traced for any class. "Side: chalk" means only that the wire of one probe says what perl does.
- Root causes were confirmed by reading one probe's wire per class. No class was traced op by op, and no producer code was read for the new classes; the line numbers in section 1 were located by name, not re-read.
- R1, R2, R23, R25, R26 and R27 were not traced to a side.
- The classes are regular expressions over the program text (`classify.pl`), checked by eye on five probes per class. A probe may sit in a neighbouring class.
- The 36 stopped `trf` programs and the 166 `tri` LOUD were grouped by chalk's message, not read one by one.
- The generators' operand tables were written by hand. A class outside their rows is not found. `gen_trk` has 105 operands and 16 writers; closures over loop variables, `local` on special variables and string `eval` are not among them.
- Formats, files and `tie` were probed with 60 to 100 hand-written programs each, and most are refused by name. That says little about what happens when they are lowered.
- Perl's answer was checked under six hash seeds, not under different perls or locales.
- Whether a class is older than audit 7 rests on one run at audit 7's heads. Nothing older was run.
- `wire-verify-ratchet` was not run with the new probes in place; the `SoN::Verify` pass of section 3 ran the same verifier over the same wires, but not under the ratchet's fixed hash seed. `pre-scan-agrees-with-the-walk` was not run again after its four probes were moved.
- The skill `i-have-adhd` named in `CLAUDE.local.md` cannot be loaded by a model in this session and was not.
