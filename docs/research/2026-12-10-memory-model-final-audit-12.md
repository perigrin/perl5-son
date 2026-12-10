# Twelfth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-10)

Producer worktree `a12-p`, branch `audit-12`, a24f2724 (audit 11's U1/U2 fixed, ff848d41). Chalk worktree `a12-c`, branch `audit-12-c`, 4d84c82ee. No code was changed. The commits are this file, 83 probes in `docs/research/son-ir-audit-2026-11-19/probes/kd/` (the 77 WRONG and, in `unverified/`, six whose wires break a verifier rule), one README paragraph and one memory note here; and in chalk the other 393 probes as `t/data/audit-probes/kd*.pl` with their `BASELINE.tsv` rows. It follows the eleven final audits; read `2026-12-10-memory-model-final-audit-11.md` first.

**This audit ran on Opus, at the owner's request, in place of the usual Fable audit.** It is small, as audits 9 to 11 were: 476 hand-written probes, no generator.

## Verdict

**The gates hold. 476 new probes found 77 silent wrong answers in two producer classes, V1 and V2. Both are in the memory model: V1 puts a store through a foreach alias at the end of the pass, after reads of the same variable by its name; V2 sends an `s///`, a `tr///` (and, on `($field = SRC)`, `chop`, `chomp`, an `op=`, a list match or a call writing `$_[0]`) to a pad slot that is not the class field, so the field is never written. The verifier flags none of the 77. Neither shape is in chalk's lib.**

- 476 new short programs: SAME 245, REFUSED 153, LOUD 1, WRONG 77 (16.2%). First round, 212 programs aimed at every remaining consumer of an lvalue-ish operand and at splice, `wantarray`, string increment, `each`/`delete`, element references, `local` on elements, nested stores: **0 wrong**. Second round, 80 programs (chalk lib's `local $b->{k}`, closure, `state` and field targets, `map { (my $t = $_) ... }`, `@_` aliasing): 3 wrong. Rounds three to six, 184 written around those three: 74 wrong.
- All 77 were run three times (twice as here, once with `SON_NO_PROMOTE=1`) and were WRONG each time. Each of the 476 was run under perl 5.44 with six hash seeds and gave one answer, exit 0, nothing on stderr.
- **V1 (39): a foreach (or `map`) over an item that is an assignment, an `op=` or a `++` into a `my` scalar -- `for my $e (my $x = SRC)`, `for (my $x = $h{k}) { s/^\s+// }`, `for my $e ($x = $h{k})`, `for my $e (++$x)` -- is a copy written back at the end of the pass.** Inside the body a read of `$x` by name after a store through `$e`/`$_` sees `$x` from before the store, a store by name is not seen through `$e`, and a `last` skips the write-back. After a pass that runs to its end `$x` is right, which is why audit 11's foreach-over-an-assignment probes were SAME: they print after the loop. The same shape over a plain `$x` is refused by T2; over an assignment the item is a place and T2 lowers it. Producer.
- **V2 (38): a class field as the subject of `s///` or `tr///` -- `field $n = 'ab'; method m { $n =~ s/a/A/; $n }` -- is not written (25, V2a); and an in-place op on `($n = SRC)` with `$n` a field -- `chop`, `chomp`, `+= -= *= **=`, `.= $v`, a list-context match, a sub writing `$_[0]` -- loses its store or result (13, V2b).** `.= 'z'` and `++` on `($n = SRC)` are SAME (audit 11's `_its_target` path). Producer.
- **The verifier flags none of the 77.** It flags 6 of the 476 wires (`kd010`, `kd012`, `kd320`: a `return` inside a foreach over a `my` copy leaves an Assign no Return reaches; `kd380`, `kd396`, `kd442`: a FieldAccess read at no memory version), and chalk's loader refuses each (L4, L13).
- No WRONG in the first round: no consumer of `($x = SRC)`, `(my $x = SRC)`, `($x .= ...)`, `(++$x)`, `(local $x = ...)`, `($h{k} = ...)` over a `my` (in memory or not), `our`, element, deref, `$_[0]`, closure or `state` target writes the source any more; `splice` (20 probes) is all REFUSED by T2; `wantarray`, string increment, `each`/`delete` in loops, references to elements kept across stores, `local` on elements and slices (chalk lib's `local $b->{depth} = ...` included), nested stores and autovivification are SAME or refused by name.

Four short examples:

- `my %h = (k => ' ab '); for (my $x = $h{k}) { s/^\s+//; s/\s+$//; print "[$x]" } print "[$h{k}]\n";` prints `[ ab ][ ab ]` for perl's `[ab][ ab ]`.
- `my %h = (k => 'ab'); my $x; for my $e ($x = $h{k}) { $e .= 'z'; if ($x eq 'abz') { print "y\n" } else { print "n\n" } }` prints `n` for perl's `y`.
- `use v5.38; use experimental 'class'; class P { field $n = 'ab'; method m { $n =~ s/a/A/; $n } } print P->new->m, "\n";` prints `ab` for perl's `Ab`.
- `... class P { field $n = 1; method m ($v) { ($n = $v) += 2; $n } } print P->new->m(5), "\n";` prints `5` for perl's `7`.

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk 4d84c82ee): `BASELINE.tsv` 24062 rows, WRONG 0 (counted here). With this audit's 393 rows it is 24455; I did not re-run the whole sweep. | 77 new wrong answers in 2 classes (section 4). |
| (2) Producer placement is mechanical | **NOT MET for V1** | No WRONG is a missing `mem_in`, an eval edge or a Braun loop. | V1: the store through a `my` foreach iterator is placed at the pass's end (the iterator is a copy written back), after the body's reads of the aliased variable by name. V2: the store is on the chain where perl runs the op, into a place that is not the field. |
| (3) Wire v2 | **MET** | All 476 wires are version 2 (`SoN::Verify::verify` ran over each). | Audit 9's caveat again: the wire does not tell a read meant as a value from one meant as the place an op writes (V2: a `PadAccess $n` stands for the field). |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 476 wires: 6 probes break a rule; chalk refuses each at load. | The verifier flags none of the 77: V1 threads a correct chain in the wrong order for perl's alias; V2 writes a `PadAccess` named like the field, a slot nothing reads. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

Only what this audit touched.

**Aliasing as copy-in/copy-out (Ada's `in out`, Fortran's value-result).** V1 is the textbook difference between value-result and reference passing: the two agree only when nothing reads the actual by another name while the formal is live. The producer keeps a `my` iterator a copy written back each pass, and its stale-alias rule (`FromOptree.pm:6880-6943`) demotes the iterator to its element only when the body stores an item *by name*; the reverse direction (store through the alias, read by name) and an item that is an assignment (`_handed_on_leaves` of a `sassign` is the `sassign`, not its target) are not seen. Audit 11's lesson, a fourth time: the rule asks the op on the stack, not the assignment's target.

**Translation validation.** As in audits 6 to 11: the verifier checks memory threading, and V1/V2 thread memory as the rules ask. Only the differential run sees them.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl 5.44 under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 476; each exits 0 with nothing on stderr |
| `SoN::Verify` over the 476 wires | 6 probes, 12 violations: `kd010` `kd012` `kd320` (control-fork, control-sink, write-unreachable: a `return` inside a foreach over `(my $x = $_[0])`), `kd380` `kd396` `kd442` (`read-unversioned:field`). Chalk refuses each at load (L4, L13). Moved to `probes/kd/unverified/`; not in chalk's set. |
| every probe has a wire | yes, 476 of 476 |
| second run of all 476 | the same verdicts |
| `SON_NO_PROMOTE=1` on the 77 WRONG | 77 WRONG |
| chalk's `tools/audit-probes.pl` on the 393 new rows | each verdict as recorded (section 6) |
| chalk `t/bootstrap/ir/audit-probe-baseline-keeps-its-comments.t` | passes |

## 4. New probes

476 programs, `kd001`-`kd476`. Each was run under perl 5.44.0 and through B::SoN, chalk T2 and `lli` (`--jit-kind=orc-lazy`) by chalk's `AuditProbe::run_all`, 4 jobs, nothing else running. The sweep is `probes/kd/_run1.log`.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| every consumer of an lvalue-ish operand `kd001`-`kd085` | 85 | 61 | 24 | 0 | 0 |
| `splice` `kd086`-`kd105` | 20 | 0 | 20 | 0 | 0 |
| `wantarray` and what a sub returns in scalar context `kd106`-`kd125` | 20 | 10 | 10 | 0 | 0 |
| string increment `kd126`-`kd135` | 10 | 9 | 1 | 0 | 0 |
| `each`/`delete` during iteration `kd136`-`kd147` | 12 | 8 | 4 | 0 | 0 |
| references to elements kept across stores `kd148`-`kd161` | 14 | 11 | 3 | 0 | 0 |
| `local` on elements and slices `kd162`-`kd174` | 13 | 4 | 9 | 0 | 0 |
| nested data stores `kd175`-`kd197` | 23 | 19 | 4 | 0 | 0 |
| aliases through `map`/`grep`/`sort`/`@_` `kd198`-`kd212` | 15 | 10 | 5 | 0 | 0 |
| second round: chalk lib's `local $b->{k}` `kd213`-`kd229` | 17 | 10 | 7 | 0 | 0 |
| second round: closure/`state`/field targets, copies in `map`, `@_` `kd230`-`kd292` | 63 | 44 | 16 | 0 | 3 |
| third round (V1/V2's neighbours) `kd293`-`kd345` | 53 | 19 | 19 | 0 | 15 |
| fourth round `kd346`-`kd400` | 55 | 15 | 12 | 0 | 28 |
| fifth round `kd401`-`kd444` | 44 | 14 | 10 | 0 | 20 |
| sixth round (field ops with no assignment) `kd445`-`kd476` | 32 | 11 | 9 | 1 | 11 |
| **all** | **476** | **245** | **153** | **1** | **77** |

What the first round is aimed at, beyond its group names: as the operand of `.=` (constant and variable), `+= **= <<= x=`, `|.= ^.=`, `||= &&= //=`, `++`/`--`, `chop`/`chomp` (of a list assignment too: `chomp(my ($x, $y) = ...)`, `chomp(my @l = @a)`), `s///`, `tr`, 4-argument and lvalue `substr`, `pos`, `\(...)` (single and list), a foreach (`$_` and `my`), `map`/`grep`, a sub writing `$_[0]`: `($x = SRC)`, `(my $x = SRC)`, `($x ||= SRC)`, `($x //= SRC)`, `($x &&= SRC)`, `(local $Y = SRC)`, `(local $_ = SRC)`, `($h{j} = SRC)`, `($a[1] = SRC)`, `(($x = SRC) = SRC2)`, `($x = $y = SRC)`, `(($c ? $x : $y) = SRC)`, `($x .= SRC)`, `(++$h{k})`, `($a[0] .= ...)`; SRC a `my` in memory, `our`, an element, a hash-ref element, `$$r`, `$r->[0]`, `$_[0]`, a closure variable, a class field. Then `splice` in the forms chalk's lib uses (`my @t = splice @in, 0, N`, `while (my ($k, $v) = splice @c, 0, 2)`, `splice @pass, N`, `? (splice @args, 1, 1) : undef`) and with element references kept; `wantarray` in eleven contexts and nineteen list-returning sub tails in scalar context; magic `++` on `Az zz a9 Zz 9z '' a1b 1e3 ' 1' zz99`, through a reference, in a loop of 702; `each`/`delete`, `each @a`, `delete local`, `delete $a[i]`, a deleted element's reference; references across `@a = ...`, `%h = ()`, `shift`, `unshift`, `$#a = -1`, `reverse`, `sort`, `local $a[0]`; `local` on hash, array, slice, nested and reference elements, in loops, with a reference to the localized slot; `push @{$h{...}}`, counting hashes, matrices, `//=`/`||=` memos, shallow copies, slices through a deref; foreach over `($h{k}, $h{k})`, `(@a, @a)`, `$$x`, `split`, `sort`, `grep`, `map`, `\(@a)` slices, `@_` through `&g`, `goto &g`, `g(@_)`, `f(%h)`, `f(keys %h)`, element autovivification by a call.

153 REFUSED, by name. B::SoN 41 at the top level and 23 more inside a called sub (the loader's "refused in its module"): among them `s///` on an element, deref or assignment 10, `chop`/`chomp` of an element, a deref, a field or an assignment not into a `my` 6, a foreach that may reshape its array 5, `||=`/`&&=`/`//=` into what is not a lexical or an element 4, an in-place op or a `$_[0]` write on an assignment into helem, aelem, rv2sv or a `?:` 7, a foreach over what a call returns as aliases 3, `x=` of a list 3, `local` on elements and slices 4, an assignment to a `my` kept in no memory as a foreach item 2, `||=`/`&&=` whose result is modified 2, and one each of `delete local`, `goto &g`, `@_` iterator writes, `last` in a loop body, a `state` with no initialiser, a reference to a foreach iterator. Chalk T2 83: `splice` 19, a scalar deref through a reference T2 does not make 7, a four-argument `substr` 7 and `pos` 3 of what is not a kept `my`, a `PadAccess` alias (the plain-`$x` neighbour of V1) 6, a `local` of an element 10, a list-returning sub as one value 5, a list perl may alias passed where a sub writes `@_` 5, a store through an element not made a container 3, and 18 others named once or twice. Loader 6: the six unverified wires.

One LOUD: `kd469`, `field $n = 'a b'; ... $n =~ s/\s+//g while $n =~ /\s/;` -- under V2 the field never changes, so the loop would not end; lli crashes ("PLEASE submit a bug report") instead of timing out. It is V2's, not a separate class.

### 4.1 The wrong classes

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| V1 | A foreach or `map` whose list item is an assignment, `op=` or `++` into a `my` scalar (`for my $e (my $x = SRC)`, `for (my $x = SRC)`, `for my $e ($x = SRC)`, `for my $e (++$x)`): the body's store through the alias reaches `$x` only at the pass's end, so a read of `$x` in the body sees the old value, a store to `$x` by name is not seen through the alias, and `last` loses the store. | 39 | producer | yes: the alias's store is placed after reads perl makes after it | 0 |
| V2 | A class field written by `s///`/`tr///` (V2a, 25), or by `chop`/`chomp`/`op=`/a list match/a `$_[0]` write on `($field = SRC)` (V2b, 13): the op's subject or slot is a `PadAccess` of the field's pad index (or a rebinding of it), not the field; the field keeps its value. | 38 | producer | yes: the store names a location that is not the field | 0 |

"Side" is where the wire first goes wrong. I read the wires of `kd293`, a hand variant of `kd411`, `kd325`, `kd395`, `kd394` and `kd445`, and the producer code that builds each.

### 4.2 V1: a foreach over an assignment into a `my` (39)

```perl
my $x; for my $e ($x = $ENV{N} // 'ab') { $e .= 'z'; print "$x\n" }   # perl abz, chalk ab
```

The wire: `Assign [PadAccess $x, DefinedOr]` (9) stores `$x`; the loop's list is `ArrayLiteral [PadAccess $x place=true]` (12); the pass reads the element `Subscript [12, i]` (25) and makes `Concat [.., "z"]` (28); the `Print` reads `PadAccess $x` at the loop head's memory Phi (13); the store `Assign [Subscript [12, i], Concat]` comes **after** the `Print` (`^Print`, `mem_in` the head Phi). The chain is one version per effect and the verifier passes it; the store is at the pass's end because the iterator is a copy written back (`lib/SoN/FromOptree.pm:20228-20231`, `:20290-20297`: "nothing is written back at the pass's end" only for a demoted iterator).

The producer code: the stale-alias rule in `_refuse_aliased_call_list` (`lib/SoN/FromOptree.pm:6880-6943`) demotes the iterator (so it is the element, written where the store runs) only when the body stores an item **by its name** (`@stores`, `:6876-6877`, leaves out the iterator's own location) and the item's leaf is `padsv`/`gvsv`/an element/an aggregate (`$stale`, `:6889-6911`). An item that is an assignment hands on its `sassign` (`_handed_on_leaves`, `:28737`), which no arm of `$stale` matches, so even the by-name direction is missed (`kd356`, `kd357`, `kd408`); and a store through the alias with a read by name (`kd293`, `kd411`) is no rule's. Over a plain `$x` the wire is wrong too (the read is the pre-loop value), but T2 refuses that "PadAccess" alias; over an assignment the item is a `place=true` PadAccess and T2 lowers it. `$_` as the iterator is the same (`kd346`-`kd351`, `kd418`, `kd419`).

| probe | program | perl | chalk |
|---|---|---|---|
| kd/kd293 | `for my $e (my $x = $ENV{CHALK_NO_SUCH} // 'ab') { $e .= 'z'; print "$x\n" }` | `abz` | `ab` |
| kd/kd255 | `for my $e (my $x = $h{k}) { $e .= 'z'; print "$x " } print "$h{k}\n";` | `abz ab` | `ab ab` |
| kd/kd295 | `... { $e =~ s/a/A/; print "$x " }` | `Ab ab` | `ab ab` |
| kd/kd296 | `(k => 4) ... { $e++; print "$x " }` | `5 4` | `4 4` |
| kd/kd297 | `... { chop $e; print "$x " }` | `a ab` | `ab ab` |
| kd/kd298 | `my $s = ...; for my $e (my $x = $s) { $e .= 'z'; print "$x " }` | `abz ab` | `ab ab` |
| kd/kd313 | `for ((my $x = $h{k})) { $_ .= 'z'; print "$x " }` | `abz ab` | `ab ab` |
| kd/kd321 | `my $x; for my $e ($x = $h{k}) { last if $e .= 'z' } print "$x\n";` | `abz` | `ab` |
| kd/kd346 | `for (my $x = $h{k}) { s/^\s+//; s/\s+$//; print "[$x]" }` | `[ab][ ab ]` | `[ ab ][ ab ]` |
| kd/kd347 | `for (my $x = $s) { s/a/A/; print "$x " }` | `Ab ab` | `ab ab` |
| kd/kd348 | `for (my $x = $ENV{...} // 'ab') { $_ .= 'z'; print "$x\n" }` | `abz` | `ab` |
| kd/kd349 | `for (my $x = $h{k}) { tr/a/A/; print "$x " }` | `Ab ab` | `ab ab` |
| kd/kd350 | `for (my $x = $h{k}) { $_ = 'Q'; print "$x " }` | `Q ab` | `ab ab` |
| kd/kd351 | `for (my $x = $h{k}) { $_++; print "$x " }` | `5 4` | `4 4` |
| kd/kd355 | `for my $e (my $x = 'ab') { $e .= 'z'; print "$x\n" }` | `abz` | `ab` |
| kd/kd356 | `for my $e (my $x = $h{k}) { $x .= 'y'; print "$e " }` | `aby ab` | `ab ab` |
| kd/kd357 | `for my $e (my $x = $h{k}) { $e .= 'z'; $x .= 'y'; print "$e $x " }` | `abzy abzy ab` | `abz aby ab` |
| kd/kd358 | `for my $e (my ($x) = $h{k}) { $e .= 'z'; print "$x " }` | `abz ab` | `ab ab` |
| kd/kd361 | `... { $e =~ s/a/A/ for 1; print "$x " }` | `Ab` | `ab` |
| kd/kd364 | `... { chomp $e; $e .= 'z'; print "$x " }` | `abz` | `ab` |
| kd/kd366 | `... { $e .= 'z'; print length($x), "\n" }` | `3` | `2` |
| kd/kd367 | `... { $e .= 'z' if 1; print "$x\n" }` | `abz` | `ab` |
| kd/kd368 | `my $r = \$s; for my $e (my $x = $s) { $e .= 'z'; print "$x " }` | `abz ab` | `ab ab` |
| kd/kd369 | `our $Y = ...; for my $e (my $x = $Y) { $e .= 'z'; print "$x " }` | `abz ab` | `ab ab` |
| kd/kd370 | the same in a closure over `my $c` | `abz ab` | `ab ab` |
| kd/kd372 | `my $n = 0; for my $e (my $x = $h{k}) { $n++; $e .= $n; print "$x\n" }` | `ab1` | `ab` |
| kd/kd401 | `my $x; my @o = map { $_ .= 'z'; $x } ($x = $h{k});` | `abz` | `ab` |
| kd/kd404 | `my $x = 1; for my $e (++$x) { $e *= 10; print "$x\n" }` | `20` | `2` |
| kd/kd405 | `my $x = 'p'; for my $e ($x .= 'q') { $e .= 'z'; print "$x\n" }` | `pqz` | `pq` |
| kd/kd408 | `my $x; for my $e ($x = $h{k}) { $x .= 'y'; print "$e\n" }` | `aby` | `ab` |
| kd/kd411 | `my $x; for my $e ($x = $h{k}) { $e .= 'z'; my $l = length $x; print "$l\n" }` | `3` | `2` |
| kd/kd412 | `... { $e .= 'z'; if ($x eq 'abz') { print "y\n" } else { print "n\n" } }` | `y` | `n` |
| kd/kd415 | `my $x; my $r = \$x; for my $e ($x = $h{k}) { $e .= 'z'; print "$$r\n" }` | `abz` | `ab` |
| kd/kd418 | `my @a = ('ab'); my $x; for ($x = $a[0]) { s/a/A/; print "$x\n" }` | `Ab` | `ab` |
| kd/kd419 | `for (my $x = $a[0]) { s/a/A/; my $t = $x; print "$t\n" }` | `Ab` | `ab` |
| kd/kd420 | `my $x; for my $e ($x = $h{k}) { $e = 'Q'; print "$x\n" }` | `Q` | `ab` |
| kd/kd421 | `my $x; for my $e (my $y = $x = $h{k}) { $e .= 'z'; print "$x $y\n" }` | `ab abz` | `ab ab` |
| kd/kd423 | `my $x; for my $e ($x = $h{k}) { chop $e; print "$x\n" }` | `a` | `ab` |
| kd/kd424 | `my $x; for my $e ($x = $h{k}) { $e =~ tr/a/A/; print "$x\n" }` | `Ab` | `ab` |

Neighbours that are right or refused: the same loops reading `$x` after the loop (`kd007`, `kd008`, `kd013`, `kd014`, `kd294`, `kd299`-`kd301`, `kd306`, `kd307`); items into `our $X`, `$o{x}`, `local $Y` (`kd403`, `kd406`, `kd407`, `kd309`, `kd310`); several items (`kd256`, `kd323`, `kd409`, `kd417`); a plain `$x` item (T2 refuses, `kd303`, `kd410`); a `return` in the pass (`kd010`, `kd012`, `kd320`: unverified); `substr` through the alias (T2 refuses, `kd362`, `kd363`, `kd422`).

In chalk's lib no foreach's list is an assignment or a `my` (grep for `for (my $x = ` and `for my $e (... = ` finds C-style `for (my $i = 0; ...)` loops only).

### 4.3 V2: a class field as an in-place op's subject (38)

```perl
use v5.38; use experimental 'class';
class P { field $n = 'ab'; method m { $n =~ s/a/A/; $n } } print P->new->m, "\n";   # perl Ab, chalk ab
```

The wire of `kd445`: `PadAccess $n` (2, at MemStart); `RegexSubst [2]` (3, `mem_out`) -- a store into the pad slot `$n`; the return reads `FieldAccess` (4) at version 3. The field is never written; the s/// works on a pad slot that holds nothing, so `s///g` counts 0 (`kd448`), `if ($n =~ s///)` is false (`kd468`), `s///r` gives the empty string (`kd449`), and a `s/// while` loop never ends (`kd469`, LOUD).

The producer code (`lib/SoN/FromOptree.pm`):

- V2a, `s///`: `_subst_target` makes `PadAccess targ => $targ` for an op's targ (`:27576-27582`) whatever the pad name is; a field's pad name is `is_field` and every read of it is `_make_pad_or_field` (`:26896`), a `FieldAccess`. On `($n = SRC) =~ s///` the `sassign` arm (`:27496-27498`) returns the field's targ with "no name to store through" -- it rebinds the walk's name, which no field read consults.
- V2a, `tr///`: the same `PadAccess` for the targ (`:8405-8409`); on `($n = SRC) =~ tr///` `_assigned_my_targ` gives the field's targ and the store is a rebinding of it (`:8436-8445`).
- V2b, `chop`/`chomp` of `($n = SRC)`: the slot is a bare `PadAccess` of the targ (`:27064-27065`). `op=`: `_copy_slot_targ` (`:19465`) accepts the field (`_assigned_my_targ`, `:19457`, checks only `padsv` and a targ); `_pad_slot` (`:19493`) makes a `FieldAccess` with no memory version, which the binop reads as the old value and does not store (`kd395`: `Add [FieldAccess, 2]` floats). A list-context match on `($n = SRC)` gives the field's value as its list (`kd394`: `ArrayLiteral [FieldAccess]`, the `RegexMatch` floats).

`.= 'z'` (a multiconcat, `kd238`) and `++` (`kd240`) on `($n = SRC)`, and `$n .= ...`, `$n++`, `$n += 2` on the field, are SAME.

| probe | program (inside `class P { ... }`) | perl | chalk |
|---|---|---|---|
| kd/kd445 | `field $n = 'ab'; method m { $n =~ s/a/A/; $n }` | `Ab` | `ab` |
| kd/kd446 | `field $n = 'ab'; method m { $n =~ tr/a/A/; $n }` | `Ab` | `ab` |
| kd/kd447 | `method m { $n =~ s/a/A/; } method g { $n }` | `Ab` | `ab` |
| kd/kd448 | `field $n = 'aab'; my $c = $n =~ s/a/A/g; "$c $n"` | `2 AAb` | ` aab` |
| kd/kd449 | `my $r = $n =~ s/a/A/r; "$r $n"` | `Ab ab` | ` ab` |
| kd/kd468 | `if ($n =~ s/a/A/) { return $n } 'no'` | `Ab` | `no` |
| kd/kd471 | `my $c = ($n =~ tr/a//); "$c $n"` | `1 ab` | `0 ab` |
| kd/kd472 | `field $n :param = 'ab'; $n =~ s/a/A/` with `n => 'xa'` | `xA` | `xa` |
| kd/kd473 | `field $n :reader = 'ab'; method m { $n =~ s/a/A/ }` | `Ab` | `ab` |
| kd/kd474 | `my $f = sub { $n =~ s/a/A/ }; $f->(); $n` | `Ab` | `ab` |
| kd/kd475 | `ADJUST { $n =~ s/a/A/ }` | `Ab` | `ab` |
| kd/kd377 | `$n = $v; $n =~ s/a/A/; $n` | `Ab` | `ab` |
| kd/kd441 | `$n = $v; $n += 2; $n =~ s/7/S/; $n` | `S` | `7` |
| kd/kd325 | `($n = $v) =~ s/a/A/; $n` | `Ab` | `ab` |
| kd/kd239 | `($n = $$r) =~ s/a/A/; $n` | `Ab ab` | `ab ab` |
| kd/kd324 | `($n = $h->{k}) =~ s/a/A/; $n` | `Ab ab` | `ab ab` |
| kd/kd328 | `($n = $v) =~ tr/a/A/; $n` | `Ab` | `ab` |
| kd/kd378 | `($n = $v) =~ y/a-z/A-Z/; $n` | `AB` | `ab` |
| kd/kd333 | `($n = $v) =~ s/a/A/; $self` then `->n` | `Ab` | `ab` |
| kd/kd337 | `($n = $v) =~ s/a/A/r` | `Ab` | `` |
| kd/kd374 | `($n = $v) =~ s/a/A/; my $t = $n; $t` | `Ab` | `ab` |
| kd/kd375 | `field $n = 'q'; my $c = ($n = $v) =~ s/a/A/g; "$c $n"` | `2 AAb` | ` aab` |
| kd/kd376 | `method m { ($n = $v) =~ s/a/A/; } method g { $n }` | `Ab` | `ab` |
| kd/kd381 | `($n = $v) =~ s/a/A/r . "\|$n"` | `Ab\|ab` | `\|ab` |
| kd/kd400 | `field $o = 'q'; ($n = $o) =~ s/q/Q/; "$n $o"` | `Q q` | `q q` |
| kd/kd326 | `chop($n = $h->{k}); $n` | `a ab` | `ab ab` |
| kd/kd242 | `($n = $h->{k}) =~ tr/a/A/; chop($n = $h->{k}); $n` | `a ab` | `ab ab` |
| kd/kd327 | `chomp($n = $v); $n` with `"ab\n"` | `ab\|` | `ab\n\|` |
| kd/kd379 | `chop($n = $v); chop($n = $v); $n` | `ab` | `abc` |
| kd/kd395 | `field $n = 1; ($n = $v) += 2; $n` | `7` | `5` |
| kd/kd428 | `($n = $v) -= 2; $n` | `3` | `5` |
| kd/kd429 | `($n = $v) *= 2; $n` | `10` | `5` |
| kd/kd440 | `($n = $v) **= 2; $n` | `9` | `3` |
| kd/kd430 | `($n = $v) .= $v; $n` | `abab` | `ab` |
| kd/kd394 | `my @m = ($n = $v) =~ /(.)(.)/; "@m $n"` | `a b ab` | `ab ab` |
| kd/kd432 | `my ($a) = ($n = $v) =~ /(b)/; "$a $n"` | `b ab` | `ab ab` |
| kd/kd433 | `my $c = () = ($n = $v) =~ /./g; "$c $n"` | `2 ab` | `1 ab` |
| kd/kd332 | `main::g($n = $v); $n` with `sub g { $_[0] .= 'z' }` | `abz` | `ab` |

Neighbours that are right or refused: `(my $x = $field) .=`, `\($t = $field)`, `(my $x = $field) =~ s///` (`kd061`-`kd063`; `kd400`'s source side); `$n .= 'z'`, `$n++`, `$n x= 2`, `$n ||= ...`, `$n //= ...`, `$n **= 2`, `s/// for @l` over an array field, `tr` on a hash field's element, `map { s/// } $n` (`kd457`-`kd465`: SAME, but `$l[0] =~ s///` refused, `kd464`); `chop $n`, `chomp $n` refused ("a chomp/chop whose subject is a FieldAccess", `kd329`, `kd476`); `substr`/`pos`/`\$n` refused by T2.

In chalk's lib (112 files declare fields) no field is the subject of `s///`, `tr///`, `chop`/`chomp`, nor the target of an assignment used as an operand (grep per file for each field's name).

### 4.4 Does any WRONG touch the memory model?

Yes, both. V1 is placement: the store through a `my` foreach iterator is put on the chain at the pass's end, after effects perl runs after it; the order is wrong, not the threading. V2 is location: the store is on the chain where perl runs it but names a `PadAccess` slot (or rebinds a name) for a variable that lives in the object; the field's memory is never written. Neither is a missing `mem_in`, an eval edge or a loop. The verifier checks that each effect is threaded, and each is.

## 5. Recommendations, ranked

1. **V2: a field targ is a field everywhere.** Every handler that makes a `PadAccess` from an op's targ -- `_subst_target` (`:27576`), `tr` (`:8405`), `chop`/`chomp` (`:27064`), and the "rebind the `my`" arms (`:27496`, `:8436`) -- should go through `_make_pad_or_field` (store with a `FieldAccess` at the memory version), or refuse by name; `_assigned_my_targ` (`:19457`) should not answer a field's targ as a `my`. A grep for `make('PadAccess'` with a targ from `$op->targ` finds the set. Probe every in-place op on a field and on `($field = SRC)`.
2. **V1: a foreach over an assignment into a `my` is an alias of that `my`.** Either demote the iterator (the element written where the store runs) whenever the body writes it and an item's variable -- through `_its_target` for an assignment item -- is read or written by name in the body, or refuse by name as T2 does for a plain `$x`. `_handed_on_leaves`/`$stale` should resolve an assignment item to its target (audit 11's lesson again). Probe both directions, `$_` and `my` iterators, `map`/`grep`, and `last`.
3. `splice` is refused by T2 in all 20 probes that use it (chalk's lib uses `splice`); audit 11's still-open items stand (`kb017`, `kb019`, `ka073`, `kb211`, `kb208`).

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over, counted.
- Chalk's `wire-verify.t` and `audit-probes.t` were not run over the whole set; the 393 new rows came from the same harness and were re-run with `tools/audit-probes.pl` by name.
- Chalk's lowering was not traced. "Side: producer" rests on the wires named in 4.1 and the producer code that builds them.
- The 476 were not run at older heads. Whether V1 and V2 are older than audit 11's fix is not known (V2a does not touch an assignment and is likely as old as field support).
- The probes are hand-written, about ten per area. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
