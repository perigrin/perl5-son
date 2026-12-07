# Ninth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-07)

Producer worktree `f8-m-p`, branch `f8-m`, 64c4445b. Chalk worktree `f8-m-c`, branch `f8-m-c`, ab3a0807f. No code was changed. The commits are this file, 13 probes in `docs/research/son-ir-audit-2026-11-19/probes/ka/` (the 12 WRONG and, in `unverified/`, one whose wire breaks a verifier rule), one README line and one memory note here; and in chalk (2571de143) the other 152 probes as `t/data/audit-probes/ka*.pl` with their `BASELINE.tsv` rows. It follows the eight final audits; read `2026-12-04-memory-model-final-audit-8.md` first.

**This audit ran on Opus, at the owner's request, in place of the usual Fable audit.** The owner also asked for it to be smaller than before and aimed at what chalk's own lib uses. It is 165 probes, not audit 8's 10831, and no generator was used.

## Verdict

**The gates hold. 165 new probes, aimed at the op shapes and idioms of chalk's lib, found 12 silent wrong answers in two classes. Neither is in the memory model. One of them is in chalk's own lib, four times.**

- 165 new short programs: SAME 109, REFUSED 41, LOUD 3, WRONG 12 (7.3%). First round, 150 programs aimed at chalk's lib: 2 wrong (1.3%). Second round, 15 written around those two: 10 wrong.
- All 12 were run three times (twice as here, once with `SON_NO_PROMOTE=1`) and were WRONG each time. Each probe was run under perl with six hash seeds and gave one answer.
- **S1 (6): an arm of `//`, `||` or `&&` that is the empty list, in list context, is one `undef`.** `my $r = [$x // ()]` has one element for perl's none. Chalk's lib writes `join('|', $self->operation, ( $flavor // () ), $self->_serialize_inputs())` in `Chalk::IR::Node::BitAnd`, `BitOr`, `BitXor` and `Complement` (line 17 or 20): compiled by chalk, it gives `BitAnd||...` for perl's `BitAnd|...` when there is no flavor (probe `ka161`, that line with its neighbours). Producer.
- **S2 (6): `(my $t = $s) =~ tr/a-z/A-Z/` when `$s` lives in memory transliterates `$s`, and `$t` gets the count.** `$s` is in memory when an earlier `tr` counted on it, a reference was taken to it, or a `tr` wrote it. Producer. Not in chalk's lib (no `(my $x = ...) =~ tr` there).
- **The verifier flags neither class.** It flags 1 of the 165 wires (`ka145`), in `List::Util`'s own Perl subs, and chalk refuses that program by name.
- 39 op shapes that chalk's lib uses were in neither the corpus nor the probes (the census in the scratchpad's `cov/keys/`). The first round aimed one or more probes at each. Counted with my own op walker, which sees the main program and named subs only, 8 of the 39 keys are hit exactly (`chr:38:1`, `concat:14:2`, `cond_expr:38:1`, `dor:38:1`, `nbit_and:14:0`, `rename:5:2`, `rv2av:47:3`, `unpack:6:2`); the census tool itself was not re-run.

Four short examples:

- `my $r = [$ENV{CHALK_NO_SUCH} // ()]; print @$r ? "full\n" : "empty\n";` prints `full` for perl's `empty`.
- `my $x = $ENV{CHALK_NO_SUCH} // 1; my @b = ($x && ()); print scalar(@b), "\n";` prints `1` for perl's `0`.
- `package N { ... sub key { my $self = shift; my $flavor = $self->{flavor}; return join('|', 'BitAnd', ( $flavor // () ), 'in') } }` gives `BitAnd||in` for perl's `BitAnd|in`.
- `my $s = $ENV{CHALK_NO_SUCH} // "hello"; my $c = ($s =~ tr/l//); (my $t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";` prints `HELLO 5` for perl's `hello HELLO`.

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk ab3a0807f): `BASELINE.tsv` 23430 rows, WRONG 0 (counted here). With this audit's 152 rows it is 23582 rows; I did not re-run the whole sweep. | 12 new wrong answers in 2 classes (section 4). 3 valid programs stopped at run time (section 4, LOUD). |
| (2) Producer placement is mechanical | **MET as far as this audit sees** | No WRONG is a misplaced node, a missing `mem_in`, an eval edge or a loop. In S2's wire the `Transliterate` sits on the chain where perl runs it (`mem_in` the store before it, `mem_out` read by the print); its operand is the wrong thing (section 4.2). | S2 writes memory that perl does not write: the store lands on `$s`. The placement is right; what the node stores to is not. |
| (3) Wire v2 | **MET** | All 165 wires are version 2 (`SoN::Verify::verify` dies otherwise; it ran over each). | A caveat, as in audits 7 and 8: the wire has no word for list context of a `DefinedOr`, `And` or `Or`; its arm is one value (S1). The wire does not tell a `PadAccess` meant as a value from one meant as the slot a `Transliterate` writes (S2). |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 165 wires: 1 probe breaks a rule (`ka145`, `read-unversioned:through-ref` twice, in `List::Util::_Pair::key` and `::value`). Chalk's loader port (`WireReads`, L12-L14) agrees with the verifier on every graph of the 165 (the check of chalk's `t/bootstrap/ir/wire-verify.t`, run here on these files only). The producer's pre-scan agreement instrument (`ScanAgree`) over the 165: one difference, `ka006` `SLOTS extra=1`, the safe side, and `ka006` is in chalk only. `WalkCount` over the 12 WRONG: no loop body walked twice. | The verifier flags none of the 12 wrong wires: S1's wire threads memory correctly and is wrong in value; S2's wire threads memory correctly and stores to the wrong variable. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

Only what this audit touched.

**Perl's context propagation (`op.c`: `list()`, `OPf_WANT`).** Audit 8's recommendation 1 again, in a new place. `dor`, `or` and `and` in list context evaluate their right side in list context; `()` there is the empty list. The producer walks the arm, sees that it pushed nothing, and puts a `Constant undef` in its place. The code says so: "A real `$a && $b` always pushes a value, so the undef Constant is a defensive floor ... not an expected path" (`lib/SoN/FromOptree.pm:3976`); the `//` handler has the same floor (`:3550`). `()` is that path. The same handler refuses a right side of several values by name (`:3983`), and the loop-body variant refuses "a short-circuit in a loop body whose arm is not a value" (`:21362`), which is why `map { $_ // () }` and `push @t, $h{$_} // () for ...` are refused and not wrong. A list right side of one array (`$x // @e`) is LOUD (`ka165`).

**Value or place (Clang's lvalue-to-rvalue conversion).** `(my $t = $s) =~ tr///` transliterates `$t`, the place the assignment returns. The producer takes the slot from the `sassign`'s last kid and keeps it as `$store` (`lib/SoN/FromOptree.pm:8383`), but builds the `Transliterate` over whatever the assignment left on the stack (`:8448`). When `$s` is promoted that is a value and the answer is right (chalk's `uua38`, `vvd75`). When `$s` lives in memory (`_address_taken`, `:2026`, demotes it for a `tr` on it, a `\$s`, or a write) the stack holds `PadAccess $s`, and a `Transliterate` over a `PadAccess` is the producer's own spelling of "transliterate this slot" (the comment at `:8411`, "A DESTRUCTIVE tr/// TAKES THE SLOT"). Chalk does what that spelling says: it writes `$s`, and `$t` is bound to the node's value, which chalk reads as the count. `s///` in the same shape is right (`(my $t = $s) =~ s/l/L/g`, checked here).

**Translation validation.** As in audits 6 to 8: the verifier checks memory threading, and both classes thread memory correctly. Only the differential run sees them.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 165 |
| `SoN::Verify` over the 165 wires | 1 probe, 2 violations: `ka145`, `read-unversioned:through-ref` in `List::Util::_Pair::key` and `::value`. Chalk refuses `ka145` (`main::max is XS`). Moved to `probes/ka/unverified/`; not in chalk's set, where `wire-verify.t` would fail on it. |
| chalk's loader port (L12-L14) against the verifier, graph by graph | agrees on all 165 |
| every probe has a wire | yes, 165 of 165 |
| `ScanAgree` (the producer's `pre-scan-agrees-with-the-walk` instrument) | 1 difference, `ka006` `SLOTS ? missed=- extra=1` (the safe side; REFUSED; in chalk only) |
| `WalkCount` (the producer's `loop-body-is-walked-once` instrument) over the 12 WRONG | no REWALK |
| second run of the 12 WRONG | 12 WRONG |
| `SON_NO_PROMOTE=1` on the 12 WRONG | 12 WRONG |

## 4. New probes

165 programs, `ka001`-`ka165`. Each was run under perl 5.42.0 and through B::SoN, chalk T2 and `lli` by chalk's `tools/audit-probes.pl` (`AuditProbe::run_all`, 2 jobs: a full test run was going on the machine). The sweep is `probes/ka/_run1.log`.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| first round `ka001`-`ka150` | 150 | 108 | 38 | 2 | 2 |
| second round `ka151`-`ka165` | 15 | 1 | 3 | 1 | 10 |
| **all** | **165** | **109** | **41** | **3** | **12** |

Three first-round programs named a class `B`; under `-MO=SoN` perl has loaded `B` and does not compile them ("Cannot create class B as it already has a non-empty @ISA"). They were renamed `Bb` and run again before the counts above (all three SAME).

What the first round is aimed at:

- The 39 uncovered shapes (`ka001`-`ka056`): `chr`/`ord` in arguments and maps; `concat` of two `//`; `?:` as an argument (`blessed($o->can('t') ? $o->t : undef)`); `//` inside a call in a `grep`; `$c = {} unless ref $c eq 'HASH'`; `exit`; `sort` with `//` in the comparator; `join` over `->@[ $i .. ->$#* ]`; `return keys %seen`; `return delete $s->{$k}`; `($p & $c) == $c ? true : false`; `|=`; `state %h = map ...`; `my (@a, %h)`; `open`/`print $out`/`close`/`rename`; `open ... or die`; a returned list of hash references; `grep { ... isa ... } (($n->{inputs} // [])->@*)`; `return $s->{x}->@* if ...`; `(eval { ... })[1] // '$'`; `our %X = ()`; nested `map` over `$_->@*`; `sort((map { values %$_ } values %H), 'Z')`; `our $X`; `unpack('H16', pack('d>', ...))`; method results dereferenced (`push $l->kids->@*`, `$l->map_->{a} = 1`); `&$c`; dispatch tables; `$o->$name()`; `print {$fh}`.
- `class` (`ka057`-`ka073`, `ka147`-`ka150`): `field :param :reader`, defaults, `//=`, `ADJUST`, `:isa`, `SUPER::`, array and hash fields, closures over fields, `can`, objects in hashes and sorts, method chains.
- Signatures (`ka074`-`ka083`), hash and array references (`ka084`-`ka091`), `wantarray` (`ka092`-`ka095`), closures (`ka096`-`ka103`), `local` (`ka104`-`ka110`), `sort`/`map`/`grep` with blocks (`ka111`-`ka119`), string builtins, `sprintf`, `tr`, `split`, regexes (`ka120`-`ka134`), `die` with objects, `eval` in list context, recursion, labels, `List::Util`, `Scalar::Util` (`ka135`-`ka146`).

What came through clean: `class` (0 wrong in 21: 15 SAME, 4 refused, 2 LOUD); signatures (0 wrong in 10, 2 refused); `wantarray` (0 in 4); closures (0 in 8, 2 refused); `local` on `our` scalars, hashes, arrays, `$_`, `$@`, `$/` (0 in 7, 3 refused); sorts and maps with blocks (0 in 9); string builtins and regexes (1 wrong in 15, S2).

41 REFUSED, by name. B::SoN 12: S1's loop-body refusal 3 (`ka152`, `ka154`, `ka163`), a `state` initialiser that may run twice 2 (relayed by chalk's loader), a kv slice, `s///ge` on an element, a closure over a loop variable, a run-time sort comparator, a foreach that writes its alias, a block eval in list context, an SV handed on and read late. Chalk T2 29: `refaddr` 2, `unpack` 3, `open` of a file 2, two field defaults, a closure reading a field, a signature default, a signature arity, `splice`, `rindex`, `$"` written, a print to a stored handle, an XS sub, a bitwise op on what may be strings, a `sort` in its caller's context, a `Delete` statement, an `EntryDef` (`ka024`, the `rename` probe), and eight reads of an array or hash through a reference or element it does not model (waiting across a call or a hash store, read whole, a slice as a scalar, a hash element of a named hash).

3 LOUD:

| probe | program (short) | what chalk says |
|---|---|---|
| `ka067` | `class M { method add($x, $y = 1) { ... } method twice($x) { $self->add($x) + $self->add($x, 0) } }` | refused at run time: a call of a signature of another arity. **The call is valid.** |
| `ka073` | `map { my $m = $x->can($_); $m ? $x->$m() : '-' } qw(a c b)` on a `class` | a method named at run time by other than a plain name: stopped |
| `ka165` | `my @e; my @b = ($x // @e);` | refused at run time: an array element read through no ARRAY reference (S1's neighbour) |

### 4.1 The two wrong classes

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| S1 | An arm of `//`, `\|\|`, `&&` that is `()`, in list context, is one `undef`. | 6 | producer | no: a value's context | 0 |
| S2 | `(my $t = $s) =~ tr///` with `$s` in memory transliterates `$s`; `$t` is the count. | 6 | producer | no: the node is placed right and stores to the wrong variable | 0 |
| **all** | | **12** | | | **0** |

"Side" is where the wire first goes wrong. I read one wire per class and the producer code that builds it.

### 4.2 S1: an empty-list arm in list context (6)

```perl
my $x = $ENV{CHALK_NO_SUCH}; my $r = [$x // ()]; print scalar(@$r), "\n";    # perl 0, chalk 1
```

The wire: `DefinedOr [EnvRead, Constant undef]` inside `ArrayLiteral`. The `undef` is the floor of the `//` handler (`FromOptree.pm:3550`) and of the `&&`/`||` handler (`:3986`), taken when the arm pushed nothing. In list context nothing is the empty list. In a loop body the same shape is refused by name; in straight-line code and in a sub it is not.

In chalk's lib: `( $flavor // () )` in `join` (`lib/Chalk/IR/Node/BitAnd.pm:20`, `BitOr.pm:20`, `BitXor.pm:20`, `Complement.pm:17`), wrong when compiled (`ka161`). `$n->{body} // ()` in a `grep` list (`lib/Chalk/Regex/Graph.pm:162`, `:273`): the extra `undef` is masked where the `grep` block rejects it (`ka162`, SAME), and is not in general. The two `map { ... // () }` in `lib/Chalk/IR/Serialize/JSON.pm:1294`, `:1312` are refused by name (`ka163`). 13 lines of chalk's lib have `// ()` or `|| ()`.

| probe | program | perl | chalk |
|---|---|---|---|
| ka/ka049 | `my $r = [$ENV{CHALK_NO_SUCH} // ()]; print @$r ? "full\n" : "empty\n"; push @$r, 1; ...` | `empty full` | `full full` |
| ka/ka151 | `my $x = $ENV{CHALK_NO_SUCH}; my @a = ($x // ()); my @b = (1, $x // (), 2); print scalar(@a), scalar(@b), "\n";` | `02` | `13` |
| ka/ka153 | `sub f { return $_[0] // () } my @r = f(undef); my @s = f(5); print scalar(@r), scalar(@s), "\n";` | `01` | `11` |
| ka/ka155 | `my $x = $ENV{CHALK_NO_SUCH} // 0; my @a = ($x \|\| ()); my @b = ($x && ()); my @c = ($x ? 1 : ()); ...` | `010` | `110` |
| ka/ka161 | `... return join('\|', 'BitAnd', ( $flavor // () ), 'in') ...` (chalk's lib, `BitAnd.pm:20`) | `BitAnd\|in BitAnd\|num\|in` | `BitAnd\|\|in BitAnd\|num\|in` |
| ka/ka164 | `my $x = $ENV{CHALK_NO_SUCH} // 1; my @b = ($x && ()); my @c = (0 \|\| $x && ()); print scalar(@b), scalar(@c), "\n";` | `00` | `11` |

`?:` with a `()` arm is right (`ka155`'s third count).

### 4.3 S2: `tr///` over a copy of a variable in memory (6)

```perl
my $s = $ENV{CHALK_NO_SUCH} // "hello"; my $c = ($s =~ tr/l//); (my $t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";   # perl hello HELLO, chalk HELLO 5
```

The wire (of `ka156` without `$s` in the print): `Transliterate [PadAccess $s] mem_in=<the counting tr> mem_out`, and the print reads the `Transliterate` itself for `$t`. There is no store to `$t`. Without the first `tr` `$s` is promoted, the `Transliterate` is over the string, and the answer is right (chalk's `uua38`, `vvd75`). With `$s` in memory for any reason, `$s` is written: an earlier counting `tr`, `my $r = \$s`, `$s =~ tr/l/L/`. `my $t; ($t = $s) =~ tr` is the same. `s///` in the same shape is right.

| probe | program | perl | chalk |
|---|---|---|---|
| ka/ka123 | `my $s = ... // "hello world"; my $c = ($s =~ tr/o//); (my $t = $s) =~ tr/a-z/A-Z/; print "$c $t\n";` | `2 HELLO WORLD` | `2 10` |
| ka/ka156 | `... my $c = ($s =~ tr/l//); (my $t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";` | `hello HELLO` | `HELLO 5` |
| ka/ka157 | `... my $n = ((my $t = $s) =~ tr/a-z/A-Z/); print "$n $s $t\n";` | `5 hello HELLO` | `5 HELLO 5` |
| ka/ka158 | `... my $r = \$s; (my $t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";` | `hello HELLO` | `HELLO 5` |
| ka/ka159 | `... $s =~ tr/l/L/; (my $t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";` | `heLLo HELLO` | `HELLO 3` |
| ka/ka160 | `... my $t; ($t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";` | `hello HELLO` | `HELLO 5` |

### 4.4 Does any WRONG touch the memory model?

No. Neither class is a placement fault, a missing or wrong `mem_in`, an exceptional eval edge or a Braun loop:

- S1 has no memory in it. The `DefinedOr`/`And`/`Or` is a pure value; its right side has the wrong arity.
- S2's `Transliterate` is pinned where perl runs it and threads memory as the verifier asks. It stores to `$s` because its operand, a `PadAccess` read of `$s` left by the assignment, is the producer's spelling of the slot to write. That is how the operand is denoted (section 2), not where the node is placed.

Both are in the producer's translation of single ops. Chalk's lowering does what each wire says.

## 5. Recommendations, ranked

1. **S1: an arm that pushes nothing is the empty list in list context.** At the two floors (`FromOptree.pm:3550`, `:3986`), when the op's `OPf_WANT` is list, refuse by name as `:3983` does for several values, or make the value a list. It is in chalk's lib (`ka161`).
2. **S2: `tr///` on an `sassign` builds over the slot it names.** `$store` is already the slot (`:8383`); the `Transliterate`'s input must be a read of that slot, not what the assignment left on the stack. Or refuse when the stack holds a `PadAccess` that is not `$store`.
3. `ka067`: an optional parameter of a `class` method called with fewer arguments is stopped as "another arity". `ka073`: `$x->$m()` with `$m` from `can` on a `class` object is stopped.
4. Still open, from audit 8: context from the op's flags rather than from the tree's shape. S1 is one more place where the flag would have said list.

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over, counted.
- The 165 were not run at older heads; whether S1 and S2 are older than audit 8 is not known. `uua38` and `vvd75` (S2's promoted shape) are SAME in the gate.
- Chalk's lowering was not traced. "Side: producer" rests on one wire per class and on the producer code that builds it.
- The census of uncovered shapes was not re-run with the new probes; the 8 of 39 in the verdict come from my own walker, which does not see methods of `class` or anonymous subs, so the true number is likely higher.
- Perl's answer was checked under six hash seeds, not under 5.44 (the owner checked earlier probes there).
- The probes are hand-written, about ten per idiom. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
