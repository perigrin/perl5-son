# Eleventh final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-10)

Producer worktree `a11-p`, branch `audit-11`, 5e26ee08 (audit 10's T1 fixed). Chalk worktree `a11-c`, branch `audit-11-c`, cc03a87b5. No code was changed. The commits are this file, 30 probes in `docs/research/son-ir-audit-2026-11-19/probes/kc/` (the 29 WRONG and, in `unverified/`, one whose wire breaks a verifier rule), one README paragraph and one memory note here; and in chalk the other 172 probes as `t/data/audit-probes/kc*.pl` with their `BASELINE.tsv` rows. It follows the ten final audits; read `2026-12-08-memory-model-final-audit-10.md` first.

**This audit ran on Opus, at the owner's request, in place of the usual Fable audit.** It is small, as audits 9 and 10 were: 202 hand-written probes, no generator.

## Verdict

**The gates hold. 202 new probes, aimed at T1's neighbours and at memory-model shapes no audit covered, found 29 silent wrong answers in two producer classes, U1 and U2. Both are T1's lesson again: T1's fix reached the `op=` binop, `++`/`--`, `substr` and `tr`, and missed `.=` (a multiconcat) and `\(...)` of an assignment. Neither is in chalk's lib.**

- 202 new short programs: SAME 110, REFUSED 63, LOUD 0, WRONG 29 (14.4%). First round, 153 programs over twelve areas: 2 wrong (1.3%). Second and third rounds, 49 written around those two: 27 wrong.
- All 29 were run three times (twice as here, once with `SON_NO_PROMOTE=1`) and were WRONG each time. Each of the 202 was run under perl 5.44 with six hash seeds and gave one answer, exit 0, nothing on stderr.
- **U1 (23): a `.=` on an assignment whose source is not a `my` scalar -- `(my $x = $h{k}) .= 'z'`, `($x = $a[0]) .= ...`, `(my $x = $_[0]) .= ...`, `(my $x = $Y) .= ...` with `our $Y`, `($o{x} = $h{k}) .= ...` -- appends to the source; the target keeps the source's old value.** No reference or `tr` is needed: an element is always read from memory. Perl compiles a constant or interpolated `.=` to a `multiconcat` APPEND, whose handler takes the node under its operands as the destination by its class. Producer.
- **U2 (6): a reference to an assignment into an already declared scalar, `\($t = $s)`, is a reference to the source when the source lives in memory (a `my` scalar with `\$s` taken, an array element); `$t` is never stored. The target may be a `my` or an `our` scalar.** The refusal for a reference to an assignment covers only a `my` declared in place (`\(my $t = $s)`) and `substr`/`vec`/`pos`. Producer.
- `.=` on a copy of a `my` scalar is refused by name, and `.= $h{k}` (a `concat` binop, not a `multiconcat`) is SAME: the binop path is the one T1 fixed.
- **The verifier flags none of the 29.** It flags 1 of the 202 wires (`kc183`, `alias-not-private`, a foreach alias read after a store), and chalk's loader refuses that program (L11).
- No WRONG in in-place ops on elements, derefs, `local`, lvalue `substr`/`vec`/`pos`; foreach aliases; references to elements kept across `@a = ...`, `%h = ...`, `shift`, `splice`, `delete`, `$#a =`; nested stores and autovivification in loops; string increment; `wantarray`; `sort`/`reverse`/`map` in place; `each`/`delete` during loops; `sprintf`/`join` over aliased operands; the `//=` memo shapes chalk's lib uses.

Four short examples:

- `my %h = (k => 'ab'); (my $x = $h{k}) .= 'z'; print "$x $h{k}\n";` prints `ab abz` for perl's `abz ab`.
- `our $Y = $ENV{CHALK_NO_SUCH} // 'ab'; (my $x = $Y) .= 'z'; print "$x $Y\n";` prints `ab abz` for perl's `abz ab`.
- `my %h = (a => 'x', b => 'y'); my @o; for my $k (sort keys %h) { (my $n = $h{$k}) .= '::'; push @o, $n } print "@o $h{a}$h{b}\n";` prints `x y x::y::` for perl's `x:: y:: xy`.
- `my $s = $ENV{CHALK_NO_SUCH} // 'abc'; my $r = \$s; my $t; my $q = \($t = $s); $$q .= 'z'; print "$s $t\n";` prints `abcz abc` for perl's `abc abcz`.

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk cc03a87b5): `BASELINE.tsv` 23861 rows, WRONG 0 (counted here). With this audit's 172 rows it is 24033; I did not re-run the whole sweep. | 29 new wrong answers in 2 classes (section 4). |
| (2) Producer placement is mechanical | **MET as far as this audit sees** | No WRONG is a misplaced node, a missing `mem_in`, an eval edge or a loop. In each U1 wire the `Assign` sits on the chain where perl runs the `.=`. | U1 stores to the source, U2 refers to the source: what the node names is wrong, not where it stands (as T1, S2). |
| (3) Wire v2 | **MET** | All 202 wires are version 2 (`SoN::Verify::verify` ran over each). | Audit 9's caveat again: the wire does not tell a read meant as a value from one meant as the place an op writes. |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 202 wires: 1 probe breaks a rule (`kc183`); chalk refuses it at load. | The verifier flags none of the 29: each threads memory correctly and stores to, or refers to, the wrong variable. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

Only what this audit touched.

**Value or place (Clang's lvalue-to-rvalue conversion).** Audits 9 and 10 again, in two more ops. `($x = $y) .= 'z'` and `\($x = $y)` operate on `$x`, the place the assignment returns. After the `sassign` the producer's stack holds what the assignment left, the read of `$y`; a handler that asks the stack "which place?" by node class (`Subscript`, `PostfixDeref`, `EntryDef`, `PadAccess`) gets `$y`. T1's fix put the right question in one function, `_assigned_my_targ` (`FromOptree.pm:19396`), and routed four handlers through it. The `multiconcat` handler and the `srefgen` handler still ask the stack.

**Translation validation.** As in audits 6 to 10: the verifier checks memory threading, and U1/U2 thread memory correctly. Only the differential run sees them.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl 5.44 under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 202; each exits 0 with nothing on stderr |
| `SoN::Verify` over the 202 wires | 1 probe, 1 violation: `kc183`, `alias-not-private` (a foreach's per-pass item read by a `Call` after an `Assign` may store it). Chalk refuses it at load (L11). Moved to `probes/kc/unverified/`; not in chalk's set. |
| every probe has a wire | yes, 202 of 202 |
| second and third run of all 202 | the same verdicts |
| `SON_NO_PROMOTE=1` on the 29 WRONG | 29 WRONG |
| chalk's `tools/audit-probes.pl` on 25 of the new rows (REFUSED of each kind, some SAME) | each verdict as recorded |
| chalk `t/bootstrap/ir/audit-probe-baseline-keeps-its-comments.t` | passes |

## 4. New probes

202 programs, `kc001`-`kc202`. Each was run under perl 5.44.0 and through B::SoN, chalk T2 and `lli` (`--jit-kind=orc-lazy`) by chalk's `AuditProbe::run_all`, 4 jobs, nothing else running. The sweep is `probes/kc/_run1.log`.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| in-place ops on copies, T1's neighbours `kc001`-`kc030` | 30 | 19 | 9 | 0 | 2 |
| in-place ops on elements, derefs, `local`, lvalue `substr`/`vec`/`pos` `kc031`-`kc051` | 21 | 10 | 11 | 0 | 0 |
| foreach aliases `kc052`-`kc060` | 9 | 7 | 2 | 0 | 0 |
| references to elements kept across stores `kc061`-`kc075` | 15 | 13 | 2 | 0 | 0 |
| nested stores, autovivification in loops `kc076`-`kc093` | 18 | 16 | 2 | 0 | 0 |
| string increment `kc094`-`kc103` | 10 | 10 | 0 | 0 | 0 |
| `wantarray` `kc104`-`kc110` | 7 | 5 | 2 | 0 | 0 |
| `sort`/`reverse`/`map` in place `kc111`-`kc120` | 10 | 6 | 4 | 0 | 0 |
| `splice` `kc121`-`kc128` | 8 | 0 | 8 | 0 | 0 |
| `each`/`delete` during loops `kc129`-`kc136` | 8 | 3 | 5 | 0 | 0 |
| `sprintf`/`join` over aliased operands `kc137`-`kc148` | 12 | 10 | 2 | 0 | 0 |
| chalk lib's `//=` and `.=` shapes `kc149`-`kc153` | 5 | 3 | 2 | 0 | 0 |
| second round `kc154`-`kc195` (U1/U2's neighbours) | 42 | 7 | 11 | 0 | 24 |
| third round `kc196`-`kc202` (U1/U2's edges, `$1` copies) | 7 | 1 | 3 | 0 | 3 |
| **all** | **202** | **110** | **63** | **0** | **29** |

What the first round is aimed at, beyond its group names: every `op=` (`/= %= >>= |= &= ^=`), `.=`, `||=`/`//=`/`&&=`, `chop`/`chomp`, `s///`, `tr`, `++`, `x=`, lvalue and 4-argument `substr`, `vec` on `($x = $y)`, `(my $x = $y)`, `our` sources, element and deref sources, chained assignments and op=s, a foreach over an assignment, an assignment passed to a sub that writes `$_[0]`, `\($t = $s)`, `${\ (my $t = $s)}`, `map` over an assignment, `local $_ = $s`; op=s, `chop`/`chomp` of arrays and hashes, `||=`/`//=`/`&&=` over elements in a foreach, `local` on package scalars, hash and array elements with in-place ops and a sub reading the global, `pos`; aliases over slices, `values`, two arrays, a deref, a scalar, `@_`; `\$a[i]` and `\$h{k}` across `@a = ...`, `%h = ...`, `shift`, `unshift`, `splice`, `delete`, `$#a = 0`, a `push` through a reference, `\(@a)`, `\($x, $y)`, `map { \$_ }`; `push @{$h{...}}` in loops, counting hashes, matrices, `exists` and a foreach that autovivify, shallow copies of nested hashes, a work queue drained by `shift`; magic `++` on `Zz`, `a9`, `zZ9`, `09`, `''`, `undef`, `1.5`, `' 3'`, elements and hash refs, `--` on a string; `wantarray` in list, scalar, void, interpolation, a hash and array constructor, a returned call, `() =`; `sort`/`reverse` back into the array, a foreach over `sort` and `reverse` (they return aliases) writing, `sort` of array refs; `splice` in five forms and in loops; `each` with `delete`, `each @a`, `delete $a[i]`, `delete local`, iterator reset by `keys`; `sprintf '%d %d', $x, $x++`, `join ',', $x, ($x = 5), $x`, `$x . $x++`, a sub writing `$_[0]` inside a `join`'s list, `push` inside a `join`; and chalk's lib: `$h{k} //= $b->{n}++`, `my $memo = $st->{body}{$k} //= {}`, `return $g->{const}{"i$v"} //= {...}`, `$lit .= $c[++$i]`, `($i = $1) =~ s///`.

63 REFUSED, by name. B::SoN 33: an assignment as the target of an `op=` 6 (`.=` on a copy of a `my` scalar, which U1 is the other half of), `||=` into other than a lexical scalar or an element 3 (two on an assignment, one on a foreach alias), a reference to an assignment into a `my` 3 (U2's refused half), an lvalue `vec` 3, `s///` into a `substr` of other than a `my` 2, `x=` of a list 2, a foreach over `sort`/`reverse` that writes 2, `//=` into an element read across another write 2, `chop`/`chomp` of an array, a deref and a hash 3, a string `op=` on `substr`, `local` on an element, `delete local`, a reference to a package foreach iterator, `last` in a loop body, nested `and`/`or` in a loop body, an untranslatable op in a guarded arm. Chalk T2 27: `splice` 9 (each of its group, and `kc064`), a local, a four-argument `substr` of what is not a kept `my`, a scalar deref through a reference T2 does not make 2, a reference to a hash element B::SoN gives no place, a slice aliased where it may be written, a store through an element not made a container first, a list-returning sub in a context its uses do not agree with, a sub returning a list as one value, a list assignment to an array, a slice as a scalar, `aeach`, a statement `delete`, `sprintf` of a list 2, a read through a reference waiting across a hash store, a capture read where the match may have failed, a local of an element restored other than once. Chalk's loader 3: `kc183` (L11), `kc060` and `kc184` (a called sub refused in its module).

No LOUD. Audit 10's `kb208` (two-level autovivifying store, LOUD) has SAME neighbours here: `$d->{x}[2]{y} = 'v'` (`kc091`), `$a[1][0] = 'p'` (`kc092`).

### 4.1 The wrong classes

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| U1 | A `.=` compiled to a `multiconcat` APPEND, on `(my $x = SRC)` / `($x = SRC)` / `($o{x} = SRC)` with SRC an element, a hash-ref element, `$_[0]` or a package scalar, appends to SRC; the target keeps SRC's old value. | 23 | producer | no: the `Assign` is placed right and stores to the wrong place | 0 |
| U2 | `\($t = $s)` with `$t` declared before (a `my` or `our`) and `$s` in memory (`\$s` taken, an array element) is a reference to `$s`; `$t` is never stored. | 6 | producer | no: the `Ref` names the wrong variable | 0 |

"Side" is where the wire first goes wrong. I read the wires of `kc154` and `kc014` and the producer code that builds each.

### 4.2 U1: a `.=` on an assignment from an element or a package scalar (23)

```perl
my %h = (k => 'ab'); (my $x = $h{k}) .= 'z'; print "$x $h{k}\n";   # perl abz ab, chalk ab abz
```

The optree: `multiconcat("z",1) vKS/APPEND` over `sassign` (`multideref($h{"k"})`, `padsv[$x] LVINTRO`). The wire of `kc154`: `Subscript [%h, "k"]` (6, the sassign's source read); `Concat [DefinedOr(6, ""), "z"]` (14); `Assign [6, 14]` (15), the store into `$h{k}`. `$x` is bound to node 6 and has no store; the print reads node 6 for `$x` and a later read of `$h{k}` for `$h{k}`.

The producer code (`lib/SoN/FromOptree.pm`, the `multiconcat` handler from `:13855`):

- `:13911`: the APPEND form pops the node under the operands as `$pkg_target` -- for `(my $x = $h{k}) .= ...` that is what the `sassign` left, the read of `$h{k}`.
- `:13921-13925`: `$elem_dest` is that node when its class is `Subscript` or a one-input `$` `PostfixDeref`; the element arm (`:13951-13975`) stores `$old . ...` into it.
- `:13928-13933`: the refusal "an assignment used as the target of an op=" runs only when the popped node is neither an element nor an `EntryDef`; a `my` scalar source (a value, or `PadAccess`) is refused, an element or `our` source is not.
- With an `our $Y` source the popped node is an `EntryDef` and the package-scalar arm (`:14043` on) stores into `$Y`.

`_assigned_my_targ` (`:19396`), T1's rule, is not asked. `.= $h{k}` compiles to a `concat` binop (the `op=` path T1 fixed) and is SAME (`kc190`).

| probe | program | perl | chalk |
|---|---|---|---|
| kc/kc154 | `my %h = (k => 'ab'); (my $x = $h{k}) .= 'z'; print "$x $h{k}\n";` | `abz ab` | `ab abz` |
| kc/kc155 | the same with `my $r = \$h{k};` | `abz ab` | `ab abz` |
| kc/kc156 | `my @a = ('ab'); my $r = \$a[0]; (my $x = $a[0]) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc157 | `my @a = ('ab'); (my $x = $a[0]) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc160 | `my $h = { k => 'ab' }; (my $x = $h->{k}) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc161 | `... my $r = \$h{k}; my $x; ($x = $h{k}) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc167 | `for my $k (sort keys %h) { (my $n = $h{$k}) .= '::'; push @o, $n } print "@o $h{a}$h{b}\n";` | `x:: y:: xy` | `x y x::y::` |
| kc/kc168 | `sub f { (my $x = $_[0]) .= 'z'; $x } my $v = 'ab'; print f($v), " $v\n";` | `abz ab` | `ab abz` |
| kc/kc169 | `(my $n = $o->{n}) .= 'z';` on a blessed hash | `abz ab` | `ab abz` |
| kc/kc170 | `my @a = ('p', 'q'); my $r = \@a; (my $x = $a[$i]) .= 'z'; print "$x @a\n";` | `qz p q` | `q p qz` |
| kc/kc175 | `... our $X; ($X = $h{k}) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc176 | `my $r = \%h; (my $x = $h{k}) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc177 | `for my $v (values %h) { } (my $x = $h{k}) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc180 | `my $r = \$h{k}; (my $x = $h{k}) .= 'z'; print "$x $h{k} $$r\n";` | `abz ab ab` | `ab abz abz` |
| kc/kc181 | `sub g { $h{k} } (my $x = $h{k}) .= 'z'; print "$x ", g(), "\n";` | `abz ab` | `ab abz` |
| kc/kc185 | `our $Y = ... // 'ab'; (my $x = $Y) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc191 | `my $x; ($x = $h{k}) .= 'z' for 1 .. 2;` | `abz ab` | `abz abzz` |
| kc/kc192 | `my $n = length((my $x = $h{k}) .= 'zz');` | `4 abzz ab` | `2 ab abzz` |
| kc/kc193 | `my @a = (['ab']); (my $x = $a[0][0]) .= 'z';` | `abz ab` | `ab abz` |
| kc/kc194 | `my %o; ($o{x} = $h{k}) .= 'z'; print "$o{x} $h{k}\n";` | `abz ab` | `ab abz` |
| kc/kc196 | `(my $x = $h{k}) .= "-$n-";` | `ab-7- ab` | `ab ab-7-` |
| kc/kc199 | `my $r = \$h{k}; (my $x = $h{k}) .= 'z'; $$r .= 'y';` | `abz aby` | `ab abzy` |
| kc/kc024 | `my $r = \$h{k}; (my $x = $h{k}) .= 'z'; (my $w = $h{k}) =~ s/a/A/; print "$x $w $h{k}\n";` | `abz Ab ab` | `ab Abz abz` |

Neighbours that are right or refused: `.=` on a copy of a `my` scalar, in memory or not, refused (`kc003`, `kc004`, `kc159`, `kc186`, `kc202`); a closure source refused (`kc197`); `.= $h{k}` SAME (`kc190`); `+= -= *= **= <<= --`, `++`, `chop`, `chomp`, `s///`, `tr`, 4-arg `substr` on the same element copies SAME (`kc171`-`kc174`, `kc178`, `kc179`); `x=` and `||=`/`//=`/`&&=` on them refused (`kc158`, `kc182`).

### 4.3 U2: a reference to an assignment into a declared scalar (6)

```perl
my $s = $ENV{CHALK_NO_SUCH} // 'abc'; my $r = \$s; my $t; my $q = \($t = $s); $$q .= 'z'; print "$s $t\n";   # perl abc abcz, chalk abcz abc
```

The wire of `kc014`: `PadAccess $s` (8, the sassign's source read); `Ref [8]` (9); the `.=` through `$q` stores `PostfixDeref [9]` (`Assign` 17), that is `$s`. No node stores `$t`; the print reads node 8 for `$t`.

The producer code: the `srefgen`/`refgen` handler (`lib/SoN/FromOptree.pm:9215` on) refuses "a reference to an assignment (`\($v = ...)`) is to its target" (`:9258-9262`) only when the assignment's subtree holds a `padsv`/`padsv_store` with `OPpLVAL_INTRO` (a `my` declared in place) or stores into `substr`/`vec`/`pos`. `($t = $s)` with `$t` declared before carries no `LVINTRO`, passes, and the plain path makes `Ref` over the stack's top, the read of `$s`. With `$s` promoted (a value) chalk refuses the deref (`kc162`); with `$h{k}` or `our $Y` as source chalk refuses (`kc164`, `kc188`); with `$s` in memory (`kc014`, `kc165`, `kc166`, `kc195`, into an `our $X` in `kc198`) and with `$a[0]` (`kc187`) it is WRONG.

| probe | program | perl | chalk |
|---|---|---|---|
| kc/kc014 | `my $r = \$s; my $t; my $q = \($t = $s); $$q .= 'z'; print "$s $t\n";` | `abc abcz` | `abcz abc` |
| kc/kc165 | `my $r = \$s; my $t; my @r = \($t = $s); ${ $r[0] }++; print "$s $t\n";` | `5 6` | `6 5` |
| kc/kc166 | `my $r = \$s; sub app { ${ $_[0] } .= '!' } my $t; app(\($t = $s));` | `abc abc!` | `abc! abc` |
| kc/kc187 | `my @a = ('ab'); my $t; my $q = \($t = $a[0]); $$q .= 'z'; print "$a[0] $t\n";` | `ab abz` | `abz ab` |
| kc/kc195 | `my $r = \$s; my $t; my $q = \($t = $s); $$q += $h{k};` | `3 4` | `4 3` |
| kc/kc198 | `my $r = \$s; our $X; my $q = \($X = $s); $$q .= 'z'; print "$s $X\n";` | `abc abcz` | `abcz abc` |

Neighbours that are right or refused: `\(my $t = $s)` and `${\ (my $t = $s)}` refused by name (`kc015`, `kc163`, `kc189`); a foreach over `($t = $s)` and a sub writing `$_[0]` of `(my $t = $s)` SAME (`kc011`-`kc013`).

In chalk's lib no line has either shape (grep for `(my $x = ...) .=`, `($x = ...) .=`, `\(... = ...)`); the `(my $x = $y) =~ s///` lines it has are SAME here.

### 4.4 Does any WRONG touch the memory model?

No. U1 and U2 are not a placement fault, a missing or wrong `mem_in`, an exceptional eval edge or a Braun loop. Each store is on the chain where perl runs the op and threads memory as the verifier asks; it writes (or refers to) the source because the read of the source the assignment left on the stack is the producer's spelling of the place. That is how the operand is denoted, as in T1 and S2. Chalk's lowering does what each wire says.

## 5. Recommendations, ranked

1. **U1 and U2: route the last two handlers through T1's rule.** Where an in-place op's or a reference's operand op is an assignment (`_assign_target` defined), its place is `_pad_slot` of `_assigned_my_targ`, or the op refuses by name (`_copy_slot_targ`); never the stack's node, whatever its class. The `multiconcat` APPEND arm (`:13911`-`:13933`) and the `srefgen` arm (`:9258`) are what is left. Audit 10's recommended test across every in-place op should list every op that can take an assignment as its operand -- `multiconcat` APPEND and `srefgen`/`refgen` included -- over sources `my` promoted, `my` in memory, element, deref, `$_[0]`, `our`. A grep for every handler that pops a "destination" off the stack and keys on its node class would find any third.
2. `splice` is refused by T2 in all 9 probes that use it (chalk's lib uses `splice`).
3. Still open from audits 9 and 10: `$o->$m()` with `$m` a code reference or from `can` (`kb017`, `kb019`, `ka073`), `-$s` of a `"-"` string (`kb211`), `$h{a}{b}[2] = 1` (`kb208`).

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over, counted.
- Chalk's `wire-verify.t` and `audit-probes.t` were not run over the whole set; the new rows came from the same harness, and 25 of them were re-checked with `tools/audit-probes.pl`.
- Chalk's lowering was not traced. "Side: producer" rests on two wires and the producer code that builds them.
- The 202 were not run at older heads. Whether U1 and U2 are older than T1's fix is not known.
- The probes are hand-written, about ten per area. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
