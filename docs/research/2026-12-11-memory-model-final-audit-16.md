# Sixteenth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-11)

Producer worktree `a16-p`, branch `audit-16`, d7071645 (audit 15's Y1-Y3 fixes in). Chalk worktree `a16-c`, branch `audit-16-c`, 4756d644e. No code was changed. The commits are this file, the 62 WRONG probes in `docs/research/son-ir-audit-2026-11-19/probes/kh/` with the sweep log, the 25 probes whose wires break a verifier rule in `probes/kh/unverified/`, one README paragraph and one memory note here; and in chalk the other 313 probes as `t/data/audit-probes/kh*.pl` with their `BASELINE.tsv` rows and a comment naming the 62. It follows the fifteen final audits; read `2026-12-11-memory-model-final-audit-15.md` first.

It is small, as audits 9 to 15 were: 400 hand-written probes from one generator and hand lists.

## Verdict

**Audit 15's three fixes hold where they were aimed, and no walker carries its own copy of an op handler any more: every op the brief names (match, `tr`, `substr`, `splice`, `push`, `local`, assignments, `chop`/`chomp`, `sprintf`, `join`, `s///`) is the same code in the main, arm and loop-body walks. No builtin that stores into an argument (`read`, `sysread`, `chomp`/`chop` of a list, `open` to a scalar reference, `pos`, lvalue `vec`, 4-argument `substr`, `select`, `local $/`, `each`/`keys`, `undef`, `study`, `utf8::*`, `reset`, `formline`) answered wrong: each is SAME or refused by name. 400 new probes found 62 silent wrong answers in three classes; 57 are WRONG at audit 15's base 4269aae8 too, and 5 (kh136 kh138 kh139 kh140 kh298) were refused there and are WRONG since the audit-15 fix sent the loop body's `s///` through the main walker's handler:**

- **Z1 (41): a destructive `s///` or a `tr///` on a package scalar takes as its subject the value the walk last BOUND to the name, not the variable as it is.** In a loop every pass after the first substitutes into the value from before the loop: `our $g = "aa"; for (1, 2) { $g =~ s/a/b/; print $g }` prints `ba ba` for perl's `ba bb`. Outside a loop, any write the walk does not bind -- a sub that stores `$g`, a sub storing `$_[0]` of `f($g)`, an `if` arm, an `eval {}` block, `${"g"}`, `eval '...'` -- is skipped: `sub f { $g = "zz" } f(); $g =~ s/z/y/` leaves `aa` for perl's `yz`. Every other read of the package scalar in the same programs is right (it reads memory); only the two handlers' subject read uses the binding.
- **Z2 (15): a code value called in a `$_` foreach, map or grep inside a sub hands the callee no `$_`.** `sub run { my $c = shift; for (1, 2) { $c->() } } run(sub { print "[$_]" })` prints `[][]` for perl's `[1][2]`; its writes to `$_` are lost (`apply { $_ .= '!' } @a` leaves `@a`). The producer's wire is right; chalk lowers the pass's `LocalAlias` only where the program "reads `$_`", and it looks for that read in the program's and the package subs' graphs, not the anonymous subs'.
- **Z3 (6): a sort comparator that CALLS a sub writing `$a` or `$b` by name never writes the element.** Audit 15's refusal (Y3) looks at the comparator's own ops and at the calls it hands `$a`/`$b` to; `sub bump { $a .= '.' } sort { bump(); $a cmp $b } @a` is lowered and the element never changes.

- 400 new short programs: SAME 163, REFUSED 175, LOUD 0, WRONG 62 (15.5%). Round 1 (154, the ops a walker may handle itself x seven walk positions): 10 wrong (Z1). Round 2 (145, builtins that store into an argument, then Z1's neighbours): 29 wrong (Z1, all in the neighbours). Round 3 (64, callbacks with package or aliased variables): 11 wrong (Z2 9, Z3 2). Round 4 (37, the three classes' edges): 12 wrong (Z1 2, Z2 6, Z3 4).
- All 400 were run twice by chalk's `tools/audit-probes.pl` and gave the same verdicts (and the 62 WRONG the same output); the 313 kept as chalk rows were run a third time from `t/data/audit-probes` against the new rows, with no "was". Each of the 400 was run under perl 5.44 with six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) and gave one answer, exit 0, nothing on stderr.
- **The verifier flags none of the 62 WRONG wires.**

Three short examples:

- `our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } print "|\n";` prints `[ba][ba]|` for perl's `[ba][bb]|` (Z1, kh255).
- `sub run { my $c = shift; $c->() for 1, 2 } run(sub { print "[$_]" }); print "\n";` prints `[][]` for perl's `[1][2]` (Z2, kh389).
- `my @a = ('b', 'a'); sub bump { $a .= '.' } my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";` prints `[b a][a b]` for perl's `[b. a][a b.]` (Z3, kh319).

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk 4756d644e): `BASELINE.tsv` WRONG 0. The 313 new rows re-run alone match. I did not re-run the whole sweep. | 62 new wrong answers in 3 classes (section 4). |
| (2) Producer placement is mechanical | **NOT MET on these probes** | One handler per op in every walker; the audit-15 rules (`format_stores`, the shared `_translate_subst`, the comparator refusal, `bound_target`) hold on every probe aimed at them. | Z1: two handlers read a package scalar by its SSA binding where every other read of it reads memory. Z3: the comparator refusal does not follow calls. |
| (3) Wire v2 | **MET, with a contract gap** | All 375 wires the loader takes verify; the 25 that do not (L13, `read-unversioned` of `$g`/`$_`) are refused by name. | Z1: a subject that is a stale Constant is a legal wire. Z2: a `LocalAlias` the consumer may treat as a no-op. |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 62 WRONG wires: 0 violations. | The verifier sees none of the three: Z1's subject is a value (no `EntryDef` to version), Z2's wire is right, Z3 writes a package `$a` that is threaded correctly. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

**A name bound in SSA is a value only while nothing else can write the variable.** The walk keeps a package scalar's last store as its SSA binding (`our $g = "aa"` binds `$g` to the Constant), which is sound only while every write to `$g` is one the walk itself binds. A loop's back edge, a call, a `$_[0]` alias, a string `eval` and a symbolic reference all write it without a binding; this is the classic "memory variable promoted to a register past a may-alias store". The rest of the walk already reads package scalars as `EntryDef` at the current memory version; `s///` and `tr///` are the two that still ask the binding first.

**A dropped effect is dropped by whoever decides it is dead.** Z2 is audit 15's Y1 in the consumer: the producer emits the `$_` alias correctly, and chalk decides it is dead from a scan that cannot see every reader. A liveness test must range over every graph a call can reach, code values included, or keep the effect.

**Refusing a write needs the same closure as allowing a read.** Z3: the refusal for "a comparator writes `$a`" is local, while `$a` is a package variable any called sub can write. Audit 14's lesson ("list each op x each walker") becomes here "list each write x each way to reach it".

**Translation validation.** As in audits 6 to 15: the verifier checks memory threading; none of the three classes breaks it. Only the differential run sees them.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl 5.44 under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 400; each exits 0 with nothing on stderr |
| `SoN::Verify` over the 62 WRONG wires | 0 violations |
| second run of all 400 | the same verdicts; the 62 WRONG print the same |
| chalk's `tools/audit-probes.pl` on the 313 kept probes from `t/data/audit-probes` | each verdict as in the sweep; no "was" |
| the 62 WRONG at audit 15's base producer (4269aae8, `git archive` of `lib` into the scratchpad), chalk 4756d644e | 57 WRONG; kh136 kh138 kh139 kh140 REFUSED (L13) and kh298 REFUSED (B::SoN: a grep block with no single predicate value): those 5 are WRONG since the audit-15 fix |
| chalk `t/bootstrap/ir/audit-probe-baseline-keeps-its-comments.t` | passes |
| every `kh*.pl` in chalk has a row and every `kh` row a file | yes |
| producer `t/pre-scan-agrees-with-the-walk.t`'s instrument (it globs `probes/*/*.pl`, so it reads the 62) | run on the 62 alone through `SoN::WireBatch` with WalkCount and ScanAgree, as the test does: 62 compiled, 93 loops compared, 0 disagree, no loop body walked twice. The whole test (corpus + 23k probes) was stopped at the 30-minute background limit and not re-run |

## 4. New probes

400 programs, `kh001`-`kh400`. Each was run under perl 5.44.0 and through B::SoN, chalk T2 and `lli` by chalk's `tools/audit-probes.pl --jobs 3` (probes written to `t/data/audit-probes` and named on the command line). The sweep is `probes/kh/_run1.log`. Every probe prints at each step (inside the body, before and after the op under test) as well as at the end.

Before writing round 1 I listed, for each of the three walks (`_translate_from`, `_walk_branch`, `_walk_loop_body` in `lib/SoN/FromOptree.pm`), the op names it tests by name. Outside control flow (`enterloop`, `cond_expr`, `and`/`or`, `range`, `leave*`, `return`, `die`, the `||=` family) the only op any walk still names is `subst`, and all three now call `_translate_subst` (`:4434`, `:25907`, `:22081`). The one remaining difference: the loop body pops a void `s///`'s value (`:22086`), the main and arm walks leave it to the statement's end. match, `tr`, `substr`, `splice`, `push`, `local`, the assignments, `chop`/`chomp`, `sprintf` and `join` go through `_step` in every walk. Round 1 probed each in all positions anyway: none differs by walk.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| round 1: 22 ops (match `/g` and `pos`, match in list context, `tr` in place, `tr///r` in a list, counting `tr`, 4-argument `substr` void and in a list, lvalue `substr`, `splice`, `push`, `local` read by a sub, list assign, `.=`/`x=`, `chop`, `chomp`, `sprintf` with a `.=` operand, `join` of `s///r`, destructive `s///` in a list, `tr///r` beside a constant, `tr///r` on `$@`), mostly on an `our` scalar, each in the main walk, an `if` arm, a foreach, an arm in a foreach, a foreach in an arm, a `while`, a `map` `kh001`-`kh154` | 154 | 92 | 52 | 0 | 10 |
| round 2a: builtins that store into an argument -- `read` (void, used, offset, into a foreach/map/grep alias, an element, a hash value, a dereference, a package scalar in a loop, in an arm, `while (read ...)`, through `$_[0]`), `sysread` from a pipe, `chomp`/`chop` of two scalars, an array, `my @a = ...`, a hash, a foreach/map/grep alias, two arrays, an arm, a loop; `open` to `\$s` (truncation only, `>`, `>>`, into a foreach or map alias, a handle written in a loop, `select`ed, `printf`, `->print`); `pos` (`/g`, `pos() =`, on a foreach alias read after the loop, `/gc`, `while //g`); lvalue `vec`; 4-argument and lvalue `substr` through a foreach/map/grep alias; 4-argument `select` on a pipe's bits; `local $/` (undef, `\2`, per pass), `local $,`, `local $\`; `each`/`keys`/`values` resetting the iterator (hash and array); `undef` of a scalar, an alias, an array, a hash, an element, in a loop; `study`; `utf8::encode`/`decode`/`upgrade`; `reset`; `formline`/`$^A`; `getc`/`seek`/`tell`; `while (<$fh>)`; in-place `sort`/`reverse`; `$#a =` `kh155`-`kh254` | 100 | 21 | 79 | 0 | 0 |
| round 2b: Z1's neighbours -- the loop kinds (foreach, while, until, C-style, do-while, map, grep, statement modifier), `$main::g`, `$_`, `s///e`, `s///r` then assigned back, two `s///` in a pass, `tr` with a count, an element, a hash value, a dereference, a `local`, a glob alias, a `package` other than main, a loop in a sub, nested loops; then the main walk after a sub writing `$g`, after `f($g)` writing `$_[0]`, after an arm, after `eval {}` `kh255`-`kh299` | 45 | 10 | 6 | 0 | 29 |
| round 3: callbacks -- `(&@)` subs (`apply`, `first`, `mygrep`, `mymap`) whose block reads or writes `$_`, a sub calling `$c->($_)`, reduce-like subs with `local $a`/`$::a`/`local *::b = \$_`; `sort` with `$::a`, `$main::b`, writing them; a comparator that calls a sub writing `$a`/`$b`, `for ($a) { s/// }`, `\$a`, `chop`/`chomp`/`substr`/`vec`/`undef`/list-assign of `$a`, `map`/`grep` over `$a`, `local $_ = $a`, a comparator in another package, a code value; `local *f = \&g`, `local *n = \$x`, `*n = \$x`, `local *n = *m`, `local *l = [...]`, `*f = sub`; `@ISA` set, changed in a loop, `unshift`ed, `local`ised, pushed in an arm; a method redefined, re-`bless`; void and scalar `map`/`grep` writing `$_` `kh300`-`kh363` | 64 | 22 | 31 | 0 | 11 |
| round 4: Z1 after a `while`/foreach that writes `$g`, after `local`, `${"g"}`, `eval '...'`, `chop`, `read`, an in-memory handle, `($g) = ...`, `$g++`, 4-argument `substr`, `undef`, `and`/`or`/`?:` assignments; a sub with `s///` called twice; `state`; `$$r =~ s///` in a loop; Z2 with `$c->() for`, a write, `map`, `grep`, `$h{k}->()`, a method, `&$c`; Z3 through `$::a`, a nested call, a read-only call, `chop`, a code value `kh364`-`kh400` | 37 | 18 | 7 | 0 | 12 |
| **all** | **400** | **163** | **175** | **0** | **62** |

Before counting a shape as new I grepped every earlier probe directory (producer `probes/*`, chalk `t/data/audit-probes`, 25583 + 23691 files). Z1: no earlier probe runs a destructive `s///` or `tr///` on an `our` scalar in a loop that goes round more than once (`kg213` runs one pass; `ke099` aliases `$Y` as the iterator), nor after a sub that writes it. Z2: no earlier probe calls a code value from a `$_` loop inside a sub. Z3: one earlier probe calls a sub from a comparator (`yym04`, `sort { by_num() }`, which writes nothing; REFUSED for its subref comparator).

175 REFUSED, by name. B::SoN 56 (among them: a sort comparator that may write `$a` or `$b` 12; an lvalue `vec` 7; `multiconcat` into a stacked destination that is not a package scalar 7; `chomp`/`chop` of a literal list 6, of an element 2; `s///` on an element or dereference 4; a `local` in a block nested in a loop body 4). The loader 29 (L13, `EntryDef $g`/`$_` read at no memory version, 25 -- the four-argument `substr` and `sprintf`/`.=` on an `our` scalar in a loop, `for (@a) { pos }`, kh374 a package foreach iterator; a called sub refused in its module 4). Chalk T2 90 (a statement `read` 15; `pos()` of what is not a `my` 11; `EntryDef` 9; `splice` 7; a variable a handle writes read before its close 6; a list assignment to an aggregate 5; an `each` beside a `keys`/`values` 4; a statement `EntryWrite` (glob binds) 4; and 29 others named once or twice).

### 4.1 The wrong classes

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| Z1 | A destructive `s///` or a `tr///` on a package scalar substitutes into the value last bound to the name, stale after a loop's back edge or a write the walk does not bind. | 41 | producer (`_subst_target`, the `tr` handler) | yes: a read of a variable in memory at no version, through an SSA binding | 0 |
| Z2 | A code value called in a `$_` loop inside a sub: the anonymous callee reads no `$_`, its writes are lost. | 15 | chalk (`reads_topic` misses anonymous subs; the `LocalAlias` becomes a no-op) | yes: a store (the alias of `$_`) is dropped | 0 |
| Z3 | A sort comparator calling a sub that writes `$a`/`$b` by name: the element is never written. | 6 | producer first (no refusal), chalk second (sorts a copy, as in Y3) | yes: a store through an alias is missing | 0 |

"Side" is where the wire first goes wrong. I read the wires of `kh255` (scratch probe `khx06`, the same program), scratch probes `khy04` (`sub run { my $c = shift; for (1, 2) { $c->() } } run(sub { print "[$_]" })`, WRONG) and `khy05` (the same with a named callee, SAME), and the producer and chalk code that build and read them.

### 4.2 Z1: an `s///` or `tr///` on a package scalar reads its stale binding (41)

```perl
our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } print "|\n";   # perl [ba][bb]|, chalk [ba][ba]|
```

The wire: `%4 = Constant(aa)`, `%6 = EntryWrite($g, %4, MemStart)`, the loop's memory Phi `%11 = Phi(%6, %24)`, and in the body `%19 = RegexSubst(%4, %11)`: the subject is the Constant stored before the loop, on every pass. The store `%24 = EntryWrite($g, %19, %11)` and the read `%25 = EntryDef($g, %24)` for the `print` are right, which is why the first pass is.

- `lib/SoN/FromOptree.pm:27656` (`_subst_target`, the package-target branch): `my $node = $sim->lookup($key) // $name;` -- the subject is the walk's SSA binding of `$main::g` when there is one, and an `EntryDef` with no memory input otherwise. The binding was made by `our $g = "aa"` (and re-made by the `s///` itself, `:27657`), and nothing invalidates it at a loop head, after a call, an `eval`, a `$_[0]` store, a string `eval` or a symbolic reference.
- `lib/SoN/FromOptree.pm:8501` (the `tr` handler in `_step_op`): `$target = $sim->lookup(_stash_key($target)) // $target;` -- the same read for `tr///`/`y///`.
- The neighbouring reads of the same variable go through memory (the `print`'s `EntryDef` at `%24`), so the program prints the substitution of a value it no longer holds.
- Since the audit-15 fix: 4 probes (kh136 kh138-kh140, a destructive `s///` in list context in a loop) were refused by the loader before (the old loop handler left an `EntryDef $g` at no memory version, L13); `_translate_subst` reads the binding instead, which verifies, and is wrong. kh298 (a `grep` block whose `s///` is its predicate) was refused by B::SoN before.

What reaches it: in a loop -- foreach (`my`, `$_`), `while`, `until`, C-style `for`, `do {} while`, `map`, `grep`, `s/// for LIST`, an arm in a loop, a loop in an arm, a nested loop -- every pass after the first; outside a loop -- after `f()` storing `$g`, `f($g)` storing `$_[0]`, an `if` arm storing it, `eval { $g = ...; die }`, `${"g"} = ...`, `eval '$g = ...'`, a sub that `s///`s it. On `our $g`, `$main::g`, `$_` (`s///` and `tr` with no `=~`), a `package P` scalar; destructive `s///` (scalar and list context, `/e`, two in a pass), `tr`/`y` in place and counting. Not reached: a `my` scalar (`_address_taken` demotes it and reads memory), `s///r` (it stores nothing, and its subject is read where it stands), an element or a hash value (refused by name), a loop in a sub where `$g` was bound in no outer walk (`kh287`, `kh383`, SAME), a write the walk binds (`$g = ...` in the same walk, `$g++`, `chop $g`, `($g) = ...`, `substr($g, ...)`: SAME).

| probe | program | perl | chalk |
|---|---|---|---|
| kh/kh031 | `our $g = "abc"; for my $i (1, 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } print "\|\n";` | `[3ABC][0ABC]\|` | `[3ABC][3ABC]\|` |
| kh/kh032 | `our $g = "abc"; my $c = 1; for my $i (1, 2) { if ($c) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } } print "\|\n";` | `[3ABC][0ABC]\|` | `[3ABC][3ABC]\|` |
| kh/kh033 | `our $g = "abc"; my $c = 1; if ($c) { for my $i (1, 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } } print "\|\n";` | `[3ABC][0ABC]\|` | `[3ABC][3ABC]\|` |
| kh/kh034 | `our $g = "abc"; my $i = 0; while ($i++ < 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } print "\|\n";` | `[3ABC][0ABC]\|` | `[3ABC][3ABC]\|` |
| kh/kh035 | `our $g = "abc"; my @o = map { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; 0 } 1, 2; print "\|\n";` | `[3ABC][0ABC]\|` | `[3ABC][3ABC]\|` |
| kh/kh136 | `our $g = "aa"; for my $i (1, 2) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } print "\|\n";` | `1[1][ba]1[1][bb]\|` | `1[1][ba]1[1][ba]\|` |
| kh/kh137 | `our $g = "aa"; my $c = 1; for my $i (1, 2) { if ($c) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } } print "\|\n";` | `1[1][ba]1[1][bb]\|` | `1[1][ba]1[1][ba]\|` |
| kh/kh138 | `our $g = "aa"; my $c = 1; if ($c) { for my $i (1, 2) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } } print "\|\n";` | `1[1][ba]1[1][bb]\|` | `1[1][ba]1[1][ba]\|` |
| kh/kh139 | `our $g = "aa"; my $i = 0; while ($i++ < 2) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } print "\|\n";` | `1[1][ba]1[1][bb]\|` | `1[1][ba]1[1][ba]\|` |
| kh/kh140 | `our $g = "aa"; my @o = map { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; 0 } 1, 2; print "\|\n";` | `1[1][ba]1[1][bb]\|` | `1[1][ba]1[1][ba]\|` |
| kh/kh255 | `our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh256 | `our $g = "abc"; for my $i (1, 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } print "\|\n";` | `[3ABC][0ABC]\|` | `[3ABC][3ABC]\|` |
| kh/kh257 | `our $g; $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh258 | `our $g = "aa"; my $i = 0; while ($i++ < 2) { $g =~ s/a/b/; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh259 | `our $g = "aa"; my @o = map { $g =~ s/a/b/; $g } 1, 2; print "[@o]\|\n";` | `[ba bb]\|` | `[ba ba]\|` |
| kh/kh260 | `our $g = "aa"; for my $i (1, 2) { my $c = 1; if ($c) { $g =~ s/a/b/ } print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh263 | `$main::g = "aa"; for my $i (1, 2) { $main::g =~ s/a/b/; print "[$main::g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh264 | `$_ = "aa"; for my $i (1, 2) { s/a/b/; print "[$_]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh265 | `$_ = "abc"; for my $i (1, 2) { my $n = tr/a-c/A-C/; print "[$n$_]"; } print "\|\n";` | `[3ABC][0ABC]\|` | `[3ABC][3ABC]\|` |
| kh/kh266 | `our $g = "aa"; sub f { $g = "zz" } f(); $g =~ s/z/y/; print "[$g]\|\n";` | `[yz]\|` | `[aa]\|` |
| kh/kh267 | `our $g = "aa"; sub f { $g = "zz" } $g =~ s/a/b/; f(); $g =~ s/z/y/; print "[$g]\|\n";` | `[yz]\|` | `[ba]\|` |
| kh/kh268 | `our $g = "aa"; sub f { $g = "zz" } f(); my $n = ($g =~ tr/z/y/); print "[$n$g]\|\n";` | `[2yy]\|` | `[0aa]\|` |
| kh/kh269 | `our $g = "aa"; sub f { $g =~ s/a/c/ } f(); $g =~ s/a/b/; print "[$g]\|\n";` | `[cb]\|` | `[ba]\|` |
| kh/kh274 | `our $g = "aa"; for my $e ($g) { $e = "zz" } $g =~ s/z/y/; print "[$g]\|\n";` | `[yz]\|` | `[aa]\|` |
| kh/kh275 | `our $g = "aa"; eval { $g = "zz"; die "x\n" }; $g =~ s/z/y/; print "[$g]\|\n";` | `[yz]\|` | `[aa]\|` |
| kh/kh278 | `our $g = "aa"; sub f { $_[0] = "zz" } f($g); $g =~ s/z/y/; print "[$g]\|\n";` | `[yz]\|` | `[aa]\|` |
| kh/kh279 | `our $g = "aa"; $g =~ s/a/b/ for 1, 2; print "[$g]\|\n";` | `[bb]\|` | `[ba]\|` |
| kh/kh280 | `our $g = "aa"; for my $i (1, 2) { $g =~ tr/ab/bc/; print "[$g]"; } print "\|\n";` | `[bb][cc]\|` | `[bb][bb]\|` |
| kh/kh281 | `our $g = "aa"; for my $i (1, 2) { $g =~ s/(a)/uc $1/e; print "[$g]"; } print "\|\n";` | `[Aa][AA]\|` | `[Aa][Aa]\|` |
| kh/kh286 | `our $g = "aa"; my $c = 1; if ($c) { for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh288 | `our $g = "aa"; for my $i (1, 2) { for my $j (1) { $g =~ s/a/b/; } print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh289 | `package P; our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh290 | `our $g = "aa"; for my $i (1, 2) { my $m = ($g =~ /^b/) ? 1 : 0; $g =~ s/a/b/; print "[$m$g]"; } print "\|\n";` | `[0ba][1bb]\|` | `[0ba][1ba]\|` |
| kh/kh291 | `our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/; my $n = () = $g =~ /b/g; print "[$n]"; } print "\|\n";` | `[1][2]\|` | `[1][1]\|` |
| kh/kh294 | `our $g = "aa"; for (my $i = 0; $i < 2; $i++) { $g =~ s/a/b/; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh295 | `our $g = "aa"; my $i = 0; until ($i++ >= 2) { $g =~ s/a/b/; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh297 | `our $g = "aa"; my @a = (1, 2); for (@a) { $g =~ s/a/b/; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh298 | `our $g = "aa"; my @o = grep { $g =~ s/a/b/ } 1, 2, 3; print scalar(@o), "[$g]\|\n";` | `2[bb]\|` | `3[ba]\|` |
| kh/kh299 | `our $g = "aa"; for my $i (1, 2) { $g =~ s/a/b/ if $i; print "[$g]"; } print "\|\n";` | `[ba][bb]\|` | `[ba][ba]\|` |
| kh/kh367 | `our $g = "aa"; { no strict 'refs'; ${"g"} = "zz" } print "[$g]"; $g =~ s/z/y/; print "[$g]\n";` | `[zz][yz]` | `[zz][aa]` |
| kh/kh368 | `our $g = "aa"; eval '$g = "zz"'; print "[$g]"; $g =~ s/z/y/; print "[$g]\n";` | `[zz][yz]` | `[zz][aa]` |

### 4.3 Z2: a code value called in a `$_` loop inside a sub sees no `$_` (15)

```perl
sub run { my $c = shift; $c->() for 1, 2 } run(sub { print "[$_]" }); print "\n";   # perl [1][2], chalk [][]
```

The producer's wire of `main::run` is right: each pass makes `LocalAlias(_, Ref(Subscript(list, i)))` on the control chain, and the indirect `Call` takes it as its control and memory input. It is the same shape as the SAME program with a named callee (`for (@_) { show() }`).

- Chalk `lib/Chalk/Target/LLVM/Builder/Control.pm:305`: a `$_` `LocalAlias` is lowered only `if ($b->reads_topic || $b->topic_alias)`; otherwise it emits nothing (the comment: "only code reading the global $_ needs it -- none in the program, a no-op").
- `Control.pm:1340` `reads_topic` looks for a read of `$main::_` in `_all_nodes` (`lib/Chalk/Target/LLVM/Builder.pm:392`): the program's graph, every package sub's, ADJUST and phase blocks -- not the anonymous subs'. The callee's `EntryDef $_` is in an anonymous sub, so the program "never reads `$_`", and the alias is dropped. `topic_alias` (`:1357`) scans the same set for writes, so an anonymous callee's write to `$_` is not seen either.
- Checked: the same program with any package sub that reads `$_` (`sub z { my $q = $_ }`, never called) is SAME.

What reaches it: `$c->()`, `&$c`, `$_[0]->()`, `$h{k}->()`, `$c->() for LIST`, `for (@_)`, `for (@a)`, `map { $c->() }`, `grep { $c->() }` in a sub; `(&@)` subs in the List::Util style (`apply`, `first`, `mygrep`, `mymap`), their blocks reading `$_` or writing it (`.=`, `s///`, `++`, `*=`); in an arm. Not reached: the same loop at the top level (B::SoN resolves `$c` to the anonymous sub and calls it directly; scratch probe `khy02` SAME), a named callee (`kh394`'s method too), `$c->($_)` with the callee reading `$_[0]` (refused by name, a foreach over `@_` written).

| probe | program | perl | chalk |
|---|---|---|---|
| kh/kh300 | `sub apply(&@) { my $c = shift; $c->() for @_; return } my @a = ('a', 'b'); apply { $_ .= '!' } @a; print "[@a]\n";` | `[a! b!]` | `[a b]` |
| kh/kh301 | `sub apply(&@) { my $c = shift; for (@_) { $c->() } return } my @a = ('a', 'b'); apply { s/a/A/ } @a; print "[@a]\n";` | `[A b]` | `[a b]` |
| kh/kh302 | `sub apply(&@) { my $c = shift; $c->() for @_; return } my @a = ('a', 'b'); my $k = 1; if ($k) { apply { $_ .= '!' } @a } print "[@a]\n";` | `[a! b!]` | `[a b]` |
| kh/kh304 | `sub first(&@) { my $c = shift; for (@_) { return $_ if $c->() } return undef } my @a = ('a', 'b'); my $f = first { $_ eq 'b' } @a; print "[$f][@a]\n";` | `[b][a b]` | `[][a b]` |
| kh/kh305 | `sub first(&@) { my $c = shift; for (@_) { return $_ if $c->() } return undef } my @a = ('xa', 'b'); my $f = first { s/x// } @a; print "[$f][@a]\n";` | `[a][a b]` | `[][xa b]` |
| kh/kh306 | `sub mygrep(&@) { my $c = shift; my @r; for (@_) { push @r, $_ if $c->() } return @r } my @a = (1, 2, 3); my @g = mygrep { $_ % 2 } @a; print "[@g][@a]\n";` | `[1 3][1 2 3]` | `[][1 2 3]` |
| kh/kh307 | `sub mygrep(&@) { my $c = shift; my @r; for (@_) { push @r, $_ if $c->() } return @r } my @a = (1, 2, 3); my @g = mygrep { $_++ % 2 } @a; print "[@g][@a]\n";` | `[2 4][2 3 4]` | `[2][1 2 3]` |
| kh/kh308 | `sub mymap(&@) { my $c = shift; my @r; push @r, $c->() for @_; return @r } my @a = (1, 2); my @m = mymap { $_ * 2 } @a; print "[@m][@a]\n";` | `[2 4][1 2]` | `[0 0][1 2]` |
| kh/kh309 | `sub mymap(&@) { my $c = shift; my @r; push @r, $c->() for @_; return @r } my @a = (1, 2); my @m = mymap { $_ *= 2 } @a; print "[@m][@a]\n";` | `[2 4][2 4]` | `[0 0][1 2]` |
| kh/kh389 | `sub run { my $c = shift; $c->() for 1, 2 } run(sub { print "[$_]" }); print "\n";` | `[1][2]` | `[][]` |
| kh/kh390 | `sub run { my $c = shift; my @a = ("a", "b"); $c->() for @a; print "[@a]" } run(sub { $_ .= "!" }); print "\n";` | `[a! b!]` | `[a b]` |
| kh/kh391 | `sub run { my $c = shift; my @r = map { $c->() } 1, 2; print "[@r]" } run(sub { $_ * 3 }); print "\n";` | `[3 6]` | `[0 0]` |
| kh/kh392 | `sub run { my $c = shift; my @r = grep { $c->() } 1, 2, 3; print "[@r]" } run(sub { $_ % 2 }); print "\n";` | `[1 3]` | `[]` |
| kh/kh393 | `my %h = (k => sub { print "[$_]" }); sub run { $h{k}->() for 1, 2 } run(); print "\n";` | `[1][2]` | `[][]` |
| kh/kh395 | `sub run { my $c = shift; for (1, 2) { &$c } } run(sub { print "[$_]" }); print "\n";` | `[1][2]` | `[][]` |

### 4.4 Z3: a comparator's callee writing `$a`/`$b` (6)

```perl
my @a = ('b', 'a'); sub bump { $a .= '.' } my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";   # perl [b. a][a b.], chalk [b a][a b]
```

- `lib/SoN/FromOptree.pm:26577` `_comparator_writes_ab` (audit 15's Y3 refusal) walks the comparator's own ops: a write of a `gvsv` `$a`/`$b` (`_op_writes_key`), or `$a`/`$b` handed to a call that may write an argument (`_call_may_write_an_argument`). A call that takes no argument and writes the package `$a` by name is neither.
- Behind it, chalk sorts copies (`lib/Chalk/Target/LLVM/Builder/Containers.pm`, as in Y3): with the comparator lowered, the write lands in the package `$a`, not the element.

What reaches it: a named sub (`$a` or `$::a`), a sub calling one that writes, a code value (`my $f = sub { $a .= '.' }; sort { $f->(); ... }`), `chop $a` in a callee. A callee that only reads `$a` (`kh398`) is SAME.

| probe | program | perl | chalk |
|---|---|---|---|
| kh/kh319 | `my @a = ('b', 'a'); sub bump { $a .= '.' } my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| kh/kh320 | `my @a = ('b', 'a'); sub bumpb { $b .= '.'; 0 } my @s = sort { bumpb() \|\| $a cmp $b } @a; print "[@a][@s]\n";` | `[b a.][a. b]` | `[b a][a b]` |
| kh/kh396 | `our ($x, $y); sub bump { $::a .= "." } my @a = ("b", "a"); my @s = sort { bump(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| kh/kh397 | `my @a = ("b", "a"); sub inner { $a .= "." } sub outer { inner() } my @s = sort { outer(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| kh/kh399 | `my @a = ("bb", "a"); sub cut { chop $a if length $a > 1 } my @s = sort { cut(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b a][a b]` | `[bb a][a bb]` |
| kh/kh400 | `my @a = ("b", "a"); my $f = sub { $a .= "." }; my @s = sort { $f->(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |

### 4.5 Does any WRONG touch the memory model?

All three do. Z1 is a read of a variable that lives in memory taken from an SSA binding instead of a memory version: the classic stale register past a may-alias store, here past a loop's back edge or a call. Z2 is a store (the dynamic alias of `$_`) that the consumer decides is dead. Z3 is a store through an alias (`$a` is the element) that the wire cannot say and the producer does not refuse. None breaks the threading the verifier checks: Z1's subject is a Constant (no `EntryDef` to version), Z2's wire is right, and Z3's write is to a package `$a` that is threaded correctly.

## 5. Recommendations, ranked

1. **Z1: read a package scalar's subject from memory in `s///` and `tr///`, as every other read of it is.** In `_subst_target` (`:27656`) and the `tr` handler (`:8501`), use the `EntryDef` at the current memory version (the `gvsv` read's own rule) instead of `$sim->lookup($key)`; or drop the package key's binding at every loop head, call, `eval` and arm merge. The first is one rule in two places. Then probe `s///`, `tr`, `y` and `s///e` on `our`, `$main::g`, `$_` and another package's scalar, in each loop kind and after each write the walk does not bind (sub, `$_[0]`, arm, `eval`, string `eval`, symbolic reference).
2. **Z2: make `reads_topic` and `topic_alias` see the anonymous subs** (chalk `Builder.pm:392` `_all_nodes`, or a scan of every graph the wire holds), or lower a `$_` `LocalAlias` whenever an indirect call may run while it is in force. Probe `$c->()`, `&$c`, `$_[0]->()`, a hash-held code value, a method, with the callee reading and writing `$_`.
3. **Z3: refuse a comparator that calls anything that may write `$a`/`$b`** (`_comparator_writes_ab`): a named sub whose ModSet holds the package `$a`/`$b`, or any call of a code value, until the wire can say the comparator's `$a`/`$b` are the list's elements.
4. The 25 L13 refusals here (4-argument `substr`, `sprintf`/`.=` on an `our` scalar in a loop) are the same family as Z1: a package scalar read at no memory version; once Z1's rule is in, they may lower.

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet, chalk's `wire-verify.t` and `audit-probes.t` over the whole set, nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over.
- The whole `t/pre-scan-agrees-with-the-walk.t` (stopped at 30 minutes); its instrument was run on the 62 new files only.
- `SON_NO_PROMOTE=1` was not run on the 62.
- Whether chalk's own lib has a Z1, Z2 or Z3 shape was not scanned.
- `recv` was not probed (it needs a socket pair from `Socket`); `sysread` only from a pipe, which T2 refuses.
- `warn` and output to STDERR were not probed: the runner compares stdout and the exit status.
- Z3's chalk half is read from the code path, as Y3's was, not from emitted LLVM.
- The 62 WRONG were run at audit 15's base producer with today's chalk, not at audit 15's chalk.
- The probes are hand-written. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
