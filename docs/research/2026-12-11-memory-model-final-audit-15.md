# Fifteenth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-11)

Producer worktree `a15-p`, branch `audit-15`, 05e500a4 (audit 14's X1-X3 and its gate fix in). Chalk worktree `a15-c`, branch `audit-15-c`, 17e70ce5a. No code was changed. The commits are this file, the 46 WRONG probes in `docs/research/son-ir-audit-2026-11-19/probes/kg/` with the sweep log, the 2 probes whose wires break a verifier rule in `probes/kg/unverified/`, one README paragraph and one memory note here; and in chalk the other 311 probes as `t/data/audit-probes/kg*.pl` with their `BASELINE.tsv` rows and a comment naming the 46. It follows the fourteen final audits; read `2026-12-10-memory-model-final-audit-14.md` first.

It is small, as audits 9 to 14 were: 359 hand-written probes from four short generators and hand lists.

## Verdict

**Audit 14's two fixes hold where they were aimed. Every op that flags a read operand OPf_MOD, through a foreach, map or grep alias, with a write of the alias before or after it, came out SAME or refused by name; so did every operand whose consumer is not the next op in execution order. 359 new probes found 46 silent wrong answers in three classes, none of them introduced by the audit-14 fixes (all 46 are WRONG at its base 4e1dc301 too):**

- **Y1 (21): a `sprintf` with `%n` whose value is dead is dropped, and the store `%n` makes into its argument with it.** EffectTable lists `sprintf` as pure ("nothing is changed"), so a `sprintf` nobody reads is not in the graph. Chalk refuses `%n` by name, but only where it emits the `sprintf`: every probe whose `sprintf` value is used, and every `printf` with `%n`, is REFUSED. This is the `shortcut:` in `EffectTable::reads_its_operands` turning into a silent wrong.
- **Y2 (16): inside a loop body (foreach, while, map), an `s///` whose subject is stacked -- a package scalar, `$@`, an `our` iterator, `(my $t = $s)` -- leaves the subject on the stack.** In list context the list gets the subject and then the result: `print $@ =~ s/\n//r` prints the message twice; `my @l = ($g =~ s/x/y/r)` has two elements. The main walker pops the stacked subject; the loop-body walker's copy of the `s///` handler does not.
- **Y3 (9): a sort comparator (block or named sub) that writes `$a` or `$b` never writes the element.** Perl aliases `$a`/`$b` to the elements; neither the sorted array nor the sort's result changes here. The comparator's graph stores the package `$a`; nothing marks the sort as a store to its list, and chalk sorts a fresh array of copies.

- 359 new short programs: SAME 156, REFUSED 157, LOUD 0, WRONG 46 (12.8%). Round 1 (148, OPf_MOD-on-read ops x alias kinds, and `%n`): 21 wrong (Y1 18, Y2 3). Round 2 (73, consumers that are not the next op, and Y2's neighbours): 12 wrong (all Y2). Round 3 (106, writes to a copied iterator from places the slot rule may not see): 1 wrong (Y3). Round 4 (32, shapes no audit covered, Y1-Y3 edges): 12 wrong (Y1 3, Y2 1, Y3 8).
- All 359 were run twice by the runner and gave the same verdicts; the 311 kept as chalk rows were run a third time by chalk's `tools/audit-probes.pl` from `t/data/audit-probes`, with the same verdicts. Each of the 359 was run under perl 5.44 with six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) and gave one answer, exit 0, nothing on stderr.
- **The verifier flags none of the 46 WRONG wires.**

Three short examples:

- `my $x = 9; print "[$x]"; sprintf("abc%n", $x); print "[$x]\n";` prints `[9][9]` for perl's `[9][3]` (Y1, kg130).
- `for my $i (1, 2) { eval { die "x$i\n" }; print $@ =~ s/\n//r; } print "|\n";` prints `x1`, newline, `x1x2`, newline, `x2|` for perl's `x1x2|` (Y2, kg210).
- `my @a = ('b', 'a'); my @s = sort { $a .= '.'; $a cmp $b } @a; print "[@a][@s]\n";` prints `[b a][a b]` for perl's `[b. a][a b.]` (Y3; kg351 is this with `our @a`).

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk 17e70ce5a): `BASELINE.tsv` WRONG 0. The 311 new rows re-run alone match. I did not re-run the whole sweep. | 46 new wrong answers in 3 classes (section 4). |
| (2) Producer placement is mechanical | **NOT MET on these probes** | The audit-14 rule (a copied iterator's item is stored on any version of its slot) and `reads_its_operands`/`_operand_consumer` hold on all the probes aimed at them (rounds 1 and 2 outside Y1/Y2). | Y1: a builtin the table calls pure stores (`%n`). Y2: one operator, two hand-kept handlers; one pops the stacked subject and one does not. Y3: a comparator's store through `$a` is no store of the sorted list. |
| (3) Wire v2 | **MET, with a contract gap** | All 357 wires the loader takes verify; the 2 that do not (`read-unversioned`, L13) are refused by name. | Y3: the wire has no way to say `$a`/`$b` alias the list's elements, and a comparator writing them is not refused. |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 46 WRONG wires: 0 violations. | The verifier sees none of the three: Y1 drops a node with its store, Y2 is a stack (value) error, Y3 writes a variable that is threaded correctly but is not the element. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

**An effect table is a claim per builtin, and a format string can change the claim.** `sprintf` is pure for every conversion but one; `%n` makes it a store into an argument picked by position. A table keyed by op name cannot say that; the sound choices are "pure unless the format is a constant without `%n`" or "refuse a format that is not a constant". Today the claim is unconditional, the consumer's refusal is conditional on emission, and dead-code removal sits between them.

**Duplicated handlers drift.** Y2 is the third audit in a row (W1, X3, Y2) where the main walker and the loop-body walker each carry their own `s///` handler and one learned a rule the other did not. Audit 14's lesson ("list each op x each walker") applies to stack discipline as well as to stores.

**Translation validation.** As in audits 6 to 14: the verifier checks memory threading; none of the three classes breaks it. Only the differential run sees them.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl 5.44 under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 359; each exits 0 with nothing on stderr |
| `SoN::Verify` over the 46 WRONG wires | 0 violations |
| second run of all 359 | the same verdicts |
| chalk's `tools/audit-probes.pl` on the 311 kept probes from `t/data/audit-probes` | each verdict as in the sweep; no "was" |
| the 46 WRONG at audit 14's base producer (4e1dc301, `git archive` of `lib` into the scratchpad), chalk 17e70ce5a | 46 WRONG: none is new with the audit-14 fixes |
| chalk `t/bootstrap/ir/audit-probe-baseline-keeps-its-comments.t` | passes |
| every `kg*.pl` in chalk has a row and every `kg` row a file | yes |

## 4. New probes

359 programs, `kg001`-`kg359`. Each was run under perl 5.44.0 and through B::SoN, chalk T2 and `lli` (`--jit-kind=orc-lazy`) by chalk's `AuditProbe::run_all` (the function `tools/audit-probes.pl` calls), 3 jobs. The sweep is `probes/kg/_run1.log`. Every probe prints at each step (inside the body, before and after the op under test) as well as at the end.

Before writing round 1 I measured which ops perl 5.44 flags OPf_MOD on a plain `padsv` operand (`B::Concise`, about 80 ops). Flagged `sM` (read, flagged): `printf`, `sprintf` (with `%vd` and `%n` formats too), an `entersub` argument (`f($x)`, `utf8::*`, and `builtin::trim`/`created_as_*`/`indexed`, which compile to `entersub` even when imported), `grep`/`map`/`foreach` items, and the builtin ops (`blessed`, `reftype`, `is_bool`, `stringify`, ... -- all in `reads_its_operands`). Flagged `sRM` (real lvalues): `\`, `pos`, `tie`, `tied`, `untie`, `lock`, `chomp`, `read`, `sysread`, `open ... \$x`, `Internals::SvREADONLY`. `print`, `say`, `join`, `pack`, `push`, `warn`, `die`, `lc` do not flag their operands; they were probed anyway as the neighbours the brief names.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| round 1: the audit-14 fixes' neighbours -- `print STDOUT`, `say`, `printf` (with and without a handle, one and two operands), `sprintf` (`%s`, `%vd`), `join`, `pack`/`unpack`, `die` in `eval` (string and object), `lc`/`uc`, `push`, `blessed`/`reftype`, a sub doing `local $_ = $_[0]` -- through a `my` iterator over `@a`, a hash slice, `(@a, @b)` and a call's list, a write before or after, and in `map` and `grep`; `sprintf`/`printf` with `%n` on a `my`, an `our`, an element, a hash value, a dereference, a foreach/map alias, a slice, a format in a variable, two `%n`, in a sub, a loop, `?:`, a list `kg001`-`kg148` | 148 | 81 | 46 | 0 | 21 |
| round 2: consumers that are not the next op -- `printf` of `$e` and `$h{$e}`/`$n[$e]`, `?:`, `//`, `\|\|`, `&&`, a list slice; `g($e)` before or after `$e` in `printf`/`print`/`join`/a list/`sprintf`/`.`; nested calls; `$h{$e}` and `?:`/`//`/`\|\|`/`&&`/list-slice arguments to a sub writing `$_[0]`; method arguments (by name and dynamic); interpolated `$h{$e}`, `$n[$e]`, `@n[...]`, `@{[ $o->v ]}`; `sprintf`/`printf` of a list, `exists`, `delete`; then Y2's neighbours `kg149`-`kg221` | 73 | 45 | 16 | 0 | 12 |
| round 3: writes to a copied iterator the slot rule may not see -- a closure (called here, through a sub, after the loop), `\$e` written now, later or by a sub, `@_` two calls deep (`h($_[0])`, `&h`, `h(@_)`), `goto &h`, `$_ .= '!' for @_`, an inner `for`/`s/// for`/`map` over `$e`, `\my $x = \$e`, `\substr($e, ...)`, `read` into `$e`, `($e, my $t) = ...`, `++$e` and `$e .= ...` as print operands, `vec`; an `our` iterator a sub writes, `$_` a sub writes, `local $_` (block and sub), `local` of an `our` iterator, `each` (foreach over it, `while each`), `sort` (aliasing its result, a block writing `$a`/`$b`), multi-variable foreach `kg222`-`kg327` | 106 | 17 | 88 | 0 | 1 |
| round 4: shapes no audit covered (`$e` then `$e .= ...` in one `print`, `printf` of `$e` then `++$e`, `$e` as `join`'s separator and as a `%*s` width, positional `%2$s`, an in-memory handle, `print {*STDOUT}`, `local $,`, `say @a`, statement modifiers, an `our` or `$_` iterator with `s///r`), Y1-Y3's edges `kg328`-`kg359` | 32 | 13 | 7 | 0 | 12 |
| **all** | **359** | **156** | **157** | **0** | **46** |

Before counting a round-4 shape as new I grepped every earlier probe directory (producer `probes/*`, chalk `t/data/audit-probes`): `%n` as a conversion, `'>', \my` handles, `join($e`, `%*s`, `print $e, $e .=`, `print $e, ($e`, `for our $g`, `print s/`, `$e x 2`, `printf STDOUT "...%n`, `sort { $a++`, `print +($e` matched no earlier probe. Two had earlier probes in other forms: a sort block writing `$a` (audit 14's `kf271`, `sort { $a =~ s/z/Z/; ... } ('b', 'a')`, SAME -- its pattern never matches, so it never writes, and Y3 was invisible to it) and `%2$s` (two probes, not through an alias).

157 REFUSED, by name. B::SoN 83 (among them: a `grep` whose block writes `$_`, read as a list 16; a foreach whose body writes its alias and may reshape the array 11; a reference to a foreach iterator 10; a foreach/map/grep over a slice or hash values whose body may store one 9; an anonymous sub closing over the iterator 6; over a variable beside other items 5; a foreach over an `our` iterator whose body calls a sub 4; lvalue `vec` 3; several iterator variables 3; `local` in a nested block 3). The loader 13 (a called sub refused in its module -- `goto &sub`, a write to a foreach iterator over `@_`, a closure -- 11; L13 2). Chalk T2 61 (a store into `@_` of no site in a program with an `eval` 8; `unpack` templates 7; `sprintf %v` 7; `sprintf` of a list 6; `PadAccess` 4; `read` as a statement 4; `sprintf %n` 3; an array read at no version aliased 3; and 19 others named once or twice).

### 4.1 The wrong classes

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| Y1 | A `sprintf` with `%n` whose value is dead: dropped with the store `%n` makes into its argument. | 21 | producer (EffectTable: `sprintf` pure); chalk's `%n` refusal sits behind it | yes: a store is missing (the effect table calls a storing op pure) | 0 |
| Y2 | An `s///` (`/r`, or destructive in list context) in a loop body on a stacked subject (package scalar, `$@`, `our` iterator, `(my $t = $s)`): the subject stays on the stack and joins the list. | 16 | producer (loop-body walker) | no: a stack (value) error; no store is involved | 0 |
| Y3 | A sort comparator writing `$a` or `$b`: the element is never written. | 9 | producer first (no store, no refusal), chalk second (sorts a copy) | yes: a store through an alias is missing | 0 |

"Side" is where the wire first goes wrong. I read the wires of `kg130` and `kg348`, and the producer and chalk code that build and read them; for Y2 the two walkers' handlers side by side.

### 4.2 Y1: a dead `sprintf` with `%n` loses its store (21)

```perl
my $x = 9; print "[$x]"; sprintf("abc%n", $x); print "[$x]\n";   # perl [9][3], chalk [9][9]
```

The wire of `kg130` has no `sprintf` at all: the program graph is the two `print`s, the second reading the constant 9.

- `lib/B/SoN/EffectTable.pm:146-150`: `%PURE` ("the value is of the operands alone, and nothing is changed") lists `sprintf`. A pure call with no reader is not kept.
- `lib/B/SoN/EffectTable.pm:229-239`: `reads_its_operands` lists `sprintf` and `prtf`, with the comment `shortcut: printf's and sprintf's %n stores into its argument in perl; taken as a read here, as the walk always has -- upgrade when one is probed`. This audit probed it.
- Chalk refuses `%n` by name (`lib/Chalk/Target/LLVM/Builder/Values.pm:1557`, `out("a sprintf %$c")`, inside `sprintf_value`), which runs only where a `sprintf` is emitted. So a `printf` with `%n` (always emitted, `kg355`) and a `sprintf` whose value is printed or kept (`kg145`, `kg356`) are REFUSED; a `sprintf` in a void statement, assigned to a `my` nobody reads, concatenated into one, in a list nobody reads, or in a sort block, is dropped silently.

What reaches it: `%n` into a `my`, an `our`, an array element, a hash value, a dereference, a foreach (`my` or `$_`) or map alias, an element of a call's list or a hash slice, two `%n` in one format, a format in a `my` the walk folds, in a sub, in a loop, in a `?:` arm, a sort block. Not reached: a `printf` with `%n`, a used `sprintf` with `%n` (both REFUSED by name).

| probe | program | perl | chalk |
|---|---|---|---|
| kg/kg129 | `my $x = 9; print "[$x]"; my $s = sprintf("abc%n", $x); print "[$x]\n";` | `[9][3]` | `[9][9]` |
| kg/kg130 | `my $x = 9; print "[$x]"; sprintf("abc%n", $x); print "[$x]\n";` | `[9][3]` | `[9][9]` |
| kg/kg131 | `our $x = 9; print "[$x]"; my $s = sprintf("ab%n", $x); print "[$x]\n";` | `[9][2]` | `[9][9]` |
| kg/kg132 | `my $x = 9; print "[$x]"; my $s = sprintf("ab%n", $x) . "c"; print "[$x]\n";` | `[9][2]` | `[9][9]` |
| kg/kg133 | `my @a = (9, 9); print "[@a]"; my $s = sprintf("abc%n", $a[1]); print "[@a]\n";` | `[9 9][9 3]` | `[9 9][9 9]` |
| kg/kg134 | `my %h = (k => 9); print "[$h{k}]"; my $s = sprintf("abc%n", $h{k}); print "[$h{k}]\n";` | `[9][3]` | `[9][9]` |
| kg/kg135 | `my $x = 9; my $r = \$x; print "[$x]"; my $s = sprintf("abcd%n", $$r); print "[$x]\n";` | `[9][4]` | `[9][9]` |
| kg/kg136 | `my @a = (1, 2); for my $e (@a) { my $s = sprintf("ab%n", $e); print "[$e]" } print "[@a]\n";` | `[2][2][2 2]` | `[1][2][1 2]` |
| kg/kg137 | `my @a = (1, 2); for (@a) { my $s = sprintf("abc%n", $_); print "[$_]" } print "[@a]\n";` | `[3][3][3 3]` | `[1][2][1 2]` |
| kg/kg138 | `my @a = (1, 2); my @o = map { my $s = sprintf("abc%n", $_); $_ } @a; print "[@o][@a]\n";` | `[3 3][3 3]` | `[1 2][1 2]` |
| kg/kg139 | `sub f { return (1, 2) } for my $e (f()) { my $s = sprintf("ab%n", $e); print "[$e]" } print "\n";` | `[2][2]` | `[1][2]` |
| kg/kg140 | `my %h = (a => 1, b => 2); for my $e (@h{qw(a b)}) { my $s = sprintf("ab%n", $e); print "[$e]" } print "[$h{a}$h{b}]\n";` | `[2][2][22]` | `[1][2][12]` |
| kg/kg141 | `my $x = 9; my $f = "%s%n"; print "[$x]"; my $s = sprintf($f, "xyz", $x); print "[$x]\n";` | `[9][3]` | `[9][9]` |
| kg/kg142 | `sub g { my $s = sprintf("abcde%n", $_[0]); return 1 } my $x = 9; g($x); print "[$x]\n";` | `[5]` | `[9]` |
| kg/kg143 | `my ($x, $y) = (9, 9); my $s = sprintf("a%nbc%n", $x, $y); print "[$x $y]\n";` | `[1 3]` | `[9 9]` |
| kg/kg146 | `my $x = 9; for my $i (1, 2) { my $s = sprintf("ab" x $i . "%n", $x); print "[$x]" } print "\n";` | `[2][4]` | `[9][9]` |
| kg/kg147 | `my $x = 9; my $c = 1; my $s = $c ? sprintf("abc%n", $x) : ''; print "[$x]\n";` | `[3]` | `[9]` |
| kg/kg148 | `my $x = 9; my @r = (sprintf("abc%n", $x), 1); print "[$x]\n";` | `[3]` | `[9]` |
| kg/kg357 | `my @a = (1, 2); my $x = 9; my @s = sort { my $t = sprintf("ab%n", $x); $a <=> $b } @a; print "[@s][$x]\n";` | `[1 2][2]` | `[1 2][9]` |
| kg/kg358 | `sub g { my $x = 9; my $s = sprintf("abc%n", $x); return $x } print g(), "\n";` | `3` | `9` |
| kg/kg359 | `my @a = (7, 8); my $i = 0; for my $e (@a) { my $s = sprintf("a%n", $a[$i++]); print "[$e]" } print "[@a]\n";` | `[1][1][1 1]` | `[7][8][7 8]` |

### 4.3 Y2: an `s///` in a loop body leaves its stacked subject on the stack (16)

```perl
our $g = "xx"; for my $i (1) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]"; } print "|\n";   # perl 1[yx]|, chalk 2[xx yx]|
```

The main walker's `s///` (`_translate_subst`, `lib/SoN/FromOptree.pm:27825`) pops the subject a stacked package target pushed (`:27993-28001`: "A PACKAGE TARGET IS A STACKED KID: its gvsv pushed the variable, which nothing popped, so in a list it rode along -- `f(1, $w =~ s/a//)` passed three arguments"), and calls `_subst_target(..., 1)` so that a `/r` subject that is a value (`(my $t = $s) =~ s///r`) is taken from the stack (`$r_value_ok`). The loop-body walker's own `s///` handler (`:22057-22167`) does neither: it calls `_subst_target($cv, $op, $sim, $factory)` (`:22085`) without `$r_value_ok`, and has no pop of the stacked subject. In scalar context the extra value is never read (`my $r = $g =~ s///r` in a loop is SAME, a scratch check); in an arm the main walker's handler runs (`kg215`, SAME), and outside a loop (`kg216`, in a sub) it is SAME; in a list -- `print`, `join`, a list assign, `() =`, a sub's arguments, a map's result -- it is an extra element before the result.

What reaches it: `s///r` (and destructive `s///` in list context, `kg213`) in a `foreach` (`my`, `$_` or `our` iterator), a `while`, a `map` body; on `our $g`, `$main::g`, `$@`, an `our` foreach iterator, `(my $t = $s)`; read by `print`, `join`, a list assign, `() =`, a sub's `@_`, a map's list. A destructive `s///` on a package scalar in a print list in a loop is refused by the loader (L13, `kg212`); a hash built from such a list is refused by T2 for its odd length (`kg220`).

| probe | program | perl | chalk |
|---|---|---|---|
| kg/kg009 | `my @a = ('ab', 'cd'); for my $e (@a) { eval { die "<$e>\n" }; print $@ =~ s/\n//r; $e .= '!'; print "[$e]" } print "[@a]\n";` | `<ab>[ab!]<cd>[cd!][ab! cd!]` | `<ab> <ab>[ab!]<cd> <cd>[cd!][ab! cd!]` |
| kg/kg010 | `my @a = ('ab', 'cd'); for my $e (@a) { $e .= '!'; eval { die "<$e>\n" }; print $@ =~ s/\n//r; print "[$e]" } print "[@a]\n";` | `<ab!>[ab!]<cd!>[cd!][ab! cd!]` | `<ab!> <ab!>[ab!]<cd!> <cd!>[cd!][ab! cd!]` |
| kg/kg015 | `my @a = ('ab', 'cd'); my @r = map { eval { die "<$_>\n" }; print $@ =~ s/\n//r; $_ .= '!'; $_ } @a; print "[@r][@a]\n";` | `<ab><cd>[ab! cd!][ab! cd!]` | `<ab> <ab><cd> <cd>[ab! cd!][ab! cd!]` |
| kg/kg204 | `our $g = "xx"; for my $i (1) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l][$g]"; } print "\|\n";` | `1[yx][xx]\|` | `2[xx yx][xx]\|` |
| kg/kg205 | `our $g = "xx"; my @o = map { $g =~ s/x/y/r } 1, 2; print scalar(@o), "[@o]\|\n";` | `2[yx yx]\|` | `4[xx yx xx yx]\|` |
| kg/kg206 | `our $g = "xx"; for my $i (1) { print "[", join(",", $g =~ s/x/y/r), "]"; } print "\|\n";` | `[yx]\|` | `[xxyx]\|` |
| kg/kg207 | `our $g = "xx"; for my $i (1) { my $n = () = $g =~ s/x/y/r; print "[$n]"; } print "\|\n";` | `[1]\|` | `[2]\|` |
| kg/kg208 | `our $g = "xx"; my $i = 0; while ($i++ < 1) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]"; } print "\|\n";` | `1[yx]\|` | `2[xx yx]\|` |
| kg/kg209 | `my $s = "xx"; for my $i (1) { my @l = ((my $t = $s) =~ s/x/y/r); print scalar(@l), "[@l]"; } print "\|\n";` | `1[yx]\|` | `2[xx yx]\|` |
| kg/kg210 | `for my $i (1, 2) { eval { die "x$i\n" }; print $@ =~ s/\n//r; } print "\|\n";` | `x1x2\|` | `x1 x1x2 x2\|` |
| kg/kg211 | `our $g = "xx"; my @a = (1, 2); for my $i (@a) { my @l = ($g =~ s/x/y/gr, "z"); print scalar(@l), "[@l]"; } print "\|\n";` | `2[yy z]2[yy z]\|` | `3[xx yy z]3[xx yy z]\|` |
| kg/kg213 | `our $g = "xx"; for my $i (1) { my $n = () = ($g =~ s/x/y/g); print "[$n][$g]"; } print "\|\n";` | `[1][yy]\|` | `[2][yy]\|` |
| kg/kg214 | `sub h { scalar @_ } our $g = "xx"; for my $i (1) { print h($g =~ s/x/y/r); } print "\|\n";` | `1\|` | `2\|` |
| kg/kg217 | `$main::g = "xx"; for my $i (1) { my @l = ($main::g =~ s/x/y/r); print scalar(@l), "[@l]"; } print "\|\n";` | `1[yx]\|` | `2[xx yx]\|` |
| kg/kg218 | `our $g = "xx"; for (1) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]"; } print "\|\n";` | `1[yx]\|` | `2[xx yx]\|` |
| kg/kg343 | `our $g; my @a = ('xa', 'xb'); for $g (@a) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]" } print "[@a]\n";` | `1[ya]1[yb][xa xb]` | `2[xa ya]2[xb yb][xa xb]` |

### 4.4 Y3: a sort comparator writing `$a`/`$b` never writes the element (9)

```perl
my @a = ('b', 'a'); my @s = sort { my $r = $a cmp $b; $a = 'z'; $r } @a; print "[@a][@s]\n";   # perl [z a][a z], chalk [b a][a b]
```

The wire of `kg348`: the comparator graph `main::__PROGRAM__::__SORTCMP__:1` is `EntryDef $a, EntryDef $b, StrCmp, EntryWrite $a <- 'z', Return` -- a store into the package `$a`. The program graph's `@a` is an `ArrayLiteral` of its two constants (never in memory), and the `print` joins those constants. Nothing says the sort may store into its list's elements.

- Producer: the comparator reads `$a` and `$b` "as PACKAGE GLOBALS through the stash ... the body needs no capture machinery" (`lib/SoN/FromOptree.pm:26600-26604`). `_sort_comparator_name` (`:26648`) refuses a block that localises a variable (`:26707`) but not one that stores into `$a`/`$b`; nothing counts such a store as a store into the sorted list.
- Chalk: a sort with a comparator pushes the VALUE of each item into a new array (`lib/Chalk/Target/LLVM/Builder/Containers.pm:358-363`, `APush ... $b->value($e)`) and `ASortBy` (`:376`) sets `$a`/`$b` to its elements. With the wire right, the write would still land in the copy.

What reaches it: a block or a named comparator; `.=`, `++`, `=`, `s///` (on a match), on `$a` or `$b`; a `my` or `our` array; `reverse sort`, `@a = sort ...` in place. A comparator writing a closed-over counter (`kg354`) is SAME. Over a hash slice it is refused by T2 (`kg311`).

| probe | program | perl | chalk |
|---|---|---|---|
| kg/kg309 | `my @a = ('b', 'a'); my @s = sort { $a .= '.' unless $a =~ /\./; $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| kg/kg346 | `my @a = (2, 1); my @s = sort { $a++; $a <=> $b } @a; print "[@a][@s]\n";` | `[3 1][1 3]` | `[2 1][1 2]` |
| kg/kg347 | `my @a = ('b', 'a'); my @s = sort { $b =~ s/$/./; $a cmp $b } @a; print "[@a][@s]\n";` | `[b a.][a. b]` | `[b a][a b]` |
| kg/kg348 | `my @a = ('b', 'a'); my @s = sort { my $r = $a cmp $b; $a = 'z'; $r } @a; print "[@a][@s]\n";` | `[z a][a z]` | `[b a][a b]` |
| kg/kg349 | `my @a = ('b', 'a'); sub byx { $a .= '.'; $a cmp $b } my @s = sort byx @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| kg/kg350 | `my @a = ('b', 'a'); my @s = reverse sort { $a .= '.'; $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][b. a]` | `[b a][b a]` |
| kg/kg351 | `our @a = ('b', 'a'); my @s = sort { $a .= '.'; $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| kg/kg352 | `my @a = ('b', 'a'); @a = sort { $a .= '.'; $a cmp $b } @a; print "[@a]\n";` | `[a b.]` | `[a b]` |
| kg/kg353 | `my @a = ('bz', 'a'); my @s = sort { $a =~ s/z/Z/; $a cmp $b } @a; print "[@a][@s]\n";` | `[bZ a][a bZ]` | `[bz a][a bz]` |

### 4.5 Does any WRONG touch the memory model?

Y1 and Y3 do: each is a store perl makes that the graph does not have (Y1: the effect table calls a storing op pure, so the op is not in the graph; Y3: the store is there, into the package `$a`, but `$a` is not the element). Y2 does not: it is a value left on the simulated stack, the same kind of defect as the one the main walker's comment at `:27993` fixed. In none is a store misthreaded, which is why the verifier passes all 46.

## 5. Recommendations, ranked

1. **Y1: make `sprintf` pure only when its format is a constant without `%n`.** Either the EffectTable row depends on the op (a constant format with no `%n` is pure; anything else stores into its arguments, or is refused by name in B::SoN), or B::SoN refuses `%n` in a constant format outright and a non-constant format where the value may be dropped. Retire the `shortcut:` in `reads_its_operands`. Probe `%n` with dead and live values, `printf` and `sprintf`, a constant and a folded format.
2. **Y2: one `s///` handler.** The loop-body walker's handler (`:22057-22167`) should pop a stacked subject exactly as `_translate_subst` does (`:27993-28001`) and pass `$r_value_ok`; better, call `_translate_subst` from both walkers, as the arm walker already does (`:25985`). Then probe `s///` and `tr///` (`/r` and destructive) on a package scalar, `$@`, an `our` iterator and `(my $t = $s)` in list context, in each walker.
3. **Y3: refuse a comparator that stores into `$a` or `$b`** (B::SoN, beside the `local` refusal at `:26707`), until the wire can say the comparator's `$a`/`$b` are the list's elements and chalk's `ASortBy` sorts the elements rather than a copy.
4. Audit 14's still-open items stand. A `$_` iterator over a slice written in the body is refused by the loader (L13, 2 here).

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet, chalk's `wire-verify.t` and `audit-probes.t` over the whole set, nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over.
- `SON_NO_PROMOTE=1` was not run on the 46.
- Whether chalk's own lib has a Y1, Y2 or Y3 shape was not scanned.
- `warn` was not probed: the runner compares stdout and the exit status, and a probe writing to stderr fails the six-seed check.
- Y3's chalk half is read from the code path (`Containers.pm`), not from the emitted LLVM.
- The 46 WRONG were run at audit 14's base producer with today's chalk, not at audit 14's chalk.
- The probes are hand-written. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
