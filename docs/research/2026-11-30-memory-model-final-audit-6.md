# Sixth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-11-30)

Producer worktree `au6-p`, branch `audit6`, 33a20eb2. Chalk worktree `au6-c`, detached at 11fc88db. No code was changed. The commit is this file, the probes in `docs/research/son-ir-audit-2026-11-19/probes/u/`, one README line and one memory note. It follows the five final audits; read `2026-11-27-memory-model-final-audit-5.md` first.

## Verdict

**The gates hold and audit 5's eighteen classes are closed as probed. The goal's first sentence still does not hold: 2337 new probes found 259 silent wrong answers in twenty classes.**

- Audit 5's 301 wrong probes are rows in chalk's gate now. The gate is WRONG 0 with promotion on and off. That is the gate run handed to this audit; I did not re-run the sweep.
- 2337 new one-line probes: SAME 1269, REFUSED 790, LOUD 19, WRONG 259 (11.1%). All 259 were run twice and reproduced. Each was run under perl with three hash seeds and gave one answer.
- First round, 1380 probes: 61 wrong (4.4%). Second rounds, 957 probes written around each first-round wrong: 198 wrong.
- **The fail-closed flag table has the hole the brief named, and a wider one beside it.** Two ops have a row in the op map and no meaning: `cmpchain_and` and `cmpchain_dup`. `1 < $x < 3` is lowered as `1 < 3` (U2, 10). A signature default `$x //= 5` (`OPpARG_IF_UNDEF`, `OPpARG_IF_FALSE`) is on the wire as `default_when` and chalk ignores it (U1, 17).
- **Three stores get no node and no GAP.** `my @e = (7, 8) if $c` has no assignment on the wire (U3, 29; perl documents a `my` under a modifier as undefined, see 4.3). `my @e; @e = (7, 8) if $f` prints `2` (U4, 3). `$s =~ /a/g;` as a statement in a loop is a floating match: `pos` is never set (U9, 15).
- **Four of the fifth audit's fixes are one shape short again.** The sub ending in `()` returns undef where an earlier statement can return (U5, 14). The operand rule passes `scalar(@$x)` as `$x` itself, passes `?:` and `$$r` as values to a call, and does not look at `//`, `do`, `reverse`, `sort` or `grep` items in a `map` list (U10, U12, U13, U14: 66). The ADJUST fix refuses a dropped block; a kept block that writes an outer `my` is lost, because the program graph reads that `my` as a constant (U6, 13). A promoted `local($x)` argument is read before the store beside it, and V14 passes it (U17, 2).
- The other 90 are in places no earlier audit probed: a foreach over an outer `my` left by `last` (U7), the count of a list assignment from a match (U8), `s///r` beside a call that stores its target (U11), a hash's values in a call's list (U15), an element named by its index after the array moves (U16), a dereference of the wrong kind of reference (U18), `<=>` with NaN (U19), a `join` whose list is dropped (U20).
- **The verifier flags none of the 259 wrong wires.** It does flag 26 of the 2337 wires, and chalk's loader now refuses all 26 (L2, L4, L5, L13, L14). In audit 5 the loader let ten wrong wires through. That gap is closed.

Five short examples:

- `my $f = 1; my @e; @e = (7, 8) if $f; print "@e\n"` prints `2` for perl's `7 8`.
- `use v5.38; my $x = 3; say 1 < $x < 3 ? "y" : "n"` prints `y` for perl's `n`.
- `use v5.38; sub f($x //= 5) { $x } say f(undef)` prints an empty line for perl's `5`.
- `my $x = [1, 2]; sub g { push @$x, 9; "@_" } print g(scalar(@$x)), "\n"` prints `ARRAY(0x...)` for perl's `2`.
- `my $j = "o"; for $j (1..3) { last if $j == 2 } print "$j\n"` prints `2` for perl's `o`.

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for the audit's probes as a whole** | The gate as handed over: 8002 probes, SAME 5837, REFUSED 2120, LOUD 45, WRONG 0; promotion off WRONG 0. `t/data/audit-probes/BASELINE.tsv` (chalk) has 8002 rows with those counts (counted here). Audit 5's probes are in it. New probes for each fix are beside the old ones. | 259 new wrong answers (section 4). Two LOUD probes are `lli` crashes, not named refusals (`u/uh16`, `u/ui26`). |
| (2) Producer placement is mechanical | **MET for what reaches the constructor; NOT MET for what never does** | One constructor: `_place` `lib/SoN/FromOptree.pm:906`, `_pin` `:915`, `_seat` `:959`. List-assign targets by storage: `_target_storage` `:25030`. Package scalars through memory: `_entry_live_value` `:15899`, `_key_lives_in_memory` `:15920`. Dynamic method: `dispatch_kind => 'dynamic_method'` `:6454`. Effect table: `B::SoN::EffectTable::on_chain` (`lib/B/SoN/EffectTable.pm:192`), asked at `FromOptree.pm:14715`, `:21338`. May-fault division: `_may_fault` `:965`. The fail-closed flag check: `%FLAG_READERS` `:7043`, `_step` `:7134`; `_boolean_index` `:7104`. The operand rule's default: `_refuse_unread_sv` `:26785`, `EffectTable::pushes_new_value` (`EffectTable.pm:261`). | A store that gets no node is placed nowhere, as audits 4 and 5 said, at four new sites: `my @e = LIST if COND` (no `Assign` on the wire, U3); `@e = (7, 8)` in an arm to an empty `my` array (a `Repeat` or a count where the list goes, U4); a `/g` match in void context in a loop (a `RegexMatch` with no `mem_in`, no `mem_out`, no control, U9); `join ",", $x[1], do { @x = reverse @x; "d" }` (the `join` keeps its separator only, U20). The flag table covers three flags and two by effect; an op with an op-map row and no handler is not covered at all (`cmpchain_and`, `cmpchain_dup`: `lib/SoN/FromOptree/OpMap.pm:510`-`511`, U2). |
| (3) Wire v2 | **MET** | My scan of the 2337 new wires (3560 graphs): all are version 2; every `Return`, `Unwind`, `EntryWrite`, `CellWrite`, `Delete`, sub `Call` and non-record `Assign` has `mem_in`; no `MemStart` or memory Phi is in a value's `inputs`. `%LOOP_HINTS` is one comment (`FromOptree.pm:16399`); `_braun_phis` `:16407`. chalk `lib/`: `Phi::is_memory` is one comment (`lib/Chalk/IR/Node/Phi.pm:42`); `is_placed`, `WireUpgrade`, `MEM_MIN_INPUTS` and `memory_input` do not occur. | Caveats, not breaches. The wire has no word for "this argument is the place perl hands on" except `place`, and the producer sets it by index (`Subscript [@x, 0] place=true`, U16). A value that an op hands on carries no mark, so chalk cannot tell a copy from an alias (U12, U15). |
| (4) Checked | **MET on the three named sets; the loader now refuses what the verifier rejects** | `SoN::Verify`: `write-unreachable` (rule V3, `lib/SoN/Verify.pm:356`), `read-unversioned` `:23`, V12 `_alias_private` `:64`, V14 `_promoted_private` `:240` (`lib/SoN/PromotedPrivate.pm`). Runs in both suites: producer `t/wire-verify-ratchet.t` (`%HELD` `:38`), chalk `t/bootstrap/ir/wire-verify.t` (must-run, the producer's `tools/gates.sh:56`). Loader: `WireInvariant` L1-L10, `WireAliases` L11 (`lib/Chalk/IR/Serialize/JSON.pm:1368`-`1372`) and the new `WireReads` L12-L14 (`JSON.pm:1475`, `lib/Chalk/IR/Serialize/WireReads.pm:114`, `:124`, `:146`). 26 of the new wires break a verifier rule; the loader refused every one (section 3). The promotion proofs compare a constant index by type and value now (`lib/SoN/AliasProof.pm:87`-`88`); `AliasProof::conflict` ends `return 1` (`:314`). | The verifier and the loader see none of the 259 wrong wires. V14 passes two wrong promoted wires (U17): a promoted read at a version older than its call, with a store to the same scalar between them. The rules check that memory is threaded; they do not check that a value on the wire is the value perl computes. |
| (5) Verified and pushed | **MET as handed over; spot-checked** | Gate numbers are the ones given to this audit. Here: `BASELINE.tsv` counted (8002 rows, WRONG 0); chalk's `t/corpus/curly` holds the 54 programs with their expected output. Section 3 lists the producer tests run here with `u/` in place. The deparser floor 429 names case 225 in `tools/gates.sh:45`-`49`. | I did not run either full suite, the census, the corpus gate, the deparser round trip or the chalk-lib ratchet. |

## 2. Against the literature

Only real gaps are listed.

**Total translation (CompCert; "every construct has a rule or the compile stops").** The fail-closed work of audit 5 made the default for an unread flag a refusal. The default for an op is still a row in a table. `lib/SoN/FromOptree/OpMap.pm:510`-`511` gives `cmpchain_and` and `cmpchain_dup` a stack effect and no node. The walk then treats `1 < $x < 3` as its last comparison of two stack items, `1 < 3`. A stack-effect table is not a semantics. Every op needs a handler that builds a node or a row that says "no value, no effect" and is tested to be true. The same is true one level up: the wire carries `default_when` for a signature default and chalk has no reader for it. A field the consumer does not know should fail the load, as L1-L14 do for memory.

**Braun et al., SSA construction on every exit edge.** A foreach whose iterator is an outer `my` is a scoped rebinding: perl restores the outer scalar on every way out. The wire's exit Phi takes the pre-loop value on the normal exit and the iterator on the `last` edge (`Phi [o, iterator]`, U7). Braun's construction reads the variable at each exit; here the variable at the exit is not the loop's variable. The rule "restore on each exit edge" is the one the eval joins already follow for `local`.

**Escape and capture analysis.** Whether a `my` may live in SSA depends on every body that closes over it. The producer finds closures by the kind of sub. An ADJUST block is a closure the scan does not see: the block's graph says `shared`, the program's graph reads the same `my` as a constant (U6). The sound scan walks every CV whose `OUTSIDE` chain reaches the pad, whatever made it (a method, an ADJUST block, a field initialiser, a `defer` block, a `sort` block).

**Clang's lvalue-to-rvalue conversion, again.** Audit 5 asked for one table of what each op hands on. `pushes_new_value` is that table for values, and its default is right. The other half, `_alias_passed_through`, still lists ops that hand their operand on, and `scalar` is in it without asking what the operand is: `scalar(@$x)` hands on `$x` (U10). A call's argument that is `?:` or `$$r` is passed as a value read before the call (U12). In a `map` list the rule is not asked for `//`, `do`, `reverse`, `sort`, `grep` (U14). The fix is the same as last time: one table, both directions, a default of refusal on both.

**Element identity (HHVM boxes; field-sensitive analyses).** Still open from audit 5. An element handed on is `(array, index)`. `unshift`, `push` against a negative index, and a flattened array followed by `push` all move or add scalars; the index then names another one (U16, 24). Audit 5's Q12 fix refuses a whole-array assignment beside an element reference. The same refusal is missing for a handed-on element beside `unshift`, `push`, `splice`.

**mem2reg; MemorySSA clobber walks.** LLVM promotes a load only when no store can reach between the load and its use. V14 proves the callee private and does not walk the caller's chain from the call back to the promoted read. `f(local($x), $x = 9)` has the read at the `local`'s version and the call one store later (U17). `SON_NO_PROMOTE=1` prints perl's answer.

**Translation validation.** The verifier is a memory-threading checker. All 259 wrong wires thread memory correctly. Eight of the twenty classes are wrong values on a well-formed wire (a constant where a count goes, a comparison of the wrong operands, a Phi of the wrong input). No rule can see those; only running the program does. The gate's differential run is the real check, and it sees only the programs someone wrote.

**Testing compilers (Csmith; EMI; grammar-based differential testing).** Nine audits have each found 7 to 19 percent of fresh probes wrong. This audit made part of its probes by machine: about 110 operand expressions crossed with six consumers (`ud`, `uk`, 1258 probes, 118 wrong, in ten minutes of machine time at 0.3 s a probe). A hand-written batch of the same size found fewer classes. One caveat came with it: 65 generated programs read a freed scalar in perl itself (perl's stack is not reference counted) and had to be thrown out by hand. A generator in the gate needs that filter.

## 3. Verifier and suite checks on the new probes

| check | result |
|---|---|
| `SoN::Verify` over 2337 new wires, 3560 graphs (`u/_verify.log`) | 44 violations in 26 probes: `effect-floating` 17, `version-off-chain` 9, `read-unversioned:package` 5, `read-unversioned:my-aggregate` 4, `read-unversioned:variable` 1, `write-unreachable` 2, `control-fork` 2, `control-sink` 2, `memory-order-disagrees` 1, `store-into-value` 1. Moved to `u/unverified/`. |
| of those, WRONG | **0.** Chalk's loader refused all 26 by name: L14 16, L13 5, L4 2, L5 2 (`ug19`, `ug20`), L2 1 (`uf10`). |
| WRONG wires the verifier does not flag | **259 of 259.** By class in section 4.1. |
| structure (clause 3 scan) | 0 faults |
| pre-scan agreement on `u/` (`t/pre-scan-agrees-with-the-walk.t`) | 4 probes differ, in each the scan says more than the walk: `SLOTS extra` 4 (`uc34`, `ug82`, `ul42`, `ul45`), `ITER scan=1 walk=0` 1 (`ug82`). None is wrong (3 REFUSED, `ul42` SAME). Moved to `u/unverified/`. |
| `SON_NO_PROMOTE=1` on the 259 wrong (`u/_nopromote.log`) | **2 SAME** (U17: `ud590`, `uo25`), 257 WRONG both ways |
| `t/wire-verify-ratchet.t` (corpus and probes, no chalk lib), `t/placement-one-constructor.t`, `t/wire-verify-rejects-hand-broken-wires.t`, `t/effect-table.t`, `t/effect-table-has-a-row-for-every-builtin.t`, `t/wire-list-assign-places-by-storage.t`, `t/gates-script.t`, with the 2307 probes in `u/` and the 30 in `u/unverified/` | pass (143 tests) |
| `t/pre-scan-agrees-with-the-walk.t`, `t/loop-body-is-walked-once.t`, same tree | pass (3 and 22 tests) |

## 4. New probes

2337 programs: 2307 in `probes/u/`, 30 in `probes/u/unverified/` (26 break a verifier rule, 4 the pre-scan agreement test). Each was run under perl 5.42.0 and through B::SoN, chalk T2 and `lli` by `AuditProbe::run_all`, the harness of chalk's `tools/audit-probes.pl`. Verdicts are in `u/_run1.log`, the class of each wrong probe in `u/_classes.tsv`. The log shows a run of spaces as one.

Not counted, and not in `u/`: 65 generated programs in which perl itself reads a freed scalar (an element on the stack whose array is cleared, shifted or replaced by a later operand; 14 of them end in a segmentation fault in perl), 9 programs that print an address or never end, and 2 that perl does not compile.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| ua | 104 | 65 | 36 | 2 | 1 |
| ub | 140 | 123 | 17 | 0 | 0 |
| uc | 117 | 25 | 90 | 1 | 1 |
| ud | 607 | 316 | 246 | 0 | 45 |
| ue | 136 | 93 | 39 | 1 | 3 |
| uf | 88 | 42 | 40 | 3 | 3 |
| ug | 81 | 38 | 36 | 1 | 6 |
| ul | 45 | 14 | 31 | 0 | 0 |
| um | 62 | 38 | 21 | 1 | 2 |
| uh | 67 | 6 | 20 | 8 | 33 |
| ui | 56 | 16 | 21 | 1 | 18 |
| uj | 37 | 24 | 6 | 1 | 6 |
| uk | 651 | 409 | 169 | 0 | 73 |
| un | 82 | 36 | 12 | 0 | 34 |
| uo | 64 | 24 | 6 | 0 | 34 |
| **all** | **2337** | **1269** | **790** | **19** | **259** |

What each group is aimed at:

- First round (1380, 61 wrong). `ua` private flags and pragmas that change a value: `sort` flags, `use integer`, `use bytes`, regex flags, `tr` flags, numeric strings, the folded boolean `index`. `ub` every `OPpTARGET_MY` op whose pushed SV is the `my` itself, with a later operand that stores it. `uc` `exists &f`, `delete` slices and `delete local`, flip-flop, reversed and multi-variable foreach, `state`, strict refs, `&f;`, `caller`, `wantarray` in 30 call shapes. `ud` the operand rule by machine: 101 operand expressions, each in six consumers. `ue` loops, Phis that are and are not read, evaluation order, list assignment, strings, regexes, hashes, closures, `local`. `uf` `class`, `field`, ADJUST, signatures, `try` in a foreach, `defer`, a repeat of constants, subs ending in `()` or in a choice. `ug` signature defaults, chained comparisons, `isa`, reference aliasing, operators, and twelve longer programs. `ul` DESTROY, in-memory file handles, and twenty-five programs of thirty lines' worth. `um` a `my` read at an older version than its call, `@_` aliasing, empty-list subs, repeats.
- Second rounds (957, 198 wrong), around each first-round wrong. `uh` signature defaults, chained comparisons, NaN, the wrong kind of reference. `ui` `pos`, the count of a list assignment, a foreach over an outer `my`. `uj` ADJUST and class-scope lexicals. `uk` the operand rule again: 110 expressions, six consumers. `un` an array assigned under a modifier, a sub that can return early and ends in `()`, `pos`, `scalar(@$x)` as an argument. `uo` `my` under a modifier, promotion beside `local`, a `/g` match in a loop.

What came through clean:

- Every `OPpTARGET_MY` op handed on (`ub`, 140 probes, 0 wrong). The Q1 fix and the operand rule hold for all 27 ops tried, in a list, a call, a `map`, a foreach.
- The folded boolean `index` and `rindex`, 6 probes of 30 forms (`ua99`-`ua104`): 5 SAME, 1 refused by name.
- `sort` flags, regex flags `m s i x xx g c`, `tr` with `r` and plain counting, numeric strings, integer overflow at 2**63 and 2**64: 0 wrong. `tr///c`, `d`, `s`, the `n` regex flag, `use integer`, `use bytes` are refused by name.
- `wantarray` in 30 call shapes: all refused by name (28) or SAME.
- `delete local`, multi-variable foreach, reference aliasing, `state` arrays: refused by name. `state` scalars: SAME.
- `try` in a foreach (16 probes), `defer`, eval in loops, `$@`, `local` through a die: 0 wrong.
- A repeat of constants as a foreach list or an array initialiser at statement level (`uf68`-`uf78`, `um48`-`um62`): 1 wrong, and it is U3 (`um50`, a `my` under a modifier). U4 is the same list in an arm.
- A `my` scalar read before its call and passed as a copy (`um01`-`um38`): 0 wrong, 1 LOUD.
- The longer programs (`ug60`-`ug81`, `ul15`-`ul46`): 0 wrong, most refused. The fail-closed producer refuses real programs rather than guess.
- DESTROY in a package: refused by name. (A `method DESTROY` in a `class` is not: `uj34`, in U6.)

19 LOUD:

| probe | program (short) | what chalk says |
|---|---|---|
| u/ua56, u/ua57 | `-$x` with `$x = "abc"`, `"-abc"` | unary minus of a "-" string: stopped |
| u/uc71, u/uh48, u/uf77 | `eval { $n->() }` with `$n` no code; a call through `\&e1` in a `map` | refused at run time: a call of what is not a code value |
| u/ue91 | `$1` after a failed match | a capture read where its match failed: stopped |
| u/uf16 | `sort { $a->cmp($b) }` over objects of a `class` | Can't locate object method "cmp" via package "P" (the method exists; audit 5's `vk139` again) |
| u/uf23 | `method add($k = 1)` called with and without the argument | refused at run time: a call of a signature of another arity |
| u/ug75 | `$s->$cr` with `$cr` from `can` | a method named at run time by other than a plain name: stopped |
| u/uh16, u/ui26 | a method with a `//=` default called four ways; `while (my ($l, $d) = $s =~ /\G.../gc)` | **`lli` crashes** (a bad module, not a named refusal) |
| u/uh50, u/uh51, u/uh52, u/uh54, u/uh55, u/uh59 | a store or a loop through the wrong kind of reference, inside `eval` | refused at run time: an element read through no ARRAY (HASH) reference. perl dies inside the eval and goes on. |
| u/uj05 | an ADJUST block stores `$self` in an outer hash | Can't call method "x" on an undefined value (U6's loud side) |
| u/um04 | `f($x++)` with a callee that does `$_[0]++` | Modification of a read-only value attempted |

### 4.1 The twenty wrong classes

| class | what | n | side | verifier flags | with `SON_NO_PROMOTE=1` |
|---|---|---|---|---|---|
| U1 | A signature default `$x //= 5` or `$x \|\|= 5` is applied only when the argument is missing. | 17 | chalk | 0 | wrong |
| U2 | A chained comparison `1 < $x < 3` is its outer operands only. | 10 | producer | 0 | wrong |
| U3 | `my @e = LIST if COND` (and `my %h`): the assignment is dropped. | 29 | producer | 0 | wrong |
| U4 | `@e = (7, 8)` or `@e = (0) x 2` in an arm, to an empty `my` array: the array becomes a count. | 3 | producer | 0 | wrong |
| U5 | A sub that can return early and ends in `()` returns undef, one item. | 14 | producer | 0 | wrong |
| U6 | An ADJUST block's store to an outer `my` is lost; a class-scope `my $n = 1` is not set. | 13 | producer | 0 | wrong |
| U7 | A foreach over an outer `my`, left by `last`: the `my` keeps the iterator's value. | 12 | producer | 0 | wrong |
| U8 | The count of a list assignment whose right side is a match is 1. | 5 | producer | 0 | wrong |
| U9 | `pos`: a `/g` match as a statement in a loop sets none; `pos` in `[...]` in a `while (//g)`; a list `/g` does not reset it. | 15 | producer (the loop), chalk (the reset) | 0 | wrong |
| U10 | `scalar(@$x)` as a call's argument is `$x`. | 7 | producer | 0 | wrong |
| U11 | `s///r` or `tr///r` in a list with a call that stores its target is the empty string. | 18 | chalk | 0 | wrong |
| U12 | `?:` and `$$r` as a call's argument are values read before the call. | 22 | producer | 0 | wrong |
| U13 | A foreach over `$$r`, `@x[0,1]`, `@h{...}`, `sort`, `grep`, `reverse` aliases a copy. | 15 | producer | 0 | wrong |
| U14 | A `map` list: an item `//`, `do`, `shift`, `reverse`, `sort`, `grep`, `scalar(keys)` hands on, then a `do` block stores. | 22 | producer | 0 | wrong |
| U15 | A hash in a call's list or a foreach list hands on its values. | 14 | not traced | 0 | wrong |
| U16 | An element handed on is its index: wrong after `unshift`, `push`, `shift`; a flattened array is read after a later `push`. | 24 | producer | 0 | wrong |
| U17 | Promotion: `f(local($x), $x = 9)` reads the promoted `$x` before the store. | 2 | producer, `PromotedPrivate` | 0 | **SAME, both** |
| U18 | A read through the wrong kind of reference (`%$aref`, `$href->[0]`) does not die. | 11 | chalk | 0 | wrong |
| U19 | `$nan <=> 1` is defined. | 4 | not traced | 0 | wrong |
| U20 | `join ",", $x[1], do { @x = reverse @x; "d" }` joins nothing. | 2 | producer | 0 | wrong |
| **all** | | **259** | | **0** | 2 SAME |

"Side" is where the wire first goes wrong. I read the wire of one probe per class. "chalk" means the wire says what perl does and chalk's output does not; I did not trace chalk's lowering.

### 4.2 U2 and U1: an op and a field nobody reads (27)

**U2 (10).**

```perl
use v5.38; my $x = 3; say 1 < $x < 3 ? "y" : "n";     # perl n, chalk y
use v5.38; my $x = 3; say 3 == $x == 1 ? "y" : "n";   # perl n, chalk y
```

The wire of the first is `NumLt [Constant 1, Constant 3]`. `$x` is not in it. Perl 5.32 compiles `a < b < c` to `cmpchain_and` and `cmpchain_dup`. Both have a row in `lib/SoN/FromOptree/OpMap.pm:510`-`511` and no handler. Three items work the same way (`$a < $b < $c` compares `$a` with `$c`), and a call in the middle is not run a second time but its result is not compared either (`uh31`).

| probe | program | perl | chalk |
|---|---|---|---|
| u/uh22 | `use v5.38; my $x = 3; say 1 < $x < 3 ? "y" : "n";` | `n` | `y` |
| u/uh23 | `use v5.38; my $x = 3; say 3 == $x == 1 ? "y" : "n";` | `n` | `y` |
| u/uh26 | `use v5.38; my $x = "b"; say "a" lt $x lt "c" ? "y" : "n", "a" lt $x lt "b" ? "y" : "n", "b" eq $x eq "b" ? "y" : "n", "a" ne $x ne "b" ? "y" : "n";` | `ynyn` | `yyyy` |
| u/uh28 | `use v5.38; my $x = 2; my $r = 1 < $x < 3; say $r ? "t" : "f"; my $s = 1 < $x < 2; say $s ? "t" : "f"; say "[$s]";` | `t f []` | `t t [1]` |
| u/uh31 | `use v5.38; my $n = 0; sub t { $n++; $_[0] } say t(1) < t(2) < t(3) ? "y" : "n", $n; ...` | `y3 n2` | `y2 n2` |

**U1 (17).**

```perl
use v5.38; sub f($x //= 5) { $x } say f(undef);   # perl 5, chalk (empty)
use v5.38; sub f($x ||= 5) { $x } say f(0);       # perl 5, chalk 0
```

The wire is right: `Parameter [Constant 5] default_when=undef` (`lib/SoN/FromOptree.pm:11074` reads `OPpARG_IF_UNDEF` and `OPpARG_IF_FALSE`). Chalk applies the default only when the argument is missing. With a method the program crashes `lli` (`uh16`, LOUD). A default that is a call, a `return` or a `die` is refused by name (`uh10`-`uh12`, `uh20`, `uh21`).

| probe | program | perl | chalk |
|---|---|---|---|
| u/uh01 | `use v5.38; sub f($x //= 5) { $x } say f(undef);` | `5` | (empty) |
| u/uh02 | `use v5.38; sub f($x \|\|= 5) { $x } say f(0);` | `5` | `0` |
| u/uh07 | `use v5.38; sub f($a, $x //= 5, $y \|\|= 6) { "$a$x$y" } say f(1, undef, undef), f(1, 0, 0), f(1, 2, 3), f(1), f(1, undef);` | `156106123156156` | `110012315616` |
| u/uh13 | `use v5.38; sub f($x //= 5) { $x * 2 } my @r = map { f($_) } (1, undef, 3); say "@r";` | `2 10 6` | `2 0 6` |
| u/ug06 | `use v5.38; my $f = sub ($x \|\|= "d") { $x }; say $f->(""), $f->("v"), $f->(0);` | `dvd` | `v0` |

### 4.3 U3, U4, U20: stores with no node (34)

**U3 (29). `my @e = LIST if COND`.**

```perl
sub f { my $c = shift; my @e = (7, 8) if $c; scalar @e } print f(1), f(0), "\n";   # perl 20, chalk 00
my @src = (7, 8); my @e = @src if @src; print "@e\n";                               # perl "7 8", chalk ""
```

The wire of `my $f = 1; my @d = (0) x 2 if $f; print "@d\n"` has no `Assign` and no `ArrayLiteral` for `@d`: the `join` reads a bare `PadAccess @d`. The store is gone and nothing refused it. A `my` hash is the same (`uo12`). With `unless`, with `and`, in a sub, in a loop, with a split, a sort, a map, `@_` on the right. A `my` scalar under a modifier is refused by name (`uo03`, `uo04`, `uo23`); an array or a hash is not.

**A caveat.** perlsyn says the behaviour of a `my` under a statement modifier is undefined. Perl 5.42 runs the assignment when the condition is true, and real code has `my @x = ... if ...`. I count these 29 as wrong because chalk prints another answer than perl and says nothing. Without them the count is 230. In every one of the 29 the condition is true at least once and chalk's answer for that pass is wrong.

| probe | program | perl | chalk |
|---|---|---|---|
| u/uo01 | `my $f = @ARGV ? 0 : 1; my @e = (7, 8) if $f; print "@e\n";` | `7 8` | (empty) |
| u/uo07 | `my $f = @ARGV ? 0 : 1; my @e = (7, 8) if $f; push @e, 9; print "@e\n";` | `7 8 9` | `9` |
| u/uo08 | `my @src = (7, 8); my @e = @src if @src; print "@e\n";` | `7 8` | (empty) |
| u/uo11 | `sub f { my $c = shift; my @e = (7, 8) if $c; scalar @e } print f(1), f(0), "\n";` | `20` | `00` |
| u/uo12 | `sub f { my $c = shift; my %h = (a => 1) if $c; scalar keys %h } print f(1), f(0), "\n";` | `10` | `00` |
| u/uo13 | `sub f { my $c = shift; my @e = split /,/, "a,b" if $c; "@e" } print f(1), "\n";` | `a b` | (empty) |

**U4 (3). An array assigned in an arm.** This one is defined perl.

```perl
my $f = 1; my @e; @e = (7, 8) if $f; print "@e\n";        # perl "7 8", chalk "2"
my $f = 1; my @d; if ($f) { @d = (0) x 2 } print "@d\n";  # perl "0 0", chalk "2"
```

The wire of `un02`: `TernaryExpr [1, ArrayLiteral [Repeat [Coerce(List to Str) [0], 2]], PadAccess @d] rebind_arm=1`. The list in the arm went through a scalar: a `Coerce` of the list to a string, then a string repeat. Where the array held something before (`my @d = (5); @d = (0) x 2 if $f`) the answer is right, and in a loop too. Chalk's commit "an array of a repeat of constants is settled before its arm" is the neighbour; I did not check whether this shape is older than it.

| probe | program | perl | chalk |
|---|---|---|---|
| u/un02 | `my $f = 1; my @d; @d = (0) x 2 if $f; print "@d\n";` | `0 0` | `2` |
| u/un03 | `my $f = 1; my @d; if ($f) { @d = (0) x 2 } print "@d\n";` | `0 0` | `2` |
| u/uo21 | `my $f = 1; my @e; @e = (7, 8) if $f; print "@e\n";` | `7 8` | `2` |

**U20 (2).** `my @x = (1, 2); my $s = join ",", $x[1], do { @x = reverse @x; "d" }; print "$s\n"` prints an empty line for `2,d`. The wire's `join` is `Call [","]`: one input. The element, the `do` block and its assignment are orphan nodes. With `sort` the same (`uk239`). The refusal audit 5 asked for (a whole-array assignment beside a handed-on element) fires in the other five consumers of the same pair; here the list was dropped first.

### 4.4 U5, U7, U8: a wrong value on a clean wire (31)

**U5 (14). A sub that ends in `()` after a possible return.**

```perl
sub c1 { my $x = shift; $x and return "t"; () } my @a = c1(0); print scalar(@a), "\n";   # perl 0, chalk 1
```

The sub's wire is `Return [Phi ["t", undef]]`. The fifth audit's rule "a sub ending in `()` returns the empty list" marks the Return `valueless` where the sub has one way out. With an earlier `return`, under `and`, `&&`, `or`, `//`, `if`, `unless`, a modifier, or from inside a loop, the `()` is an undef. In a hash literal the keys shift (`un46`). `return ()` and a bare `return` at the end are right (`un36`, `un37`).

| probe | program | perl | chalk |
|---|---|---|---|
| u/un28 | `sub c1 { my $x = shift; $x and return "t"; () } my @a = c1(0); print scalar(@a), "\n";` | `0` | `1` |
| u/un30 | `sub c1 { my $x = shift; return "t" if $x; () } my @a = c1(0); print scalar(@a), "\n";` | `0` | `1` |
| u/un40 | `sub c1 { my $x = shift; if ($x) { return "t" } () } my @a = c1(0); print scalar(@a), "\n";` | `0` | `1` |
| u/un46 | `sub c1 { my $x = shift; $x and return "t"; (); } my %h = (a => c1(0), b => 1); print join(",", map { "$_=" . ($h{$_} // "u") } sort keys %h), "\n";` | `1=u,a=b` | `a=u,b=1` |
| u/un49 | `sub c1 { my $x = shift; $x == 1 and return "one"; $x == 2 and return "two"; () } my @a = map { scalar(my @t = c1($_)) } 1..3; print "@a\n";` | `1 1 0` | `1 1 1` |

**U7 (12). A foreach over an outer `my`.**

```perl
my $j = "o"; for $j (1..3) { last if $j == 2 } print "$j\n";   # perl o, chalk 2
```

Perl's iterator is a new scalar for the loop; `$j` is the old one again on every way out. The wire's exit `Phi [Constant "o", iterator Phi]` takes the iterator on the `last` edge. The normal end is right (`ui31`). Wrong with `last`, `last LABEL`, after `next`, over an array, inside `if` or `do`, with a `continue` block. A package iterator, a `return` out of the loop and a `die` are right or refused.

| probe | program | perl | chalk |
|---|---|---|---|
| u/ui29 | `my $j; for $j (1..3) { last if $j == 2 } print defined $j ? "d$j" : "u", "\n";` | `u` | `d2` |
| u/ui39 | `my $j = "o"; my $t = ""; for $j ("a", "b") { $t .= $j; last if $j eq "a" } $t .= $j; print "$t\n";` | `ao` | `aa` |
| u/ui43 | `my $j = 5; for $j (1..3) { last if $j == 2 } my $k = $j + 1; print "$k\n";` | `6` | `3` |
| u/ui49 | `my $x = 7; my @a = (1, 2, 3); for $x (@a) { last if $x == 2 } print "$x\n"; for $x (@a) { $x++ } print "$x@a\n";` | `7 72 3 4` | `2 22 3 4` |

**U8 (5). The count of a list assignment from a match.** `my $ok = (my ($p, $q) = $s =~ /(z)=(\d)/)` is 0 in perl when the match fails and 2 when it finds two groups. The wire is `Constant 1` in both cases. An `if ((my ($p) = $s =~ /(z)/))` takes the true arm (`ui18`). The same count from a call or an array is right or refused (`ui20`-`ui23`).

| probe | program | perl | chalk |
|---|---|---|---|
| u/ui15 | `my $s = "x=1,y=2"; my $ok = (my ($p, $q) = $s =~ /(z)=(\d)/); print $ok ? "t" : "f", "[$ok]\n";` | `f[0]` | `t[1]` |
| u/ui16 | `my $s = "x=1,y=2"; my $ok = (my ($p, $q) = $s =~ /(x)=(\d)/); print $ok ? "t" : "f", "[$ok]\n";` | `t[2]` | `t[1]` |
| u/ui18 | `my $s = "x=1"; if ((my ($p) = $s =~ /(z)/)) { print "t\n" } else { print "f\n" } ...` | `f tx` | `t tx` |

### 4.5 U6: ADJUST and class-scope lexicals (13)

```perl
use v5.38; use experimental 'class'; my $n = 0; class P { ADJUST { $n++ } } P->new for 1..3; say $n;   # perl 3, chalk 0
```

The ADJUST block is on the wire now (`P::__ADJUST_0`), and its `$log` or `$n` is `PadAccess shared=1` with a store. The program graph's `say` reads `Constant 0`: the program did not learn that the block captures its `my`. A method that writes the same `my` is right (`uj06`, `uj33`), and so is an ADJUST block that writes a package variable (`uj03`) or prints (`uj35`). The fifth audit's fix (`start_up` refuses a dropped ADJUST block) is about a block that is missing; here the block is present and the capture is missed.

Four are another fault in the same place: a `my $next = 1` at class scope is undef (or 0) when an ADJUST block or a field initialiser reads it (`uf15`, `uo55`, `uo57`), and an outer `my $top = 5` read in ADJUST is empty (`uo60`). A method reading the same variable is right (`uo56`). One is a `method DESTROY` in a class that never runs and is not refused (`uj34`); a `sub DESTROY` in a package is refused by name.

| probe | program | perl | chalk |
|---|---|---|---|
| u/uj01 | `use v5.38; use experimental 'class'; my $log = ""; class P { ADJUST { $log .= "a" } } P->new; say $log;` | `a` | (empty) |
| u/uj04 | `... my @made; class P { field $x :param; ADJUST { push @made, $x } } P->new(x => $_) for 1..2; say "@made";` | `1 2` | (empty) |
| u/uf15 | `... class P { field $id; my $next = 1; ADJUST { $id = $next++ } method id { $id } } my @o = map { P->new } 1..3; say join ",", map { $_->id } @o;` | `1,2,3` | `0,1,2` |
| u/uo57 | `... class P { my $base = 10; field $v; ADJUST { $v = $base + 1 } method v { $v } } say P->new->v;` | `11` | `1` |
| u/uo62 | `... my $top = 5; class P { ADJUST { $top = 7 } } P->new; say $top;` | `7` | `5` |

### 4.6 U10, U12, U13, U14, U15, U16, U17: the operand rule's edges (106)

Audit 5's Q2 to Q5. The default is now the refusal, and it holds for every op `pushes_new_value` knows (`ub`: 0 of 140 wrong; in `ud` and `uk`, 415 of 1258 refused by name). What is left are the ops the rule believes it knows.

**U10 (7). `scalar(@$x)`.**

```perl
my $x = [1, 2]; sub g { push @$x, 9; "@_" } print g(scalar(@$x)), "\n";   # perl 2, chalk ARRAY(0x...)
my %h = (l => [1, 2]); sub g { "@_" } print g(scalar(@{$h{l}})), "\n";    # perl 2, chalk ARRAY(0x...)
```

The wire's call is `Call [PadAccess $x place=true]`: the reference itself, as a place. `scalar` is an op that hands its operand on, and the rule took the operand of the `rv2av` under it. With a callee that stores `$_[0]`, the caller's reference is untouched (`uo38`, SAME). `scalar(@x)` of a named array is right. `g(scalar(@$x))` is right where `$x` is not captured by any sub and wrong where it is, or where the array is an element (`uo41`, `uo42`).

**U12 (22). `?:` and `$$r` as arguments.** `sub g { $x = 9; "@_" } print g(($z ? 0 : $x))` prints `1` for `9`. The wire passes `TernaryExpr [.., PadAccess $x mem_in=before the call]`. In a list (`my @l = (($z ? 0 : $x), c())`) the same expression is right; `_refuse_args_handed_on` does not know `cond_expr`. `g($$r)` with `$r = \$x` is the same: `PostfixDeref [Ref]` with no version, read before the call. Through `$$$rr`, `${$r[0]}`, `${$o->{k}}`, `${rf()}`, `${\$x}`, `${"x"}`.

**U13 (15). A foreach list.** `for my $e ($$r) { $x = 9; push @o, $e }` gives `1` for `9`. Also over `@x[0, 1]` and `@h{"a"}` with a store to the element in the body (audit 5's Q15 with constant indices: the refusal fires where the body writes `$e`, not where it writes the array), and over `sort($x)`, `grep({ 1 } $x)`, `reverse($x, 2)`.

**U14 (22). A `map` list.** `my @l = map { $_ } ($z // $x), do { $x = 9; "d" }` gives `1,d` for `9,d`. The wire reads `$x` as its SSA value and the `do` block's store rebinds it later. Items: `//`, `do { $x }`, `do { $x if 1 }`, `shift(@a)` and `pop`, `delete` (with a reference held), `reverse`, `sort`, `grep`, an `:lvalue` call, `scalar(keys %h)` (perl pushes a proxy read when `map` runs: `2`, chalk `1`).

**U15 (14). A hash in a list.** `my %x = (a => 1); sub g { $x{a} = 9; "@_" } print g(%x)` prints `a 1` for `a 9`. Perl pushes the hash's value scalars. Also `%$r`, a package hash, and `for my $e (%x)`. Not traced: the wire passes the hash whole and says nothing about copies.

**U16 (24). An element by its index.** `my @x = (1, 2); my @l = map { $_ } $x[0], do { unshift @x, 9; "d" }` gives `9,d` for `1,d`. The wire's item is `Subscript [@x, 0] place=true`, read after the `unshift`. With `$x[-1]` and `push`; with a call that does the `unshift`; in a foreach. A flattened array is read after a later `push` in the same list (`f(@a, push @a, 9)` is `1,2,3,9,4` for `1,2,3,4`). `f($a[0], shift @a)` is `2,1` for `1,1`.

**U17 (2). Promotion.** `our $x = 1; sub f { "@_" } print f(local($x), $x = 9)` prints two undefs for `9,9`. The wire's two arguments are `EntryDef $x promoted=true mem_in=8`; the store is node 9 and the call's `mem_in` is 9. `SoN::PromotedPrivate` passes it: it proves the callee private and does not look for a store between the read and the call. SAME with `SON_NO_PROMOTE=1`. `f($x, $x = 9)` without the `local` is right.

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| u/un68 | U10 | `my $x = [1, 2]; sub g { push @$x, 9; "@_" } print g(scalar(@$x)), "\n";` | `2` | `ARRAY(0x...)` |
| u/uo42 | U10 | `my %h = (l => [1, 2]); sub g { "@_" } print g(scalar(@{$h{l}})), "\n";` | `2` | `ARRAY(0x...)` |
| u/uk01 | U12 | `my $x = 1; my $z = 0; sub g { $x = 9; join ",", map { $_ // "u" } @_ } print g(($z ? 0 : $x)), "\n";` | `9` | `1` |
| u/uk109 | U12 | `my $x = 1; my $r = \$x; sub g { $x = 9; join ",", map { $_ // "u" } @_ } print g($$r), "\n";` | `9` | `1` |
| u/uk114 | U13 | `my $x = 1; my $r = \$x; my @o; for my $e ($$r) { $x = 9; push @o, $e // "u" } print "@o\n";` | `9` | `1` |
| u/uk198 | U13 | `my @x = (1, 2); my @o; for my $e (@x[0, 1]) { $x[0] = 9; push @o, $e // "u" } print "@o\n";` | `9 2` | `1 2` |
| u/uk34 | U14 | `my $x = 1; my $z; my @l = map { $_ // "u" } ($z // $x), do { $x = 9; "d" }; print join(",", @l), "\n";` | `9,d` | `1,d` |
| u/un77 | U14 | `my %x = (a => 1); my @l = map { $_ } scalar(keys %x), do { $x{b} = 9; "d" }; print "@l\n";` | `2 d` | `1 d` |
| u/uk265 | U15 | `my %x = (a => 1); sub g { $x{a} = 9; join ",", map { $_ // "u" } @_ } print g(%x), "\n";` | `a,9` | `a,1` |
| u/uk214 | U16 | `my @x = (1, 2); my @l = map { $_ // "u" } $x[0], do { unshift @x, 9; "d" }; print join(",", @l), "\n";` | `1,d` | `9,d` |
| u/ud92 | U16 | `my @a = (1,2,3); sub f { join ",", map { $_ // "u" } @_ } print f(@a, push @a, 9), "\n";` | `1,2,3,4` | `1,2,3,9,4` |
| u/uo25 | U17 | `our $x = 1; sub f { join ",", map { $_ // "u" } @_ } print f(local($x), $x = 9), "$x\n";` | `9,99` | `u,u9` |

### 4.7 U9, U11, U18, U19 (48)

**U9 (15). `pos`.**

```perl
my $s = "aab"; for (1..2) { $s =~ /a/g; } print pos($s), "\n";                                 # perl 2, chalk (empty)
my $s = "aab"; my @p; while ($s =~ /a/g) { push @p, "@{[ pos($s) ]}" } print "@p\n";            # perl "1 2", chalk " 1"
my $s = "aab"; $s =~ /a/g; my @m = $s =~ /b/g; print defined pos($s) ? "d" : "u", "\n";         # perl u, chalk d
```

Three faults. (a) A `/g` match as a statement in a loop body is a `RegexMatch` with no `mem_in`, no `mem_out` and no control: a memory write placed nowhere (7 probes; `SoN::Verify`'s `effect-floating` does not cover a `RegexMatch`). At statement level outside a loop the same match is on the chain and right (`uo48`). (b) `pos($s)` inside `[...]` or `@{[...]}` in a `while (//g)` body reads one pass late (5; not traced). (c) A list-context `/g` match does not reset `pos` (3; the wire's order is right, so chalk).

**U11 (18). `s///r` and `tr///r`.** `my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/a/b/r), c())` gives an empty string for `b`. The wire is right: `RegexSubst flags=r` on the chain before the call. Also as a call's argument, under `lc`, with `/g`. With a later item that stores nothing the answer is right (`uk385`-`uk396`).

**U18 (11). The wrong kind of reference.** `my $n = [1]; eval { my %c = %$n; 1 }` dies in perl ("Not a HASH reference") and passes in chalk. Reads only: `%$aref`, `@$href`, `$aref->{a}`, `$href->[0]`, `keys %$aref`, `exists`, `scalar(@$href)`, `$#$href`, `"@$href"`. A store or a loop through the wrong kind is a run-time refusal (LOUD, six probes). The wire carries `strict=true`.

**U19 (4).** `my $n = "nan" + 0; my $r = $n <=> 1; print defined $r ? "d" : "u"` prints `d` for `u`. The wire's `NumCmp` is stamped `Int`.

| probe | class | program | perl | chalk |
|---|---|---|---|---|
| u/uo46 | U9 | `my $s = "aab"; for (1..2) { $s =~ /a/g; } print pos($s), "\n";` | `2` | (empty) |
| u/uo45 | U9 | `my $s = "aab"; my $n = 0; for (1..2) { $s =~ /a/g; $n += pos($s) } print "$n\n";` | `3` | `0` |
| u/ui13 | U9 | `my $s = "abc"; my @o; while ($s =~ /(.)/g) { push @o, "$1@{[pos $s]}" } print "@o\n";` | `a1 b2 c3` | `a b1 c2` |
| u/un65 | U9 | `my $s = "aab"; pos($s) = 1; my @m = $s =~ /a/g; print scalar(@m), defined pos($s) ? "d" : "u", "\n";` | `1u` | `2d` |
| u/uk375 | U11 | `my $x = "a"; sub c { $x = 9; "c" } my @l = (($x =~ s/a/b/r), c()); print join(",", map { $_ // "u" } @l), "\n";` | `b,c` | `,c` |
| u/uh39 | U18 | `use strict; my $n = [1]; my $v = eval { my %c = %$n; 1 }; print defined $v ? "v" : "died", "\n";` | `died` | `v` |
| u/uh35 | U19 | `my $n = "nan" + 0; my $r = $n <=> 1; print defined $r ? "d" : "u", "\n";` | `u` | `d` |

## 5. Recommendations, ranked

1. **U2: an op with a row and no handler is a GAP.** Refuse `cmpchain_and` and `cmpchain_dup` by name today. Then test the op map: every row either has a handler or a test that says its value and effect are nothing. 10 wrong, and the plainest program in this report.
2. **U3, U4, U9, U20: a store with no node.** The fail-closed check asks "did the handler define the targ or move memory" for `OPpTARGET_MY` and a `local`. Ask it of every assignment op (`aassign`, `sassign`), and of a `/g` match (it writes `pos`): after the handler, memory moved or a slot was rebound, or it is a GAP. 49 wrong.
3. **U1: chalk reads `default_when`, or the loader refuses a `Parameter` that carries it.** More generally the loader should refuse a field it does not know. 17 wrong.
4. **U5: `valueless` per exit.** Each way out of a sub says whether it returns the empty list; a Phi of a value and "nothing" is refused until the Return can carry both. 14 wrong.
5. **U6: capture by `OUTSIDE`, not by the kind of sub.** Every CV that closes over a pad marks its captures shared in the outer graph: ADJUST blocks, field initialisers, `defer` blocks. Refuse a `method DESTROY`. 13 wrong.
6. **U7: restore the outer `my` on every exit edge of a foreach.** 12 wrong.
7. **U10, U12, U13, U14: one table for what an op hands on, both directions.** `scalar` hands on a scalar operand only. `cond_expr` and `rv2sv` as arguments, and every item of a `map` or foreach list that is not in `pushes_new_value`, take the default refusal. 66 wrong.
8. **U16, U15: an element or a hash value handed on, beside a later operand that may grow, shrink or reorder its container, is refused** (as Q12 is for a whole-array assignment). 38 wrong.
9. **U17: V14 walks from the call back to each promoted read** and fails on a store to the same location. Add the mutation case. 2 wrong.
10. **Chalk: U11, U18, U9's reset; U19 wherever it lies.** `s///r` evaluated where it stands; a kind check on reads through a reference; `pos` reset by a list match. 33 wrong, and 3 of U9.
11. **U8: the count of a list assignment is the count of its right side when it runs,** not a constant. 5 wrong.
12. **A generator in the gate.** Section 2. The `ud`/`uk` generator is forty lines; with a filter for perl's own freed-scalar reads it can run in the gate over a fixed seed.
13. Still open from audits 4 and 5: sources as memory slices on the wire; boxes for elements.

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, nor the chalk-lib ratchet. The gate numbers in section 1 are the ones handed to this audit. The gated probe sweep was not re-run.
- Chalk's lowering was not traced for any class. "Side: chalk" means only that the wire of one probe says what perl does.
- Root causes were confirmed by reading one probe's wire per class and the code at the lines given. No class was traced op by op.
- U15, U19, U9's second fault and the class-scope lexical half of U6 were not traced to a side.
- Whether U4, U7, U8 and U18 are older than the fifth audit's fixes was not checked against an older producer. Only U17 was separated by a differential (`SON_NO_PROMOTE=1`).
- `B::Op_private` was walked by reading its flag list and probing the flags that change a value at compile time before the peephole pass. Flags the peephole pass sets (`OPpTRUEBOOL` on ops other than `index`, `OPpITER_REVERSED`, `OPpSORT_INPLACE`, `OPpREVERSE_INPLACE`, `OPpPADHV_ISKEYS`) cannot reach B::SoN and were not probed as flags. File-test flags, `OPpOPEN_*`, `OPpEVAL_*`, `OPpCOREARGS_*` and `OPpOFFBYONE` were not probed.
- Chalk's `UnreadPhis` pass was probed only through programs (`ue01`-`ue40`, 0 wrong); the pass itself was not read.
- The 65 programs thrown out because perl reads a freed scalar were judged by hand, from the program text.
- The skill `i-have-adhd` named in `CLAUDE.local.md` cannot be loaded by a model in this session and was not.
