# Seventh final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-04)

Producer worktree `au7-p`, branch `audit7`, c61722d6. Chalk worktree `au7-c`, detached at 0281d9e7. No code was changed. The commit is this file, the probes in `docs/research/son-ir-audit-2026-11-19/probes/t/`, one README line and one memory note. It follows the six final audits; read `2026-11-30-memory-model-final-audit-6.md` first.

## Verdict

**The gates hold and audit 6's twenty classes are closed as probed. The goal's first sentence still does not hold: 2310 new probes found 117 silent wrong answers in nine classes. The first round is the best any audit has measured: 9 wrong in 2000.**

- Audit 6's 259 wrong probes are rows in chalk's gate now. The gate is WRONG 0 with promotion on and off. That is the gate run handed to this audit; I did not re-run the sweep.
- 2310 new one-line probes: SAME 1389, REFUSED 785, LOUD 19, WRONG 117 (5.1%). All 117 were run twice and reproduced. Each was run under perl with three hash seeds and gave one answer.
- First round, 2000 probes: 9 wrong (0.5%). Audit 6's first round was 4.4%. Second round, 310 probes written around each first-round wrong: 108 wrong.
- **"Fail closed, then lower" worked.** 1156 generated operand probes (70 operand expressions, one thrown out whole; 17 consumers none of which audit 6 used) found 3 wrong; audit 6's generator found 118 in 1258. 445 of the 1156 are refused by name.
- **Six of the nine classes are a sixth-audit fix one shape short.** The operand rule is not asked of a `return` list (V1, 19) and passes a list assignment's targets as its first target (V3, 5). The sub ending in `()` is right; the sub ending in `((), ())` or in a call that returns nothing is not (V4, 18). `s///r` is evaluated where it stands, but an `s///r` that matches nothing hands on its target (V6, 26). A slice through the wrong kind of reference does not die (V7, 9). After `local($x)` in an argument list a plain read is right; `$x++` is undef for perl's 0 (V9, 2).
- **Three are new.** `undef $x` in an anonymous sub called with `$x` (V2, 21, chalk). `__CLASS__` in an inherited method is the parent's name (V5, 7). A code reference from `can` is not equal to `\&name` (V8, 10, chalk).
- **Seven areas no audit had probed gave 1 wrong in 404 probes**: number formats and arithmetic, regex features, string builtins and heredocs, loops and labels, nested data, subs and closures, errors and in-memory I/O. The one wrong is V8 (`tl31`).
- **The verifier flags none of the 117 wrong wires.** It flags 10 of the 2310 wires and none of the 10 is wrong: chalk's loader refuses 9 by rule (L2, L12, L13, L14) and the tenth is refused for an XS sub.

Five short examples:

- `my $r = [1, 2]; sub c { $r->[1] = 9; "c" } sub r { return (@$r, c()) } print join(",", r()), "\n"` prints `1,2,c` for perl's `1,9,c`.
- `my $x = 1; my $g = sub { undef $x; $_[0] // "u" }; print $g->($x), "\n"` prints `1` for perl's `u`.
- `sub c1 { my $x = shift; return "t" if $x; e0() } sub e0 { () } my @a = c1(0); print scalar(@a), "\n"` prints `1` for perl's `0`.
- `my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/z/b/r), c()); print "@l\n"` prints `a c` for perl's `9 c`.
- `sub f1 { 1 } print main->can("f1") == \&f1 ? "same" : "diff", "\n"` prints `diff` for perl's `same`.

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for the audit's probes as a whole** | The gate as handed over: 10309 probes, SAME 7252, REFUSED 2995, LOUD 62, WRONG 0; SAME lost 0; promotion off WRONG 0. `t/data/audit-probes/BASELINE.tsv` (chalk) has 10309 rows with those counts (counted here). Audit 6's probes are in it (2307 as `uu*`). | 117 new wrong answers (section 4). One LOUD probe is an invalid module, not a named refusal (`t/tf56`). One valid program is stopped at run time by the kind check added for U18 (`t/tj70`). |
| (2) Producer placement is mechanical | **MET for what reaches the constructor; NOT MET for two lists that never reach the operand rule** | One constructor: `_place` `lib/SoN/FromOptree.pm:934`, `_pin` `:943`, `_seat` `:987`. May-fault division: `_may_fault` `:993`. List-assign targets by storage: `_target_storage` `:25392`. Package scalars through memory: `_entry_live_value` `:16106`, `_key_lives_in_memory` `:16127`. Dynamic method: `dispatch_kind => 'dynamic_method'` `:6598`. Effect table: `B::SoN::EffectTable::on_chain` (`lib/B/SoN/EffectTable.pm:192`), asked at `FromOptree.pm:14911`, `:21578`. The fail-closed flag check: `%FLAG_READERS` `:7187`, `_step` `:7283`; `_boolean_index` `:7248`. The operand rule: `_refuse_unread_sv` `:27148`, `_refuse_args_handed_on` `:27329`, `EffectTable::pushes_new_value` (`EffectTable.pm:261`). The chained comparison has a handler and a refusal now (`FromOptree.pm:3451`). The stores of U3, U4, U9 and U20 all get a node or a refusal (section 4, `tb`: 0 wrong in 101). | A `return` list is not asked the operand rule: `return (@$r, c())` is `ArrayLiteral [PostfixDeref at the memory before the call, Call]` and nothing refuses (V1). A list assignment as an argument is passed as its first target three times: `f($x, (($x, $y) = ($y, $x)))` is `Call [$x, $x, $x]` (V3). `subst` is in `%NEW_VALUE` (`EffectTable.pm:258`) whatever its flags; with `/r` and no match perl pushes the target (V6). `__CLASS__` is a constant, the stash of the method's CV (`FromOptree.pm:8698`) (V5). |
| (3) Wire v2 | **MET** | My scan of the 2310 new wires (4014 graphs, `t/_verify.log`): all are version 2; every `Return`, `Unwind`, `EntryWrite`, `CellWrite`, `Delete` and sub `Call` has `mem_in`; of the 100 `Assign`s with no `mem_in`, 99 are the records and binds the verifier allows and one it flags (`tp05`, which the loader refuses, L12); no `MemStart` or memory Phi is in a value's `inputs`. chalk `lib/`: `Phi::is_memory` is one comment (`lib/Chalk/IR/Node/Phi.pm:42`); `is_placed`, `WireUpgrade`, `MEM_MIN_INPUTS` and `memory_input` do not occur. Chalk reads `default_when` now (`lib/Chalk/Target/LLVM/Builder/Calls.pm:1390`). | Caveats, not breaches. A `Slice` carries no `strict` and is on no control chain where its `PostfixDeref` twin is pinned (V7). A `RegexSubst flags=r` cannot say "my value is my target when nothing matched" (V6). |
| (4) Checked | **MET on the three named sets** | `SoN::Verify`: `write-unreachable` (rule V3, `lib/SoN/Verify.pm:356`, `:525`), `read-unversioned` `:23`, `:702`, V12 `_alias_private` `:64`, V14 `_promoted_private` `:240`. Runs in both suites: producer `t/wire-verify-ratchet.t` (`%HELD` `:38`, empty), chalk `t/bootstrap/ir/wire-verify.t` (must-run, the producer's `tools/gates.sh:56`). Loader: `WireInvariant` L1-L10, `WireAliases` L11 (`lib/Chalk/IR/Serialize/JSON.pm:1368`-`1372`), `WireReads` L12-L14 (`JSON.pm:1475`, `lib/Chalk/IR/Serialize/WireReads.pm:114`). 10 of the new wires break a verifier rule; none is wrong (section 3). U17's own shape is SAME with promotion on and off (`tp01`, `tp02`, `tp04`). | The verifier and the loader see none of the 117 wrong wires. Three classes are a right wire lowered wrong (V2, V7 in part, V8). Six are a wrong value on a wire that threads memory correctly. |
| (5) Verified and pushed | **MET as handed over; spot-checked** | Gate numbers are the ones given to this audit: producer suite 872 files 0 failing; chalk suite 968 files 0 failing; census ROUNDTRIP 426 DIFFERS 0 LLI_FAIL 0; corpus gate-green 222; probes SAME 7252 REFUSED 2995 LOUD 62 WRONG 0; ratchet pass held 0; deparser ROUNDTRIP 429. Here: `BASELINE.tsv` counted (10309 rows, WRONG 0). Section 3 lists the producer tests run here with `t/` in place. The deparser floor 429 is `DEPARSE_MIN` in `tools/gates.sh:49`. | I did not run either full suite, the census, the corpus gate, the deparser round trip or the chalk-lib ratchet. |

## 2. Against the literature

Only real gaps are listed.

**Clang's lvalue-to-rvalue conversion; one rule at every consumer.** Audit 6 asked for one table of what each op hands on, asked in both directions. The table exists and its default is the refusal. It is asked at a call's arguments, a list assignment's right side, a `map`, a `foreach`, a `join`. It is not asked at a `return`. Perl copies a returned list when the sub leaves, after every item has run, so `return (@$r, c())` returns what `c()` stored. The wire reads the array before the call (V1). The rule is a property of "a list of items evaluated left to right and read later"; every op that takes such a list must ask it, and the set of those ops should be derived from the op table (every op with a pushmark), not listed by hand.

**CompCert: a value-returning construct has one denotation per result.** A list assignment in list context returns its left side as lvalues. The wire's call takes one node three times for `($x, ($x, $y) = ...)`: the `Assign targets=2` has one value, its first target, and the walker pushed it for every item the assignment returns (V3). A node that stands for N stack items needs N projections or a refusal.

**Total translation, again.** `subst` has a row in `%NEW_VALUE`. The row is true for `s///` (it pushes a count) and for `s///r` when something matched (a new string). With `/r` and no match `pp_subst` pushes the target itself. A table keyed by op name cannot say that; the key has to include the flag, or the row has to be "hands on" (V6). The same shape as audit 6's "a table row is not a meaning", one level finer: a row is not a meaning for every flag.

**Braun et al.; a value per exit.** Audit 6's U5 fix made the Return carry `valueless` per exit. It is set where the last statement is the op `()` (a `stub`). `((), ())`, `do { () }`, and a call in tail position that returns the empty list are not stubs. Their value at the join is a scalar Phi of `"t"` and one undef (V4). The count of a returned list is a run-time property of the last statement; a join of a scalar exit and a list exit has to be a list Phi (as the list-context effect arm already is) or a refusal.

**Late binding (Smalltalk, CLOS: `self` is the receiver's class).** `__CLASS__` is perl's one late-bound class name: the class of the instance, not of the method's stash. The producer folds it to the stash name with a comment that says "for every call" (`FromOptree.pm:8693`). It is `ref($self)` (V5).

**Object identity (HHVM, V8 closures: one function object per declaration).** `\&f` taken twice is one reference in perl, and `can` returns that same reference. Chalk builds a code value at each site. `==`, `eq`, and a hash keyed by the reference all see two (V8). Unregistering a callback by identity is real code (`@$h = grep { $_ != $cb } @$h`).

**Aliasing at a call (Fortran reference parameters; the callee's store through another name).** `$g->($x)` passes `$x` by alias. The wire says so (`CellRead place=true`), and for every store but one chalk reads the argument after the store. `undef $x` is the one: the anonymous sub's `$_[0]` still holds 1 (V2). A named sub with the same body is right. Not traced.

**Translation validation.** As in audit 6: the verifier is a memory-threading checker and all 117 wrong wires thread memory correctly. Only the differential run sees them.

**Testing compilers (Csmith; EMI).** The generator did its job differently this time: 1156 probes, 3 wrong, and each of the 3 opened a class the second round widened (V1: 19, V2: 21, V3: 5). A generator in the gate would now mostly hold ground. Finding new classes took a new consumer (`return`), a new store (`undef`), a new operand (a list assignment). Perl's own freed-scalar reads were 9 of the generated programs this time (one operand, `$x[0][0]` beside `$x[0] = [9]`; 4 of them a segmentation fault in perl).

## 3. Verifier and suite checks on the new probes

| check | result |
|---|---|
| `SoN::Verify` over 2310 new wires, 4014 graphs (`t/_verify.log`) | 14 violations in 10 probes: `read-unversioned:through-ref` 6, `effect-floating` 2, `read-unversioned:my-in-memory` 1, `read-unversioned:variable` 1, `read-unversioned:package` 1, `record` 1, `version-off-chain` 1, `memory-order-disagrees` 1. Moved to `t/unverified/`. |
| of those, WRONG | **0.** Chalk's loader refused 9 by name: L13 6 (`te0111`, `te0774`, `te0808`, `te0985`, `te1148`, `tp12`), L12 1 (`tp05`), L2 1 (`td35`), L14 1 (`tf85`). `tl26` (List::Util `pairs`) is refused for an XS sub. |
| WRONG wires the verifier does not flag | **117 of 117.** By class in section 4.2. |
| structure (clause 3 scan) | 0 faults |
| `SON_NO_PROMOTE=1` on the 117 wrong (`t/_nopromote.log`) | 115 WRONG, 2 REFUSED (`tn26`, `tn28`, both V1). No class is promotion's. |
| producer tests with `t/` in place | 8 of 9 pass: `loop-body-is-walked-once`, `placement-one-constructor`, `wire-verify-rejects-hand-broken-wires`, `effect-table`, `effect-table-has-a-row-for-every-builtin`, `wire-list-assign-places-by-storage`, `gates-script`, `wire-verify-ratchet`. `pre-scan-agrees-with-the-walk` failed on one new probe, `tk15` (`SLOTS main::apply_n missed=- extra=3`, the scan's safe side); it is in `t/unverified/` now with the 10 that break a verifier rule, and the test was not run again |

## 4. New probes

2310 programs: 2300 in `probes/t/`, 10 in `probes/t/unverified/` (they break a verifier rule). Each was run under perl 5.42.0 and through B::SoN, chalk T2 and `lli` by `AuditProbe::run_all`, the harness of chalk's `tools/audit-probes.pl`. Verdicts are in `t/_run1.log`, the class of each wrong probe in `t/_classes.tsv`. The log shows a run of spaces as one.

Not counted, and not in `t/`: 17 programs perl does not compile, 16 that print an address or differ by hash seed, and 9 generated programs in which perl itself reads a freed scalar (4 end in a segmentation fault in perl). One of the 17 deserves a line: `tk45` has `o(7) = o(8) if 0`, perl stops at compile time ("Can't modify non-lvalue subroutine call"), and B::SoN still wrote a wire that chalk ran to the end. The harness compares with a perl that printed nothing, so this is not a wrong answer of a perl program; it is a wire for a program that does not exist.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| ta | 55 | 38 | 15 | 2 | 0 |
| tb | 101 | 85 | 16 | 0 | 0 |
| tc | 99 | 78 | 20 | 0 | 1 |
| td | 67 | 43 | 22 | 1 | 1 |
| te | 1156 | 708 | 445 | 0 | 3 |
| tf | 102 | 71 | 22 | 7 | 2 |
| tg | 66 | 62 | 4 | 0 | 0 |
| th | 65 | 36 | 29 | 0 | 0 |
| ti | 63 | 45 | 18 | 0 | 0 |
| tj | 62 | 36 | 23 | 3 | 0 |
| tk | 60 | 23 | 37 | 0 | 0 |
| tl | 35 | 13 | 19 | 2 | 1 |
| tm | 53 | 29 | 24 | 0 | 0 |
| tn | 207 | 62 | 62 | 4 | 79 |
| to | 83 | 30 | 25 | 0 | 28 |
| tp | 16 | 11 | 4 | 0 | 1 |
| tq | 20 | 19 | 0 | 0 | 1 |
| **all** | **2310** | **1389** | **785** | **19** | **117** |

What each group is aimed at:

- First round, at audit 6's classes one shape over (1596, 8 wrong). `ta` signature defaults `//=` and `||=` in subs, methods, `class` methods, anonymous subs, with defaults that count, die or read other parameters; chained comparisons of two to four links, in conditions, `map`, `grep`, loops. `tb` a `my` aggregate under a modifier; an array or hash assigned in an arm, a block, a loop, a sub, an eval; repeats; `join` beside a `do` that stores; a `/g` match as a statement in every kind of loop. `tc` a sub that can return early and ends in an empty list spelled twelve ways; a foreach over an outer `my` left by `last`, `next LABEL`, `die`, `return`; the count of a list assignment from a match, a split, a call, a hash. `td` ADJUST blocks, field initialisers, class-scope lexicals, `defer`, inheritance. `te` the operand rule by machine: 68 operand expressions, each in 17 consumers audit 6 did not use (an anonymous array, a hash literal, `my ($p, $q) =`, `push`, a list slice, a code reference call, a method call, a `return` list, `sprintf`, `reverse`, a concatenation, a foreach list, `"@{[ ]}"`, `\( )`, a method or a code reference that stores, `grep`). `tf` `s///r` and other string builtins beside a call that stores; reads through the wrong kind of reference; NaN and infinity; `pos`. `tp` `local($x)` in an argument list beside a store, a `++`, a call that stores; on elements; with promotion on and off.
- First round, new areas (404, 1 wrong). `tg` number literals, stringification, overflow at 2**63 and 2**64, `%` and `**` and shifts with negatives, numeric strings, string increment, `sprintf` conversions, precedence, `sort` orders. `th` regex quantifiers, lazy matches, lookaround, `\b`, classes, named captures, backreferences, `/x /i /s /m`, `@-` and `@+`, case escapes, `tr` with ranges and flags, `split` edge cases, `substr` with four arguments and as an lvalue, `index`, `reverse`, `chomp`, interpolation, heredocs. `ti` C-style `for`, `do`-`while`, labels three deep, `redo`, bare blocks as loops, `unless`-`elsif`, a `?:` as an lvalue, short circuits, scopes, `local`, closures made in loops. `tj` negative indices, `$#a`, `splice`, slices of every kind, `delete` and `exists`, autovivification, sorts by key and by several keys, set operations, trees, linked lists, graphs. `tk` context (`wantarray`, a list or an array or a slice returned to a scalar), recursion, closures, `@_` aliasing, prototypes, signatures, iterators, dispatch tables, a recursive-descent parser. `tl` packages, `@ISA`, `SUPER::`, `can`, `isa`, AUTOLOAD, accessors made by glob assignment, `use constant`, fluent chains. `tm` `eval` and `die` with strings and objects, `$SIG{__WARN__}`, `END`, `exit`, file handles on strings, `<DATA>`, `$/`, `sprintf` with an index, `local` on aggregates.
- Second round (310, 108 wrong), around each first-round wrong. `tn` a `return` list beside a later store; `undef` of an aliased scalar; a list assignment as an argument; a sub ending in an empty list that is not `()`; `__CLASS__`; `s///r` that matches nothing; slices through the wrong kind of reference; reference equality. `to` more of `undef`, the list assignment, the empty list and `can`, and 18 longer programs (anagrams, run lengths, roman numerals, a word wrap, n-queens, Dijkstra, a stack machine, a serialiser, edit distance, a knapsack). `tq` `++` and `--` of an undef scalar, element and package scalar, alone and after `local`.

### 4.1 Is each of audit 6's classes closed?

| class | probes here | SAME | REFUSED | LOUD | WRONG | closed? |
|---|---|---|---|---|---|---|
| U1 signature `//=`, `\|\|=` | `ta01`-`ta30` | 17 | 11 | 2 | 0 | yes; lowered |
| U2 chained comparison | `ta31`-`ta55` | 21 | 4 | 0 | 0 | yes; lowered |
| U3 `my @e = LIST if COND` | `tb01`-`tb12` | 9 | 3 | 0 | 0 | yes |
| U4 an array assigned in an arm | `tb13`-`tb68` | 50 | 6 | 0 | 0 | yes |
| U20 `join` beside a `do` that stores | `tb69`-`tb75` | 6 | 1 | 0 | 0 | yes |
| U9 `pos` | `tb76`-`tb101`, `tf80`-`tf102` | 40 | 9 | 0 | 0 | yes |
| U5 a sub ending in `()` | `tc01`-`tc45` | 36 | 8 | 0 | 1 | **`()` yes; other empty lists no (V4)** |
| U7 foreach over an outer `my` | `tc46`-`tc72` | 22 | 5 | 0 | 0 | yes |
| U8 count of a list assignment | `tc73`-`tc99` | 20 | 7 | 0 | 0 | yes |
| U6 ADJUST and class-scope lexicals | `td01`-`td67` | 43 | 22 | 1 | 1 | yes; the wrong one is `__CLASS__` (V5) |
| U10, U12-U16 the operand rule | `te` | 708 | 445 | 0 | 3 | **as probed by audit 6 yes; a `return` list, a list assignment, `undef` no (V1, V3, V2)** |
| U17 a promoted read after `local($x)` | `tp01`-`tp16` | 11 | 4 | 0 | 1 | **a plain read yes; `$x++` no (V9)** |
| U11 `s///r` beside a store | `tf01`-`tf36` | 35 | 0 | 0 | 1 | **a match yes; no match no (V6)** |
| U18 the wrong kind of reference | `tf37`-`tf69` | 6 | 19 | 7 | 1 | **whole and element reads yes; slices no (V7)** |
| U19 NaN `<=>` | `tf70`-`tf79` | 10 | 0 | 0 | 0 | yes |

What came through clean:

- Every signature default (`ta01`-`ta30`): right in subs, anonymous subs and package methods, with defaults that count calls, read an earlier parameter, build a reference. In a `class` method a `//=` default is a run-time refusal (`ta17`, `ta18`, LOUD).
- Every chained comparison tried (`ta31`-`ta55`), with a call in the middle run once.
- Every store audit 6 found with no node: 0 wrong in 101 (`tb`).
- A foreach over an outer `my` on every way out; the count of a list assignment from a match, a split, a call, a hash, an empty list.
- ADJUST blocks, field initialisers that count, class-scope lexicals, `defer`: 0 wrong but `__CLASS__`.
- Numbers (`tg`, 66 probes, 62 SAME): literals, overflow into floats at both ends, `%` and `**` with negative and fractional operands, shifts past 63, numeric strings, magic increment, 9 `printf` lines, precedence.
- Regexes and strings (`th`, 65 probes, 36 SAME, 29 refused by name): nothing wrong in quantifiers, lookaround, named captures, `@-`/`@+`, `tr`, `split`, `substr`, heredocs.
- Loops, labels, scopes, `local`, closures in loops (`ti`); nested data, slices, sorts (`tj`); context, recursion, closures, iterators, a parser (`tk`); errors, `END`, `exit`, in-memory handles, `<DATA>` (`tm`): 0 wrong in 238.
- The 18 longer programs (`to66`-`to83`): 0 wrong.

19 LOUD:

| probe | program (short) | what chalk says |
|---|---|---|
| t/ta17, t/ta18 | a `class` method with a `//=` or `\|\|=` default, called three ways | refused at run time: a call of a signature of another arity |
| t/td40 | `field $x = __CLASS__->dflt` | Can't locate object method "dflt" via package "P" (the sub exists) |
| t/tl11 | `sort { $a->cmp($b) }` over objects | Can't locate object method "cmp" via package "Cmp" (the method exists; audit 5's `vk139`, audit 6's `uf16`) |
| t/tl18 | `$o->$cr("b")` with `$cr` from `can` | a method named at run time by other than a plain name: stopped |
| t/tf46 | `eval { $n->() }` with `$n` an array reference | refused at run time: a call of what is not a code value |
| t/tf56 | `eval { join ",", %$n }` with `$n` an array reference | **`lli` rejects the module** ("Instruction does not dominate all uses"), not a named refusal |
| t/tf59, t/tf60, t/tf65, t/tf66, t/tf68, t/tn188, t/tn189, t/tn191, t/tn192 | a `delete`, a `pop`, a `map` or a truth test of `%$aref`, an element read in a callee, a slice in a `grep`, `map`, foreach or call, all through the wrong kind of reference, inside `eval` | refused at run time: an element read through no HASH (ARRAY) reference. perl dies inside the eval and goes on. |
| t/tj23, **t/tj70** | `my %h = (a => 1, b => 2); my %inv = reverse %h; ... $inv{$_}` | **refused at run time: a hash element read through no HASH reference. The program is valid**; `%inv` is a hash. The U18 kind check stops a right program. |
| t/tj34 | `push @p, [...], $i += 2 while ...; "$p[1][0]"` (the second item pushed is a number, read as a symbolic reference; no strict) | refused at run time: an array element read through no ARRAY reference |

### 4.2 The nine wrong classes

| class | what | n | side | verifier flags | with `SON_NO_PROMOTE=1` |
|---|---|---|---|---|---|
| V1 | A `return` list (or a sub's last list): an array, a hash or `@$r` beside a later item that stores one of its elements is read before the store. | 19 | producer | 0 | wrong (2 refused) |
| V2 | `undef $x` in an anonymous sub (or a `map` block) that was handed `$x`: `$_[0]` keeps the old value. | 21 | chalk | 0 | wrong |
| V3 | A list assignment as a call's argument is its first target, once per item. | 5 | producer | 0 | wrong |
| V4 | A sub that can return early and ends in an empty list not spelled `()` returns one undef; a list with an empty item returns one too many. | 18 | producer | 0 | wrong |
| V5 | `__CLASS__` in a method a subclass inherits is the parent's name. | 7 | producer | 0 | wrong |
| V6 | `s///r` that matches nothing hands on its target; chalk reads a copy. | 26 | producer | 0 | wrong |
| V7 | A slice through the wrong kind of reference (`@$href[0]`, `@$aref{a}`) does not die. | 9 | not traced | 0 | wrong |
| V8 | A code reference from `can` is not equal to `\&name`, nor to a second `can`. | 10 | chalk | 0 | wrong |
| V9 | After `local($x)` in an argument list, `$x++` is undef for 0. | 2 | producer | 0 | wrong |
| **all** | | **117** | | **0** | 115 wrong, 2 refused |

"Side" is where the wire first goes wrong. I read the wire of one probe per class. "chalk" means the wire says what perl does and chalk's output does not; I did not trace chalk's lowering.

### 4.3 V1 and V3: two lists the operand rule does not see (24)

**V1 (19). A `return` list.**

```perl
my $r = [1, 2]; sub c { $r->[1] = 9; "c" } sub r { return (@$r, c()) } print join(",", r()), "\n";   # perl 1,9,c  chalk 1,2,c
our @x = (1, 2); sub c { $x[1] = 9; "c" } sub r { return (@x, c()) } print join(",", r()), "\n";     # perl 1,9,c  chalk 1,2,c
```

The wire of `r` in the first: `PostfixDeref [$r] mem_in=1`, `Call c mem_in=3`, `ArrayLiteral [PostfixDeref, Call]`, `Return`. The array is flattened at the memory before the call. Perl puts the element scalars on the stack and copies them when the sub leaves. In the first round this was the only wrong of the 68 probes in the `return` consumer: a scalar, an element, a slice, a named `my` array at file level and a hash beside the same call are refused by name or right. The second round shows it is wider than `@$r`: a package array (`tn33`), a `my` array or hash of the sub handed to the call by reference (`tn29`, `tn30`), `@{$h{l}}`, `@{$o->{l}}`, `@{$x[0]}`, with or without the word `return`, in an anonymous sub and a method, and with an inline store (`return (@$r, $r->[0] = 9)`). A `my @t = (@$r, c()); return @t` is refused (`tn19`), and so are `[@$r, c()]` and `reverse(@$r)` beside the call; `map { $_ } @$r` beside it is right.

| probe | program | perl | chalk |
|---|---|---|---|
| t/tn01 | `my $r = [1, 2]; sub c { $r->[1] = 9; "c" } sub r { return (@$r, c()) } print join(",", r()), "\n";` | `1,9,c` | `1,2,c` |
| t/tn07 | `my $r = [1, 2]; sub r { return (@$r, ($r->[0] = 9)) } my @l = r(); print "@l\n";` | `9 2 9` | `1 2 9` |
| t/tn30 | `sub r { my %h = (a => 1); return (%h, c(\%h)) } sub c { $_[0]{a} = 9; "c" } print join(",", r()), "\n";` | `a,9,c` | `a,1,c` |
| t/tn33 | `our @x = (1, 2); sub c { $x[1] = 9; "c" } sub r { return (@x, c()) } print join(",", r()), "\n";` | `1,9,c` | `1,2,c` |
| t/tn35 | `my $r = [1, 2]; sub c { $r->[1] = 9; "c" } sub r { return (@$r, c(), @$r) } print join(",", r()), "\n";` | `1,9,c,1,9` | `1,2,c,1,9` |

**V3 (5). A list assignment as an argument.**

```perl
my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = ($y, $x))), "\n";   # perl 5,5,1  chalk 5,5,5
```

The wire's call is `Call [2, 2, 2]`, node 2 being `PadAccess $x place=true`. The assignment returns `$x` and `$y`; the wire passes `$x` for both, and for the argument before it. With three targets the third is right and the middle one is not (`to27`). In a plain list (`my @l = ($x, (($x, $y) = ($y, $x)))`) the same expression is refused by name ("a list item perl hands on as an SV (aassign)"). `f((($x, $y) = ($y, $x)))` alone, and with new values on the right, is right.

| probe | program | perl | chalk |
|---|---|---|---|
| t/tn62 | `my $x = 1; my $y = 5; sub f { join(",", @_) } print f($x, (($x, $y) = ($y, $x))), "\n";` | `5,5,1` | `5,5,5` |
| t/tn68 | `my $x = 1; my $y = 5; my $f = sub { join(",", @_) }; print $f->($y, (($x, $y) = ($y, $x))), "\n";` | `1,5,1` | `1,1,1` |
| t/to27 | `my ($x, $y, $z) = (1, 2, 3); sub f { join(",", @_) } print f($z, (($x, $y, $z) = ($z, $x, $y))), "\n";` | `2,3,1,2` | `2,2,1,2` |

### 4.4 V4: the empty list that is not `()` (18)

```perl
sub c1 { my $x = shift; return "t" if $x; ((), ()) } my @a = c1(0); print scalar(@a), "\n";          # perl 0, chalk 1
sub c1 { my $x = shift; return "t" if $x; e0() } sub e0 { () } my @a = c1(0); print scalar(@a), "\n";   # perl 0, chalk 1
sub c1 { my $x = shift; $x and return "t"; ((), "a", ()) } my @a = c1(0); print scalar(@a), "@a\n";     # perl "1a", chalk "20 a"
```

Audit 6's U5 with `()` is right in all 45 shapes tried (`tc01`-`tc45`, but `tc36`). Three faults are left.

(a) A list of empty lists. The wire of the first: `Return [Phi ["t"... , ArrayLiteral [the shift]]]`. The `((), ())` left nothing on the walker's stack and the Return took what was there before: the value of `shift`. `(), ()`, `(((), ()))`, three of them, after `if`, `and`, a block: 9 probes.

(b) A call, a `do` block or an `eval` block in tail position that returns nothing. The wire of the second: `Phi ["t"-side undef, Call e0]` stamped `Maybe[Str]`, one value. `e0`'s own Return is `valueless=true`; the caller's join forgets it. Also `return e0()`, from a loop (`to52`: 3 for 1). 5 probes. A sub with one way out that ends in the same call is right.

(c) A list with an empty item beside a real one: `((), undef)` is 2 items for 1, `("a", ())` 2 for 1, `((), "a", ())` is `0 a` (the `shift` again). 4 probes.

`grep`, `map`, `sort`, `@_`, `split`, a match, `keys`, `@{$_[0]}`, a slice out of range and `my @e; @e` in the same position are right or refused by name.

| probe | program | perl | chalk |
|---|---|---|---|
| t/tn85 | `sub c1 { my $x = shift; return "t" if $x; ((), ()) } my @a = c1(0); print scalar(@a), "\n";` | `0` | `1` |
| t/tn105 | `sub c1 { my $x = shift; return "t" if $x; e0() } sub e0 { () } my @a = c1(0); print scalar(@a), "\n";` | `0` | `1` |
| t/tn108 | `sub c1 { my $x = shift; return "t" if $x; ((), undef) } my @a = c1(0); print scalar(@a), "\n";` | `1` | `2` |
| t/to48 | `sub c1 { my $x = shift; $x and return "t"; ((), "a", ()) } my @a = c1(0); print scalar(@a), "@a\n";` | `1a` | `20 a` |
| t/to52 | `sub c1 { for my $i (@_) { return $i if $i > 2 } e0() } sub e0 { () } my @a = (c1(1), c1(3), c1()); print scalar(@a), "\n";` | `1` | `3` |

### 4.5 V6: `s///r` that matches nothing (26)

```perl
my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/z/b/r), c()); print "@l\n";   # perl "9 c", chalk "a c"
my $x = "a"; sub inc { $_[0] .= "!" } inc($x =~ s/z/y/r); print "$x\n";            # perl a!, chalk a
```

When `s///r` finds nothing, perl pushes the target itself, not a copy. A later store to the target is seen, and a callee that writes `$_[0]` writes the caller's variable. The wire is `RegexSubst flags=r` on the chain before the call, a value made there. `subst` is in `%NEW_VALUE` (`lib/B/SoN/EffectTable.pm:258`) for every flag, so the operand rule passes it. Audit 6's U11 (a match, then a store) is right in all 35 shapes tried. No match: in a list, a call's arguments, a callee that stores or writes `$_[0]`, a `map`, a `join`, a foreach, a hash literal, an anonymous array, `print`'s list; with `/g`, `/e`, `/i`, a capture; on an element, a package scalar, `$$r`, `$_`. `tr///r` is right (it copies). `my $y = $x =~ s/z/b/r; $x = 9` is right.

| probe | program | perl | chalk |
|---|---|---|---|
| t/tf19 | `my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/z/b/r), c()); print "@l\n";` | `9 c` | `a c` |
| t/tn128 | `my $x = "a"; sub g { $x = 9; "@_" } print g($x =~ s/z/b/r), "\n";` | `9` | `a` |
| t/tn130 | `my $x = "a"; for my $e ($x =~ s/z/b/r) { $x = 9; print "$e\n" }` | `9` | `a` |
| t/tn141 | `my $x = "a"; my @l = (($x =~ s/z/b/ir), ($x .= "q")); print "@l\n";` | `aq aq` | `a aq` |
| t/tn158 | `my $x = "a"; sub inc { $_[0] .= "!" } inc($x =~ s/z/y/r); print "$x\n";` | `a!` | `a` |

### 4.6 V5: `__CLASS__` (7)

```perl
use v5.38; use experimental 'class'; class P { method m { __CLASS__ } } class Q :isa(P) { } say P->new->m, Q->new->m;   # perl PQ, chalk PP
```

The wire of `P::m` is `Return [Constant "P"]`. `lib/SoN/FromOptree.pm:8698` takes the name from the method's stash; the comment above it says `__CLASS__` in class T is "T" for every call. It is the class of the instance. Wrong as a value, as a method's invocant (`__CLASS__->name`), in a field initialiser, in ADJUST, in a comparison, through `SUPER::`. `ref($self)` and `builtin::blessed($self)` in the same place are right. `__CLASS__->new` is refused.

| probe | program | perl | chalk |
|---|---|---|---|
| t/td39 | `use v5.38; use experimental 'class'; class P { method m { __CLASS__ } } class Q :isa(P) { } say P->new->m, Q->new->m;` | `PQ` | `PP` |
| t/tn116 | `... class P { method m { __CLASS__->name } sub name { "p" } } class Q :isa(P) { sub name { "q" } } say P->new->m, Q->new->m;` | `pq` | `pp` |
| t/tn120 | `... class P { method m { __CLASS__ eq "Q" ? "sub" : "base" } } class Q :isa(P) { } say P->new->m, Q->new->m;` | `basesub` | `basebase` |
| t/tn124 | `... class P { method who { __CLASS__ . ":" . ref($self) } } class Q :isa(P) { method who { "Q>" . $self->SUPER::who() } } say P->new->who, " ", Q->new->who;` | `P:P Q>Q:Q` | `P:P Q>P:Q` |

### 4.7 V2, V7, V8, V9 (42)

**V2 (21). `undef` of a scalar that is also an argument.**

```perl
my $x = 1; my $g = sub { undef $x; $_[0] // "u" }; print $g->($x), "\n";   # perl u, chalk 1
my $x = 1; my @l = map { undef $x; $_ // "u" } $x; print "@l\n";           # perl u, chalk 1
```

The wire is right: the call's argument is `CellRead place=true`, and the anonymous sub is `Assign [$x, undef]` then `Subscript [ArgsSource, 0] mem_in=` the assignment. Chalk prints the value from before. With `$x = undef` in the same sub the answer is right (`tn43`), and with a named sub too (`tn41`). Wrong with `undef $x` or `undef($x)`: read as `$_[0]`, `@_`, `shift`, `my ($a) = @_`; called as `$g->()`, `&$g()`, through a hash, in place; under a condition; for a string and a reference; in a `map` block over `$x`. A foreach over `$x` with `undef $x` in the body is refused. With a signature (`sub ($a) { undef $x; $a }`), in a method, and where the `undef` is in a sub the anonymous sub calls, the answer is right.

**V7 (9). Slices through the wrong kind of reference.**

```perl
use strict; my $n = {a => 1}; my $v = eval { my @c = @$n[0, 1]; 1 }; print defined $v ? "v" : "died", "\n";   # perl died, chalk v
```

Audit 6's U18 reads (`%$aref`, `$href->[0]`, `keys`, `exists`, `scalar(@$href)`) are refused by name before running, or stopped at run time (LOUD), or right. An array slice of a hash reference and a hash slice of an array reference go through: `@$n[0]`, `@$n[0, 1]`, `@{$n}[0]`, `$n->@[0]`, `@$n{"a"}`, `$n->@{a}`, in a string, a list assignment, a `join`. The wire's `Slice [0, HashLiteral] kind=array` carries no `strict` and is on no control chain; the `PostfixDeref` of U18 carries both. Not traced further. A slice in a `grep`, a `map`, a foreach or a call's arguments is a run-time refusal (4 LOUD).

**V8 (10). Code reference identity.**

```perl
sub f1 { 1 } print main->can("f1") == \&f1 ? "same" : "diff", main->can("f1") == main->can("f1") ? "same" : "diff", "\n";   # perl samesame, chalk diffdiff
```

The wire is right: `NumEq [Call can, Coerce(CodeRef to Num) [Ref [Constant code main::f1]]]`. Chalk gives each `can` its own value. `\&f1 == \&f1`, two copies of one `sub { }`, references to scalars, arrays, hashes and elements, objects, and `refaddr` are right or refused (`tn193`, `tn196`-`tn207`: 11 SAME, 2 refused). Wrong wherever one side comes from `can`: `==`, `eq`, as a hash key (2 keys for 1), in a `grep` by identity, through inheritance (`Q->can("m") == P->can("m")`).

**V9 (2). `$x++` after `local($x)`.**

```perl
our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x++), "$x\n";   # perl "1,01", chalk "1,u1"
```

Perl's post-increment of an undef scalar returns 0. The wire's second argument is the read itself, `EntryDef $x mem_in=` the `local`, stamped `Int`; its value is undef. Audit 6's U17 shape (`f(local($x), $x = 9)`) is right with promotion on and off, and so are a call that stores, an element, a hash element, `--` (perl returns undef there), `.=`, `+=` and `++$x` in the same place. `$x++` of an undef scalar anywhere else is right (`tq01`-`tq16`). Wrong with `SON_NO_PROMOTE=1` too: this is not promotion.

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| t/to01 | V2 | `my $x = 1; my $g = sub { undef $x; $_[0] // "u" }; print $g->($x), "\n";` | `u` | `1` |
| t/tn53 | V2 | `my $x = 1; my $y = 2; my $g = sub { undef $x; undef $y; join ",", map { $_ // "u" } @_ }; print $g->($x, $y, 3), "\n";` | `u,u,3` | `1,2,3` |
| t/tn60 | V2 | `my $x = 1; my @l = map { undef $x; $_ // "u" } $x; print "@l\n";` | `u` | `1` |
| t/to14 | V2 | `my $x = 1; my $g = sub { undef $x if $_[1]; $_[0] // "u" }; print $g->($x, 0), $g->($x, 1), "\n";` | `1u` | `11` |
| t/tf62 | V7 | `use strict; my $n = {a => 1}; my $v = eval { my $c = "@$n[0]"; 1 }; print defined $v ? "v" : "died", "\n";` | `died` | `v` |
| t/tn163 | V7 | `use strict; my $n = [1]; my $v = eval { my @c = @$n{"a"}; 1 }; print defined $v ? "v" : "died", "\n";` | `died` | `v` |
| t/tn190 | V7 | `use strict; my $n = {a => 1}; my $v = eval { my $c = join ",", @$n[0]; 1 }; print defined $v ? "v" : "died", "\n";` | `died` | `v` |
| t/tn194 | V8 | `sub f1 { 1 } print main->can("f1") == \&f1 ? "same" : "diff", main->can("f1") == main->can("f1") ? "same" : "diff", "\n";` | `samesame` | `diffdiff` |
| t/to60 | V8 | `package P; sub m { 1 } package Q; our @ISA = "P"; package main; print Q->can("m") == P->can("m") ? "same" : "diff", Q->can("m") == \&P::m ? "same" : "diff", "\n";` | `samesame` | `diffdiff` |
| t/to62 | V8 | `sub f1 { 1 } my %seen; $seen{\&f1}++; $seen{main->can("f1")}++; $seen{\&f1}++; print scalar(keys %seen), "\n";` | `1` | `2` |
| t/tq06 | V9 | `our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x++), "$x\n";` | `1,01` | `1,u1` |
| t/tp06 | V9 | `our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x++, $x), "$x\n";` | `1,0,11` | `1,u,11` |

## 5. Recommendations, ranked

1. **V6: `subst` with `/r` is "hands on".** Key the `%NEW_VALUE` row by the flag, or take `subst` out when `PMf_NONDESTRUCT` is set. The operand rule then refuses it by name. 26 wrong, one line.
2. **V1: ask the operand rule at `return` and at a sub's last list.** Better, derive the list of consumers from the op table (every op that takes a pushmark list) and test that each asks. 19 wrong.
3. **V4: the join of a scalar exit and a list exit.** (a) and (c): a list op whose items left fewer values than it has kids must not take what was below its mark; compare the stack depth with the pushmark's, as "pop only what the arm pushed" does for arms. (b): a tail call's `valueless` must reach the caller's Phi, or the join is refused. 18 wrong.
4. **V2 (chalk): `undef $x` is a store to `$x`.** Whatever makes `$x = undef` right in an anonymous sub should cover `undef $x`. 21 wrong.
5. **V8 (chalk): one code value per sub.** `can` returns the value `\&name` is. 10 wrong.
6. **V7: a `Slice` through a reference is pinned and carries `strict`, as `PostfixDeref` does; chalk checks the kind.** 9 wrong.
7. **V5: `__CLASS__` is `ref($self)`**, or a refusal where the class has a subclass. 7 wrong.
8. **V3: a list assignment used as a list of values has one value per target**, or is refused as it is in a plain list. 5 wrong.
9. **V9: a post-increment's value is a number.** Coerce the old read (undef is 0) where the wire takes the read itself. 2 wrong.
10. **`tj70`: the U18 kind check stops `my %inv = reverse %h; $inv{$k}`.** A right program must not be stopped; find what the check reads there. `tf56` should be a named refusal, not a module `lli` rejects.
11. **`tk45`: no wire for a program perl does not compile.** B::SoN should write nothing when perl reports compilation errors.
12. Still open from audit 6: a generator in the gate (it would now hold ground: 3 wrong in 1156). From audits 4 and 5: sources as memory slices on the wire; boxes for elements.

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, nor the chalk-lib ratchet. The gate numbers in section 1 are the ones handed to this audit. The gated probe sweep was not re-run.
- Chalk's lowering was not traced for any class. "Side: chalk" means only that the wire of one probe says what perl does.
- Root causes were confirmed by reading one probe's wire per class and the code at the lines given. No class was traced op by op. Where the walk skips the operand rule for a `return` list (V1) was not found in the code; the claim rests on the wire.
- V7 was not traced to a side. V2 was not traced in chalk.
- Whether V4, V5, V7 and V8 are older than the sixth audit's fixes was not checked against an older producer or chalk. V5 and V8 are very likely older (no audit probed them).
- Audit 6's own 259 wrong probes were not re-run here; their closure rests on the handed-over gate (WRONG 0) and on the new variants in section 4.1.
- The new areas were probed with 60 to 70 hand-written programs each. That is thin. Formats, `tie`, `overload`, `local` on special variables beyond `$, $\ $" $/ $_`, `sprintf` vectors, `pack`/`unpack`, sockets, files on disk, `sort` stability under equal keys and `wantarray` in `sort` blocks were not probed.
- The 9 programs thrown out because perl reads a freed scalar were judged from perl's own exit (4 segmentation faults) and, for the other 5, from sharing the operand that faults.
- `pre-scan-agrees-with-the-walk` was run before `tp` and `tq` (36 probes) were written and not again after `tk15` was moved. The one loop among the 36 (`tp14`) agrees when the instrument is run on it by hand.
- The skill `i-have-adhd` named in `CLAUDE.local.md` cannot be loaded by a model in this session and was not.
