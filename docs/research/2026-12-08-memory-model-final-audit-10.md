# Tenth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-08)

Producer worktree `a10-p`, branch `audit-10`, 6d622be3 (audit 9's S1 and S2 fixed). Chalk worktree `a10-c`, branch `audit-10-c`, 0c4ca7760. No code was changed. The commits are this file, 11 probes in `docs/research/son-ir-audit-2026-11-19/probes/kb/` (the 10 WRONG and, in `unverified/`, one whose wire breaks a verifier rule), one README paragraph and one memory note here; and in chalk the other 234 probes as `t/data/audit-probes/kb*.pl` with their `BASELINE.tsv` rows. It follows the nine final audits; read `2026-12-07-memory-model-final-audit-9.md` first.

**This audit ran on Opus, at the owner's request, in place of the usual Fable audit.** It is small, as audit 9 was: 245 hand-written probes, no generator.

## Verdict

**The gates hold. 245 new probes, aimed at the memory model's shapes, found 10 silent wrong answers in one class, T1. It is audit 9's S2 in other ops: S2 was fixed for `tr///` only. It is not in chalk's lib.**

- 245 new short programs: SAME 196, REFUSED 35, LOUD 4, WRONG 10 (4.1%). First round, 220 programs over twelve areas of the memory model: 2 wrong (0.9%). Second and third rounds, 25 written around those two: 8 wrong.
- All 10 were run three times (twice as here, once with `SON_NO_PROMOTE=1`) and were WRONG each time. Each of the 245 was run under perl 5.44 with six hash seeds and gave one answer.
- **T1 (10): an in-place op whose operand is a scalar assignment, `($x = $y)` or `(my $x = $y)`, writes `$y` when `$y` lives in memory; `$x` keeps `$y`'s old value.** The ops: `op=` (`+= -= *= **= <<=`), `++`/`--` (pre and post), the four-argument `substr` and an lvalue `substr`. `$y` is in memory when a reference was taken to it or a `tr` counted on it; for `++` a package scalar source (`our $Y`) is enough. Producer. Audit 9's S2 is this class's `tr///` member, fixed in 0b91abe8 for `tr` alone.
- When `$y` is promoted (a value, not in memory) each of these is right or refused by name ("an increment of sassign (a DefinedOr) is not yet lowered", "a four-argument substr of what is not a `my` scalar"). The refusals look at what the stack holds; a `PadAccess` or `EntryDef` of the source passes as the slot to write.
- **The verifier flags none of the 10.** It flags 1 of the 245 wires (`kb140`, `read-unversioned:my-aggregate`, a named sub reading a file-scope `my @a`), and chalk's loader refuses that program (L13).
- No WRONG in package scalars in loops, dynamic method calls, effectful builtins, may-fault division, eval joins with `local` and `$@`, loop back edges, aliasing, closures, short-circuit and ternary arms, element and slice stores, or coercions.

Four short examples:

- `my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; my $x; ($x = $y) += 5; print "$x $y\n";` prints `2 7` for perl's `7 2`.
- `my $s = $ENV{CHALK_NO_SUCH} // 'Az'; my $r = \$s; (my $t = $s)++; print "$s $t\n";` prints `Ba Az` for perl's `Az Ba`.
- `our $Y = $ENV{CHALK_NO_SUCH} // 'Az'; (my $t = $Y)++; print "$t $Y\n";` prints `Az Ba` for perl's `Ba Az`.
- `my $s = $ENV{CHALK_NO_SUCH} // 'hello'; my $r = \$s; substr(my $t = $s, 0, 1, 'J'); print "$s $t\n";` prints `Jello hello` for perl's `hello Jello`.

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk 0c4ca7760): `BASELINE.tsv` 23594 rows, WRONG 0 (counted here). With this audit's 234 rows it is 23828; I did not re-run the whole sweep. | 10 new wrong answers in 1 class (section 4). 4 valid programs stopped at run time (section 4, LOUD). |
| (2) Producer placement is mechanical | **MET as far as this audit sees** | No WRONG is a misplaced node, a missing `mem_in`, an eval edge or a loop. In each T1 wire the store or the pinned `substr` sits on the chain where perl runs the op. | T1 writes memory that perl does not write: the store lands on `$y`. As in S2 the placement is right and what the node stores to is not. |
| (3) Wire v2 | **MET** | All 245 wires are version 2 (`SoN::Verify::verify` dies otherwise; it ran over each). | The caveat of audit 9 again: the wire does not tell a `PadAccess` meant as a value from one meant as the slot an op writes (T1). |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 245 wires: 1 probe breaks a rule (`kb140`); chalk refuses it at load. | The verifier flags none of the 10 wrong wires: each threads memory correctly and stores to the wrong variable. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

Only what this audit touched.

**Value or place (Clang's lvalue-to-rvalue conversion).** Audit 9's section 2 again, in four more ops. `($x = $y) OP` operates on `$x`, the place the assignment returns. After the `sassign` the producer's stack holds what the assignment left: the source's value when `$y` is promoted, the read `PadAccess $y` (or `EntryDef $Y`) when `$y` lives in memory. Each in-place handler takes a `PadAccess` or `EntryDef` on its stack as "the slot I write". The fix for S2 (0b91abe8) taught the `tr` handler that a copy's operand is not its slot; the `++`/`--`, `op=` and `substr` handlers were not told. The `op=` handler already knows the assignment's target (`_assign_target`, `FromOptree.pm:15620`, design 3) and then prefers the stack's `PadAccess` targ to it (`:15646`).

**Translation validation.** As in audits 6 to 9: the verifier checks memory threading, and T1 threads memory correctly. Only the differential run sees it.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl 5.44 under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 245; each exits 0 with nothing on stderr |
| `SoN::Verify` over the 245 wires | 1 probe, 1 violation: `kb140`, `read-unversioned:my-aggregate` (`main::g` reads `PadAccess @a`). Chalk refuses it at load (L13). Moved to `probes/kb/unverified/`; not in chalk's set. |
| every probe has a wire | yes, 245 of 245 |
| second run of the 10 WRONG | 10 WRONG |
| `SON_NO_PROMOTE=1` on the 10 WRONG | 10 WRONG |
| chalk's `tools/audit-probes.pl` on 25 of the new rows (all LOUD, most REFUSED, some SAME) | each verdict as recorded |
| chalk `t/bootstrap/ir/audit-probe-baseline-keeps-its-comments.t` | passes |

## 4. New probes

245 programs, `kb001`-`kb245`. Each was run under perl 5.44.0 and through B::SoN, chalk T2 and `lli` (`--jit-kind=orc-lazy`) by chalk's `AuditProbe::run_all`, 4 jobs, nothing else running. The sweep is `probes/kb/_run1.log`.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| package scalars in loops `kb001`-`kb014` | 14 | 14 | 0 | 0 | 0 |
| dynamic method calls `kb015`-`kb026` | 12 | 9 | 1 | 2 | 0 |
| effectful builtins `kb027`-`kb043` | 17 | 14 | 3 | 0 | 0 |
| may-fault division `kb044`-`kb057` | 14 | 14 | 0 | 0 | 0 |
| eval joins, `local` restores, `$@` `kb058`-`kb076` | 19 | 16 | 3 | 0 | 0 |
| loop back edges `kb077`-`kb095` | 19 | 18 | 1 | 0 | 0 |
| aliasing: foreach, map, grep, `@_` `kb096`-`kb117` | 22 | 15 | 7 | 0 | 0 |
| closures over lexicals `kb118`-`kb131` | 14 | 11 | 3 | 0 | 0 |
| short-circuit and ternary arms by context `kb132`-`kb150` | 19 | 18 | 1 | 0 | 0 |
| in-place ops on copies `kb151`-`kb174` | 24 | 16 | 6 | 0 | 2 |
| element and slice stores `kb175`-`kb197` | 23 | 22 | 1 | 0 | 0 |
| string/numeric coercions `kb198`-`kb220` | 23 | 20 | 1 | 2 | 0 |
| second round `kb221`-`kb240` (T1's neighbours) | 20 | 9 | 4 | 0 | 7 |
| third round `kb241`-`kb245` (T1 promoted, lvalue substr) | 5 | 0 | 4 | 0 | 1 |
| **all** | **245** | **196** | **35** | **4** | **10** |

What the first round is aimed at, beyond its group names: package scalars carried by loops, under `local`, in recursion and in a `map`'s callee; `$o->$name`, `$o->$coderef`, `$class->new`, `can`, chains whose argument reads the object; `pop`/`shift`/`splice`/`delete`/`each`/`push`'s count, 4-arg and lvalue `substr`, `$#a =`, `keys` on a reference; division and modulus by a run-time zero inside `eval` with stores before the fault, `op=` that faults, a zero-trip loop holding a division (hoisting), a fault in a `map`; `local` on package scalars, hash and array elements across a `die`, nested `eval`, `local $@`, `$@` objects, `eval ... or next`; Fibonacci swaps, queues drained by `while (shift)`, `do`/`until`, labels, a linked list rebuilt per pass, references to a loop's `my`; writes through `$_`, `for my $x`, `grep`, `map` with `s///`, `$_[0]`, `@_[0,1]` swaps, `values`, `reverse` in a foreach, `grep` results in a foreach; closures that share, count, sort and outlive their maker; `||`/`&&`/`//`/`?:` in scalar, list, void and argument position, `||=`/`//=`/`&&=` on elements, `wantarray`; `s///`, `tr`, `chop`, `chomp`, `++`, `x=` on copies of variables in memory, of elements, through references, into package and element targets; slices on both sides, nested autovivification, `exists` that vivifies, `%h = (%h, ...)`, list assignment in scalar context; numeric strings, magic `++`, `-"foo"`, `0 but true`, `1e21`, 2**53+1, `printf` formats.

35 REFUSED, by name. B::SoN 19: T1's promoted neighbours 3 (`kb242`, `kb243`, `kb245`, "an increment of sassign"), an assignment as the target of `.=` 2, `x=` of a list, an increment of an element assignment, `||=` into an assignment, `local` on an element in an `eval` 2, `local` on a slice, a `grep` whose block writes `$_` read as a list, a foreach over what may alias whose body stores, a closure over a loop's fresh `my` 2, a run-time sort comparator, `tr` on a copy into a package or element target 2, a `chomp` of an array dereference. Chalk T2 15: `splice`, `rindex`, `sprintf %b`, `tr///d`, `s///g` with a per-match replacement, a four-argument `substr` of what is not a kept `my` scalar, a method returning a list as one value, a list-stamped value, a phi stamped `HashRef`, a `die` in an `eval` with no way out, a list assignment to a slice of `@_`, an array read whole through an element, a list perl may alias passed where a sub writes `@_` 3. Chalk's loader 1: `kb140` (L13).

4 LOUD:

| probe | program (short) | what chalk says |
|---|---|---|
| `kb017` | `my $cr = \&A::get; print $o->$cr(), "\n";` | a method named at run time by other than a plain name: stopped (audit 9's `ka073`, with a code reference) |
| `kb019` | `my $c = $o->can('get'); print $o->$c, ...` | the same (`ka073` on a package object) |
| `kb208` | `my %h; $h{a}{b}[2] = 1; print scalar(@{ $h{a}{b} }), ...` | refused at run time: an array element read through no ARRAY reference. **A store that autovivifies two levels, valid perl.** |
| `kb211` | `my $n = -$s; my $m = -$n;` with `$s = 'foo'` | unary minus of a `"-"` string: stopped |

### 4.1 The wrong class

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| T1 | An in-place op (`op=`, `++`/`--`, 4-arg or lvalue `substr`) on `($x = $y)` / `(my $x = $y)` with `$y` in memory writes `$y`; `$x` is `$y`'s old value. | 10 | producer | no: the node is placed right and stores to the wrong variable | 0 |

"Side" is where the wire first goes wrong. I read the wire of `kb156`, `kb173`, `kb234` and `kb244` and the producer code that builds each.

### 4.2 T1: an in-place op over a copy of a variable in memory (10)

```perl
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; my $x; ($x = $y) += 5; print "$x $y\n";   # perl 7 2, chalk 2 7
```

The wire of `kb156`: `PadAccess $y` (8) at the store of `$y`; `Add [8, 5]` (13); `Assign [8, 13]` (14), the store into `$y`. `$x` is bound to node 8 and has no store. The print reads node 8 for `$x` and a later read of `$y` for `$y`. `kb173` (`(my $t = $s)++`) is the same with `Increment` in place of `Add`; `kb234` (4-arg `substr`) and `kb244` (lvalue `substr`) pin a `Call substr [PadAccess $s, ...]` with `mem_out`, which chalk reads as "write `$s`".

The producer code, one place per op:

- `++`/`--`: the handler pops the operand and takes its targ when it is a `PadAccess` (`lib/SoN/FromOptree.pm:12815-12823`); the "A DEMOTED SLOT IS STORED" arm then stores into that `PadAccess` (`:13046-13059`). With a package source the `sassign` leaves an `EntryDef` of `$Y` and the `EntryDef` arm stores into `$Y` (`:12957` on). With `$y` promoted the operand is a value and the handler refuses by name (`:13087`).
- `op=`: `$inner_target` is the assignment's target (`:15620`, `_assign_target`), but `$lvalue_targ` is taken from `$inputs[0]` when that is a `PadAccess` (`:15646-15648`), and the store goes to `$inputs[0]` (`:16358-16362`). A package source is right (`kb228`): an `EntryDef` is no `PadAccess`, and `$first->targ` is used.
- Four-argument `substr`: pinned over its first operand (`:16056`, `$pin_on_control`), which is `PadAccess $s`.
- Lvalue `substr`: the `sassign` handler's lvalue `substr` arm pins `Call substr` over the 3-input substr's own string operand (`:13300-13333`), `PadAccess $s`.

| probe | program | perl | chalk |
|---|---|---|---|
| kb/kb156 | `my $y = ... // 2; my $r = \$y; my $x; ($x = $y) += 5; print "$x $y\n";` | `7 2` | `2 7` |
| kb/kb173 | `my $s = ... // 'Az'; my $r = \$s; (my $t = $s)++; print "$s $t\n";` | `Az Ba` | `Ba Az` |
| kb/kb222 | `... my $r = \$y; (my $x = $y) += 5; print "$x $y\n";` | `7 2` | `2 7` |
| kb/kb223 | `... // 6; my $r = \$y; ($p = $y) -= 1; ($q = $y) *= 2; ($s = $y) **= 2; ($t = $y) <<= 1; print "$p $q $s $t $y\n";` | `5 12 36 12 6` | `6 5 10 100 200` |
| kb/kb225 | `... // 5; my $r = \$y; my $x; ++($x = $y); print "$x $y\n";` | `6 5` | `5 6` |
| kb/kb226 | `... // 5; my $r = \$y; my $x; my $o = ($x = $y)--; print "$o $x $y\n";` | `5 4 5` | `5 5 4` |
| kb/kb229 | `our $Y = ... // 'Az'; (my $t = $Y)++; print "$t $Y\n";` | `Ba Az` | `Az Ba` |
| kb/kb234 | `... // 'hello'; my $r = \$s; substr(my $t = $s, 0, 1, 'J'); print "$s $t\n";` | `hello Jello` | `Jello hello` |
| kb/kb235 | `... // 2; my $r = \$y; for (1 .. 2) { (my $x = $y) += $_; push @o, $x } print "@o $y\n";` | `3 4 2` | `2 3 5` |
| kb/kb244 | `... // 'hello'; my $c = ($s =~ tr/l//); substr(my $t = $s, 1, 1) = 'E'; print "$s $t\n";` | `hello hEllo` | `hEllo hello` |

Neighbours that are right or refused: `$y` promoted, `($x = $y) += 5` SAME (`kb221`); `our $Y` with `+=` SAME (`kb228`); `(my $x = $a[0])++` and `($x = $h{k}) += 10` SAME or refused (`kb230`-`kb231`); a closure source refused (`kb245`); `.=`, `x=`, `||=` on an assignment refused (`kb157`, `kb227`, `kb224`, `kb238`); `chop`/`chomp`/`s///` on such a copy SAME (`kb239`, `kb240`, `kb151`, `kb153`). In chalk's lib no line has this shape (grep for `(my $x = ...) OP=`, `(...)++`, `++(...)`, `substr(my ...`).

### 4.3 Does any WRONG touch the memory model?

No. T1 is not a placement fault, a missing or wrong `mem_in`, an exceptional eval edge or a Braun loop. Each store or pinned `substr` is on the chain where perl runs the op and threads memory as the verifier asks; it writes `$y` because its operand, the read of `$y` the assignment left, is the producer's spelling of the slot to write. That is how the operand is denoted, as in S2. Chalk's lowering does what each wire says.

## 5. Recommendations, ranked

1. **T1: an in-place op on an `sassign` writes the assignment's target.** One rule for all the handlers, not one per op: where an in-place op's operand op is an `sassign` (or `padsv_store`), its slot is that op's target, never what the stack holds. `_assign_target` already finds it (`:15620`); the `op=` handler should prefer it to `$inputs[0]`'s targ (`:15646`); `++`/`--` (`:12815`, `:12957`) and both `substr` forms (`:13300`, `:16056`) should ask it, or refuse by name when the stack's `PadAccess`/`EntryDef` is not that target. S2's fix (0b91abe8) is the `tr` case of the same rule; a test across all in-place ops (`tr`, `s///`, `chop`, `chomp`, `++`, `--`, every `op=`, both `substr` forms) over `$y` promoted, `\$y`, a counting `tr`, `our $Y` would hold it.
2. `kb208`: a two-level autovivifying store `$h{a}{b}[2] = 1` is stopped at run time in chalk.
3. Still open from audit 9: `$o->$m()` with `$m` a code reference or from `can` is stopped (`kb017`, `kb019`, `ka073`); `-$s` of a `"-"` string is stopped (`kb211`).

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over, counted.
- Chalk's loader port against the verifier graph by graph, `ScanAgree` and `WalkCount` were not run (audit 9 ran them). Chalk's `wire-verify.t` and `audit-probes.t` were not run over the whole set; the new rows came from the same harness, and 25 of them were re-checked with `tools/audit-probes.pl`.
- Chalk's lowering was not traced. "Side: producer" rests on four wires and the producer code that builds them.
- The 245 were not run at older heads. Whether T1 is older than audit 9 is not known; S2 (its `tr` member) was.
- The probes are hand-written, about fifteen per area. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
