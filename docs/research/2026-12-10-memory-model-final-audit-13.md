# Thirteenth final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-10)

Producer worktree `a13-p`, branch `audit-13`, 32a3c632 (audit 12's V1/V2 fixed). Chalk worktree `a13-c`, branch `audit-13-c`, e05d33b4a. No code was changed. The commits are this file, the 41 WRONG probes in `docs/research/son-ir-audit-2026-11-19/probes/ke/` with the sweep log, one README paragraph and one memory note here; and in chalk the other 289 probes as `t/data/audit-probes/ke*.pl` with their `BASELINE.tsv` rows and a comment naming the 41. It follows the twelve final audits; read `2026-12-10-memory-model-final-audit-12.md` first.

**This audit ran on Opus, at the owner's request, in place of the usual Fable audit.** It is small, as audits 9 to 12 were: 330 hand-written probes, no generator.

## Verdict

**The gates hold. 330 new probes found 41 silent wrong answers in one class, W1: an `s///` or `tr///` through a `my` foreach iterator over a list that is not a place (a call's list, `values %h`, a hash slice, a class field, `$x . ''`, `lc $x`) stores the operator's count -- not the new string -- into the iterator and into the item. The verifier flags none of the 41. Audit 12's V1 and V2 hold: every storage kind crossed with every aliasing construct, with prints inside the body, after `last`/`next`, inside called subs and after `return`, is SAME or refused by name, except W1.**

- 330 new short programs: SAME 180, REFUSED 108, LOUD 1, WRONG 41 (12.4%). Round 1 (84, storage kinds x aliasing constructs x in-place ops, printing inside the pass): 2 wrong, both W1. Rounds 2-6, around W1 and over the shapes the brief named: 39 more, all W1. Round 5 (string `++`, `wantarray`, `each`/`delete` during iteration, element references kept across stores, `local` on elements and slices, nested stores, `sprintf`/`join` over aliased lists; 62): 3 wrong, all W1 (`ke255`, `ke257`, `ke260`).
- All 41 were run three times (twice as here, once with `SON_NO_PROMOTE=1`) and were WRONG each time. Each of the 330 was run under perl 5.44 with six hash seeds and gave one answer, exit 0, nothing on stderr.
- **W1 is a value, not a placement.** The store through the alias is where perl makes it (audit 12's `$at_write`), into the right element and the iterator's slot, but the value stored is the pinned `RegexSubst`/`Transliterate` node itself. The producer's node contract says that node's value is the substituted subject (`SoN/IR/Node/RegexSubstCount.pm:2`); chalk reads a pinned one over a `PadAccess` as its count (`Values.pm:1047-1050`). So `ab =~ s/a/A/` leaves `1`, a failed `s/z/Z/` leaves `""`, a failed `tr/z/Z/` leaves `0`, and a field, a hash value or a slice element keeps the count after the loop.
- **The verifier flags none of the 330 wires** (`SoN::Verify::verify` over each: 0 violations).

Four short examples:

- `sub f { return ('ab', 'cd') } for my $e (f()) { $e =~ s/./X/; print "$e " }` prints `1 1 ` for perl's `Xb Xd `.
- `my %h = (a => 'xy'); for my $v (values %h) { $v =~ s/x/X/ } print "$h{a}\n";` prints `1` for perl's `Xy`.
- `use v5.38; use experimental 'class'; class P { field $n = 'ab'; method m { for my $e ($n) { $e =~ s/a/A/ } $n } } print P->new->m, "\n";` prints `1` for perl's `Ab`.
- `sub f { return ('ab') } for my $e (f()) { $e =~ s/z/Z/; print "[$e]\n" }` prints `[]` for perl's `[ab]`.

## 1. Verdict per clause

| clause | verdict | what holds | what does not |
|---|---|---|---|
| (1) No silent wrong answers from the audit | **MET for the gated set; NOT MET for this audit's probes** | The gate as handed over (chalk e05d33b4a): `BASELINE.tsv` WRONG 0. With this audit's 289 rows I did not re-run the whole sweep. | 41 new wrong answers in 1 class (section 4). |
| (2) Producer placement is mechanical | **MET on these probes** | No WRONG is a missing `mem_in`, an eval edge, a Braun loop or a store placed out of perl's order; V1's fix holds inside the pass, after `last`/`next`, in called subs. | W1 stores at the right place and time, but the wrong value. |
| (3) Wire v2 | **MET, with a contract gap** | All 330 wires verify. | Audit 9's caveat again, sharper: the wire does not say whether a pinned `RegexSubst`/`Transliterate` over a `PadAccess`, used as a value, is the new string or the count. Producer and chalk answer differently. |
| (4) Checked | **MET on the named sets** | `SoN::Verify` over the 330 wires: 0 violations. | The verifier flags none of the 41: the chain is threaded; only the value is misread. |

Clause (5) (verified and pushed) was not in this audit's brief. Nothing was pushed.

## 2. Against the literature

**One node, two results.** A destructive `s///` has two results, the rewritten subject and the count. The producer splits them into two nodes (`RegexSubst` is the subject, `RegexSubstCount` the count; `Transliterate`/`TransliterateCount` the same) and says so in the node docs. Chalk folds them back into one for the pinned-in-place case (its value is the count). That is a typed-IR contract with two readers; W1 is the first producer site that reads the in-place node's value (the foreach write-back), so the disagreement shows. The producer's main walker already avoids this (`FromOptree.pm:27987-27991`: an in-place `s///` is not bound); its loop-body walker and `tr///` bind it (`:22072-22075`, `:8598`).

**Translation validation.** As in audits 6 to 12: the verifier checks memory threading; W1 threads memory right. Only the differential run sees it.

## 3. Checks on the new probes

| check | result |
|---|---|
| perl 5.44 under six hash seeds (`PERL_HASH_SEED` 0-5, `PERL_PERTURB_KEYS=1`) | one answer for each of the 330; each exits 0 with nothing on stderr (one first draft, `ke169`, died in perl on a read-only literal and was replaced before the sweep) |
| `SoN::Verify` over the 330 wires | 0 violations; no wire left out |
| second run of all 330 | the same verdicts |
| `SON_NO_PROMOTE=1` on the 41 WRONG | 41 WRONG |
| chalk's `run_all` on the 289 kept probes (the rows) | each verdict as in the sweep |
| chalk `t/bootstrap/ir/audit-probe-baseline-keeps-its-comments.t` | passes |
| every `ke*.pl` in chalk has a row and every `ke` row a file | yes |

## 4. New probes

330 programs, `ke001`-`ke330`. Each was run under perl 5.44.0 and through B::SoN, chalk T2 and `lli` (`--jit-kind=orc-lazy`) by chalk's `AuditProbe::run_all`, 4 jobs, nothing else running. The sweep is `probes/ke/_run1.log`.

| group | n | SAME | REFUSED | LOUD | WRONG |
|---|---|---|---|---|---|
| round 1: storage kinds x aliasing constructs x in-place ops `ke001`-`ke084` | 84 | 54 | 28 | 0 | 2 |
| round 2: W1's neighbours (s///, tr, counts, chop/chomp/op=/++ values through an iterator) `ke085`-`ke134` | 50 | 36 | 11 | 0 | 3 |
| round 3: lists that are not places (`keys`, `map`, calls, `split`, `sort`, `values`) `ke135`-`ke172` | 38 | 4 | 31 | 0 | 3 |
| round 4: calls' lists, `values`, slices; fields in methods called from loops, closures, `:reader`, `:param`, `ADJUST` `ke173`-`ke250` | 78 | 44 | 11 | 0 | 23 |
| round 5: string `++`, `wantarray`, `each`/`delete`, element refs, `local` on elements/slices, nested stores, `sprintf`/`join` over aliases `ke251`-`ke312` | 62 | 41 | 18 | 0 | 3 |
| round 6: W1's edges (several iterators, nested blocks, `"$x"`, `lc`, fields' lists) `ke313`-`ke330` | 18 | 1 | 9 | 1 | 7 |
| **all** | **330** | **180** | **108** | **1** | **41** |

Round 1 crossed `our`, a hash element, an array element, `$$r`, `$r->[0]`, `$r->{k}`, a closure-captured `my`, `$_[0]`, a `local`ized `our` and hash element, `state`, a class field (scalar, array, hash), with `for my $e (...)`, `for (...)`, `map`, `grep`, `sort`'s `$a`/`$b`, sub arguments, several items, nested loops, `last`/`next`/`redo`/`return`/`next LABEL`/`last LABEL`, and the body ops `.=`, `s///`, `tr`, `chop`, `chomp`, `++`, `+=`, `**=`, `x=`, `||=`, `//=`, `undef`, a list assignment, lvalue and 4-argument `substr`, `s///g` counted; each in both directions (store through the alias and read by name; store by name and read through the alias), printing inside the pass and after it.

108 REFUSED, by name. B::SoN 26 at the top level and 16 more inside a called sub (the loader's "refused in its module"): among them a foreach with several iterator variables 4, `s///` on an element or dereference 6, a foreach body that may reshape its array 6, loop control (`last` in a body, `redo`, `next LABEL`) 6, a written iterator over a call's list 2, a written iterator over a plain scalar 2, a `grep` writing `$_` read as a list 2, `local` on a slice 2, a `state` initialiser that may run twice 2, a demoted iterator its ops rebind 2, a `@_` iterator written 2. Chalk T2 66: a list perl may alias passed where a sub writes `@_` 32 (most of round 3: `keys`, `map`, `split`, `sort`, `grep` lists), a `PadAccess` alias 5, a closure's op-assign capture 4, a pass that ends neither round nor out 4, `sprintf` of a list 2, 4-argument `substr` of a non-`my` 2, and 17 others named once or twice. Loader 0.

One LOUD: `ke325`, `my $x = 'ab'; for my $e ("$x") { $e =~ s/a/A/; print "$e $x\n" }` -- chalk stops with "Modification of a read-only value attempted"; perl's `"$x"` is a new, writable string. The producer folds `"$x"` to `Constant(ab)` and puts it in the foreach list (no `Copy`, unlike `$x++` or `1 + 1`, audit 8's f8-b rule); chalk takes the constant as read-only. Producer, loud.

### 4.1 The wrong class

| class | what | n | side | memory model? | verifier flags |
|---|---|---|---|---|---|
| W1 | An `s///` or `tr///` through a `my` foreach iterator whose list is not a place (the iterator is a demoted copy; the producer stores it back where written): the value stored into the item and the iterator's slot is the pinned in-place node, which chalk reads as the count. | 41 | the wire contract: the producer stores a pinned in-place node as a value (its own doc: the subject); chalk reads that value as the count | on the chain: the store is placed and threaded right; its value is wrong | 0 |

"Side" is where the wire first goes wrong. I read the wires of `ke029`, `ke053`, `ke325` and an `@a` neighbour (SAME), and the producer and chalk code that build and read them.

### 4.2 W1: an in-place op's count stored through a copied iterator (41)

```perl
sub f { return ('ab', 'cd') } for my $e (f()) { $e =~ s/./X/; print "$e " }   # perl Xb Xd, chalk 1 1
```

The wire of `ke029` (`field $n = 'ab'; for my $e ($n) { $e =~ tr/a/A/; print "$n " }`), in `P::m`: the list is `ArrayLiteral [FieldAccess]` (6), not a place, so the iterator is a demoted copy: `Assign [PadAccess $e, Subscript [6, i]]` (10); `Transliterate [PadAccess $e (11)]` (12), pinned, `mem_out`; then the write-back at the write: `Assign [Subscript [6, i], 12]` (23) and `Assign [PadAccess $e, 12]` (25). The `print` reads `FieldAccess` at 25. Chalk reads node 12 as a value: pinned, not `/r`, subject a `PadAccess` -- "in place" -- so its value is `regex_subst_count` (`1`). Over `@a` (a place) the iterator is the element, the subject a `Subscript`, chalk's `is_in_place` false, and the value is the new string: SAME (`ke085`-`ke087`).

The producer code (`lib/SoN/FromOptree.pm`):

- The loop-body walker's `s///` pins the node over the iterator's slot (`:22058-22063`) and also binds it, `$sim->define($scope_key, $node)` (`:22072-22075`); `tr///` pins (`:8548-8551`) and binds (`:8598`). The main walker's `s///` does not bind an in-place node (`:27987-27991`, "NOT FOR A PAD SUBJECT").
- The bind runs the foreach's `ON_DEFINE` hook (`SoN/FromOptree/StackSim.pm:121`), `$store_at_write` (`:20384-20406`), which stores `$new` -- the pinned node -- into the element and, for a demoted iterator, into the slot (`:20398-20405`).

The chalk code: `Chalk::IR::Node::RegexSubst::is_in_place` (`lib/Chalk/IR/Node/RegexSubst.pm:18-25`) and `Transliterate::is_in_place` (`lib/Chalk/IR/Node/Transliterate.pm:14-21`); `lib/Chalk/Target/LLVM/Builder/Values.pm:1047-1050`: "IN PLACE (pinned, of a `my` scalar): how many it replaced". The producer's node docs say the opposite: `RegexSubstCount.pm:2` "Distinct from the substituted subject, which is what the RegexSubst itself is"; `docs/wire-transliterate.md:40-47`.

What reaches it: a `my` iterator (not `$_`: `ke173`, `ke174`, `ke102`, `s/// for $n` `ke212` are SAME) over a call's list, `values %h`/`values %field`, a hash or hash-ref slice, a class field scalar (with `:param`, `:reader`, in `ADJUST`), `$x . ''`, `lc $x`, `(f(), f())`; with `s///`, `s///g`, `s///e`, `tr///`; inside `{ }`, `if`, `do { }`, `for 1`; followed by `next`. `.=`, `+=`, `chop`, `chomp` through the same iterator are SAME (`ke026`, `ke030`, `ke031`, `ke187`, `ke188`) (their value is the new string or they do not bind the node). `map`/`grep` over the same lists with `s///` are SAME or refused.

| probe | program | perl | chalk |
|---|---|---|---|
| ke/ke029 | `class P { field $n = 'ab'; method m { for my $e ($n) { $e =~ tr/a/A/; print "$n " } $n } }` | `Ab Ab` | `1 1` |
| ke/ke053 | `my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { $e =~ s/./X/; print "$h{a}$h{b} " }` | `Xbcd XbXd` | `1cd 11` |
| ke/ke093 | `for my $e (values %h) { $e =~ tr/a/A/; print "$h{a} " } print "$h{a}\n";` | `Ab Ab` | `1 1` |
| ke/ke100 | field `for my $e ($n) { $e =~ s/a/A/; print "$n " } $n` | `Ab Ab` | `1 1` |
| ke/ke101 | field `for my $e ($n) { $e =~ tr/a/A/ } $n` | `Ab` | `1` |
| ke/ke140 | `sub f { return ('ab', 'cd') } for my $e (f()) { $e =~ s/./X/; print "$e " }` | `Xb Xd` | `1 1` |
| ke/ke141 | the same with `tr/a-z/A-Z/` | `AB CD` | `2 2` |
| ke/ke146 | `for my $v (values %h) { $v =~ s/x/X/; print "$v $h{a} " } print "$h{a}\n";` | `Xy Xy Xy` | `1 1 1` |
| ke/ke176 | `for my $e (f()) { my $c = $e =~ s/./X/; print "$c$e " }` | `1Xb 1Xd` | `11 11` |
| ke/ke177 | `return ('aab') ... $e =~ s/a/A/g; print "$e\n"` | `AAb` | `2` |
| ke/ke178 | `... $e =~ s/a/A/; my $t = $e; print "$t\n"` | `Ab` | `1` |
| ke/ke179 | `... $e =~ s/a/A/; print length($e)` | `2` | `1` |
| ke/ke180 | `... $e =~ s/a/A/; $e .= 'z'; print "$e\n"` | `Abz` | `1z` |
| ke/ke181 | `... $e =~ s/a/A/; print $e eq 'Ab' ? "y\n" : "n\n"` | `y` | `n` |
| ke/ke183 | `... $e =~ s/a/A/; $o{$e} = 1 } print join(',', keys %o)` | `Ab` | `1` |
| ke/ke189 | `... $e =~ s/a/A/ for 1; print "[$e]\n"` | `[Ab]` | `[1]` |
| ke/ke191 | `... $e =~ s/z/Z/; print "[$e]\n"` (no match) | `[ab]` | `[]` |
| ke/ke192 | `... $e =~ tr/z/Z/; print "[$e]\n"` (no match) | `[ab]` | `[0]` |
| ke/ke195 | `for my $e (f()) { $e =~ s/./X/; $s .= $e; next } print "$s\n"` | `XbXd` | `11` |
| ke/ke198 | `for my $v (values %h) { $v =~ tr/x/X/; print "$v\n" }` | `Xy` | `1` |
| ke/ke199 | `for my $v (values %h) { $v =~ s/x/X/ } print "$h{a}\n";` | `Xy` | `1` |
| ke/ke200 | `for my $e (@h{'a', 'b'}) { $e =~ tr/y/Y/; print "$h{a}$h{b} " }` | `xYzy xYzY` | `1zy 11` |
| ke/ke201 | `for my $e (@h{'a', 'b'}) { $e =~ s/y/Y/ } print "$h{a}$h{b}\n";` | `xYzY` | `11` |
| ke/ke202 | `for my $e (@$h{'a', 'b'}) { $e =~ s/y/Y/; print "$e " } print "$h->{a}\n";` | `xY zY xY` | `1 1 1` |
| ke/ke204 | field `for my $e ($n) { $e =~ s/a/A/ } $n` | `Ab` | `1` |
| ke/ke205 | field `... { $e =~ s/a/A/; print "$e " } $n` | `Ab Ab` | `1 1` |
| ke/ke206 | field `... { $e =~ s/z/Z/; print "$e " } $n` | `ab ab` | ` ` |
| ke/ke207 | two fields `for my $e ($n, $m) { $e =~ s/./X/ } "$n$m"` | `XbXd` | `11` |
| ke/ke208 | `field $n :param = 'ab'; ... for my $e ($n) { $e =~ tr/a-z/A-Z/ } $n` with `n => 'xy'` | `XY` | `2` |
| ke/ke209 | `field $n :reader = 'ab'; method m { for my $e ($n) { $e =~ s/a/A/ } }` then `$o->n` | `Ab` | `1` |
| ke/ke210 | `ADJUST { for my $e ($n) { $e =~ s/a/A/ } }` | `Ab` | `1` |
| ke/ke255 | `for my $e (f()) { $e =~ s/a/uc 'x'/e; print "$e\n" }` | `Xb` | `1` |
| ke/ke257 | `return ('a b c') ... $e =~ s/ //g; print "$e\n"` | `abc` | `2` |
| ke/ke260 | `my @a = ('ab'); sub f { return @a } for my $e (f()) { $e =~ s/a/A/; print "$e $a[0]\n" }` | `Ab ab` | `1 ab` |
| ke/ke317 | `for my $e (f()) { { $e =~ s/a/A/ } print "$e\n" }` | `Ab` | `1` |
| ke/ke318 | `for my $e (f()) { if (1) { $e =~ s/a/A/ } print "$e\n" }` | `Ab` | `1` |
| ke/ke319 | `for my $e (f()) { do { $e =~ tr/a/A/ }; print "$e\n" }` | `Ab` | `1` |
| ke/ke322 | `for my $e (f(), f()) { $e =~ s/a/A/; print "$e " }` | `Ab Ab` | `1 1` |
| ke/ke323 | `my $x = 'ab'; for my $e ($x . '') { $e =~ s/a/A/; print "$e $x\n" }` | `Ab ab` | `1 ab` |
| ke/ke324 | `my $x = 'ab'; for my $e (lc $x) { $e =~ tr/a/A/; print "$e $x\n" }` | `Ab ab` | `1 ab` |
| ke/ke330 | `field %o = (a => 'xy'); ... for my $v (values %o) { $v =~ s/x/X/ } $o{a}` | `Xy` | `1` |

In chalk's lib the shape is in `lib/Chalk/Target/LLVM/Builder/Values.pm:1499-1500` (`for my $line ( split /(?<=\n)/, $pic->value ) { my $nl = $line =~ s/\n\z// ? "\n" : ''; ...`, then `$line` is read); its probe `ke251` is refused by T2 ("a list perl may alias (Call) passed where a sub writes @_"), as are `keys`/`split` lists generally (round 3). A scan of chalk's lib for a `my` iterator written by `s///`/`tr` finds no other over a non-place list (`$params->@*`, `@c_params`, `$xs_lines->@*` are places; the `->attributes` loops use `s///r`).

### 4.3 Does any WRONG touch the memory model?

W1 is on the memory chain -- a store through an alias -- but the chain is right: the store is where perl makes it, into the right location, threaded. The value stored is the wrong one of the in-place op's two results. It is a contract gap between producer and chalk about one node's value, which the verifier cannot see.

## 5. Recommendations, ranked

1. **W1: say on the wire what a pinned in-place `RegexSubst`/`Transliterate` is as a value, and have one side follow.** Either the producer never hands the pinned node on as a value (bind the iterator, or store the write-back, from the slot read after the op -- `PadAccess $e` at the op's version -- as the main walker's `s///` does, `:27987-27991`; the same for `tr`, `:8598`, and the loop-body `s///`, `:22072`), or chalk reads the value as the subject as the node doc says and the producer's count uses keep `RegexSubstCount`/`TransliterateCount`. Probe `s///`, `s///g`, `s///e`, `tr`, a failed match, with a `my` iterator over every non-place list (call, `values`, hash slice, field, `lc`, `. ''`), reading the iterator and the item inside the pass and after it.
2. `ke325` (LOUD): a stringified `my` folded to a `Constant` in a foreach list is taken as read-only by chalk; perl's is a new string. The f8-b `Copy` rule for folded new values should cover `"$x"`.
3. Audit 12's still-open items stand (`splice` refused by T2; `kb017`, `kb019`, `ka073`, `kb211`, `kb208`). A `my` iterator over `keys`/`split`/`map`/`sort` lists written in the body is refused by T2 (32 here): chalk's lib uses that shape (`Values.pm:1499`).

## 6. What was not checked

- Neither full suite, the census, the corpus gate, the deparser round trip, the chalk-lib ratchet nor the whole probe sweep. The gate count in section 1 is the BASELINE handed over.
- Chalk's `wire-verify.t` and `audit-probes.t` were not run over the whole set; the 289 new rows came from the same harness.
- The 330 were not run at older heads. Whether W1 is older than audit 12's fix is not known (the non-place write-back at the write predates it; the field and slice lists likely always had it).
- The probes are hand-written. A class outside them is not found.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
