# Memory model final audit 13

Date: 2026-12-15. Read-only audit of the code; only this report and its probes are committed.

- Producer (B::SoN): `/tmp/claude-0/wt/ra-p`, 7f4d3de3 (branch `reaudit-17`).
- Consumer (chalk): `/tmp/claude-0/wt/ra-c`, abb236784.
- Env for every command: `PATH=/opt/perl-5.44.0/bin:$PATH HOME=/home/runner LLI=/usr/bin/lli PERL5_SON_LIB=/tmp/claude-0/wt/ra-p/lib`, perl 5.44 as the oracle.
- Probes: `son-ir-audit-2026-11-19/probes/n/` (351 files). Prefixes: c (concat and assign-op), s (sort), l (`local`), k (closures), a (aliasing through foreach/map/grep/`@_`), e (eval/die), w (`wantarray`), h (element stores), r and x (operand order in lists), g (G1 siblings), m (match variables, G3 siblings), t (tr), d and u (a deref destination). The sweep is `probes/n/_run1.log`; each WRONG checked against perl twice is in `_wrong-confirm.log`.
- Judge: `Chalk::CodeGen::Harness::AuditProbe::run_probe`, per probe, from the chalk checkout.

## Summary

| verdict | count |
|---|---|
| SAME | 224 |
| REFUSED | 109 |
| LOUD | 0 |
| WRONG | **16** (plus 2 not counted, see below) |

All 16 WRONG are new siblings of audit 12's G1. The shape is `$x = $x . E`, a STACKED `multiconcat` where E writes the destination. The lowering still reads the leading operand at the version *before* E (the placement defect audit 12 found). It is now guarded only by the G1 refusal in `_step`, and that refusal misses two shapes:

- **H1 (11): the destination is a dereference, `$$r = $$r . E`.** `_argument_written_later` cannot name `rv2sv` over a `padsv`, so it returns 0 before it looks at E. The simplest case has no call: `my $s = "a"; my $r = \$s; $$r = $$r . ($$r = "z");` prints `az`, where perl prints `zz`.
- **H2 (5): E is a `tr///` bound to the destination, `$x = $x . ($x =~ tr/a/z/)`.** The `tr` target's OPf_MOD walk climbs a `null` straight to the multiconcat. The refusal then takes the target for "an operand of the call itself" and skips it. `s///` in the same place is refused (g30).

`SoN::Verify` reports 0 violations on all 16 wires. Each is a legal wire whose read names the wrong memory version.

Not counted: x05 and x07 (`join(",", @a, f())` where `f` does `@a = (7)`). perl 5.44 is not built with a reference-counted stack, so it prints freed SVs (`x,,x`). Chalk prints `1,2,x`. This is perl's undefined behaviour, as with audit 11's m6/m7.

## Verdict per goal part

| part | verdict | evidence |
|---|---|---|
| 1. No silent wrong answers | **Not met: 16 WRONG (H1, H2)** | 351 new probes: SAME 224, REFUSED 109, LOUD 0, WRONG 16 (+2 perl UB). Every WRONG was confirmed twice against perl and once more through the judge (`_wrong-confirm.log`). The siblings the brief names held: `x=`, `+=`, `*=`, `join`, repetition, `.=` with a writer on the right (c01-c40, k19-k22: SAME or refused), `local` (l01-l20), closures (k01-k22), foreach/map/grep/`@_` aliasing (a01-a32), eval/die unwinding (e01-e22), `wantarray` (w01-w16), element stores and references into aggregates (h01-h22), sort in nested packages and with named comparators (s01-s22: SAME or refused; s14 `sort P::by` from `main`, which reads `$P::a` = undef, is SAME). The 85 G1-sibling probes (g, t, d, u) give 26 SAME, 43 REFUSED and 16 WRONG. The ar17 LOUD is unchanged (`p/ar17.pl`: `LOUD chalk: refused at run time: a hash element read through no HASH reference`). |
| 2. Placement is mechanical | **Met in form; the G1 placement defect is still there, under a guard with holes** | `prove -Ilib t/placement-one-constructor.t`: PASS (5 tests). The defect is in the multiconcat handler. It pops the operand *values* (`FromOptree.pm:14331`), which were read when their ops ran, and stores the fold: package destination `:14538-14546` (`EntryWrite`), element or deref destination `:14555-14575` (`Assign`). An operand that is the destination is never re-read at the version where the multiconcat runs. Wire of d01 (`$$r = $$r . ($$r = "z")`): `PostfixDeref#9 mem_in=5` feeds `Concat#12`, but the store `Assign#13` (mem 5→13) runs before the concatenation. Wire of g31: `EntryDef $x #6 mem_in=5` feeds `Concat#10`, but `Transliterate#7` and its `EntryWrite#11` come before the concatenation's store `EntryWrite#12`. `.=` (APPEND) is right: t13, c27-c29, d05 are SAME. |
| 3. Wire v2 | **Met** | All 351 wires are `version: 2` with no `profile`. Every Return, Unwind, user Call, EntryWrite and placed Assign has `mem_in`. The only nodes without it are pure builtins (`join`, `lc`, `sort`, `sprintf`, `substr`, ...), floating as Click allows, `Print` (ordered by control, V2b) and record Assigns. Eval (e09, eval inside a `for`): `Unwind#38 eval_id=1` → `Exc#44` → `Region#45 catch=true` → join `Region#47 eval_entry=24` with memory `Phi#49 [42,46]`. Loop: `Loop#6 [entry 5, back 47]` with memory `Phi#7 [5,49]`, a value Phi, and a one-input exit memory `Phi#15`. Braun construction as audit 12 describes (pre-scanned header Phis, seal at the latch). |
| 4. Verifier and loader enforce `mem_in` | **Met for form; blind to the wrong version, as before** | Chalk: `prove -Ilib -It/lib t/bootstrap/ir/loader-refuses-what-the-verifier-rejects.t t/bootstrap/ir/loader-enforces-the-memory-invariant.t`: PASS (77 tests). Verify over all 351 wires (465 graphs): 2 violations. g20 `read-unversioned:package` and x09 `record`. Chalk's loader refuses exactly those two by name (L13 and L12), so the verifier and the loader agree on this set. All 16 WRONG wires: 0 violations. |

## Every WRONG, by root cause

### H1. `$$r = $$r . E`: a deref destination (11; producer; G1 sibling)

| probe | source | perl | chalk |
|---|---|---|---|
| d01 (minimal) | `my $s = "a"; my $r = \$s; $$r = $$r . ($$r = "z"); print "$s\n";` | `zz` | `az` |
| d02 | `my $s = "a"; my $r = \$s; sub f { $s = "z"; "b" } $$r = $$r . f(); print "$s\n";` | `zb` | `ab` |
| g09 | `my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } $$r = $$r . f(); print "$s\n";` | `zb` | `ab` |
| d09 | `... sub f { $$r = "z"; "b" } $$r = $$r . "-" . f(); ...` | `z-b` | `a-b` |
| d10 | `... ${$r} = ${$r} . f(); ...` | `zb` | `ab` |
| d13 | `... sub g { $$r = $$r . f(); $s } print g(), "\n";` | `zb` | `ab` |
| d14 | `my $s = "a"; my $r = \$s; $$r = $$r . ($$r =~ tr/a/z/); print "$s\n";` | `z1` | `a1` |
| d15 | `... my $f = sub { $$r = "z"; "b" }; $$r = $$r . $f->(); ...` | `zb` | `ab` |
| d18 | `... my $q = \$s; my $r = \$s; sub f { $$q = "z"; "b" } $$r = $$r . f(); ...` | `zb` | `ab` |
| u07 | `my $s = "a"; my $r = \$s; for my $i (1 .. 2) { $$r = $$r . ($$r = "z$i") } print "$s\n";` | `z2z2` | `az1z2` |
| u09 | `my $s = "a"; my $r = \$s; $$r = $$r . ++$$r; print "$s\n";` | `bb` | `ab` |

Where:
- `lib/SoN/FromOptree.pm:10372-10378`: `$passed` names only `aelem`/`helem`, `gvsv`, and an `rv2sv` over a `gv`. For an `rv2sv` over a `padsv` it returns undef.
- `:10384`: `return 0 if $target && !defined $assigned`. The G1 refusal (`_step`, `:8327-8333`) is therefore never asked about E.
- The handler then stores at `:14555-14575` (the `PostfixDeref` branch), with operands read before E.

`$r->[0]` and `$r->{k}` destinations are refused (d04, g08), because they are `aelem`/`helem`. `$s = $s . f()` with a `my $s` is right (d08). Interpolation with a leading constant, `$$r = "<" . $$r . (...) . ">"`, is SAME (u10).

### H2. `$x = $x . ($x =~ tr///)` (5; producer; G1 sibling)

| probe | source | perl | chalk |
|---|---|---|---|
| g31 (minimal) | `our $x = "a"; $x = $x . ($x =~ tr/a/z/); print "$x\n";` | `z1` | `a1` |
| t01 | `our @a = ("a"); $a[0] = $a[0] . ($a[0] =~ tr/a/z/); print "@a\n";` | `z1` | `a1` |
| t02 | `our $x = "a"; $x = $x . ($x =~ y/a/z/); print "$x\n";` | `z1` | `a1` |
| t09 | `our %h = (k => "a"); $h{k} = $h{k} . ($h{k} =~ tr/a/z/); print "$h{k}\n";` | `z1` | `a1` |
| t10 | `our $x = "a"; $x = $x . ($x =~ tr/a/z/) . "c"; print "$x\n";` | `z1c` | `a1c` |

Where: `lib/SoN/FromOptree.pm:10391-10393` and `:10400-10403`, in `_argument_written_later`.

- The `subst|trans` rule fires only on an unbound (`!OPf_STACKED`) topic `s///`/`tr`.
- A bound `tr` falls to the OPf_MOD rule. The target's tree under B::SoN (peephole off) is `null(78) → [rv2sv(MOD|REF), trans]`. The walk `$p = $p->parent while ... 'null'` climbs from the `rv2sv` past that `null` to the multiconcat itself. The check `next if $$p == $$call` then skips the target as "an operand of the call itself".
- For `s///` the parent is the `subst` op, so g30 is refused.

The same `tr` under `?:`, `scalar()` or `0 +` is refused (u01, u03, u04), and so is the topic form `$_ = $_ . tr/a/z/` (u02). With `my $x` it is SAME (t07), and with `.=` it is SAME (t13).

Fix idea, for the owner (both groups): remove the cause instead of enumerating writers. Re-read each operand that names the destination at the version where the STACKED multiconcat runs, as APPEND already does. Or, failing closed, refuse a STACKED multiconcat whose destination `$passed` cannot name, and stop the parent walk at the first op that is not a `null` wrapping only the target.

## LOUD

None among the new probes. ar17 is unchanged and backlogged (a named run-time stop, not counted as new).

## Non-silent findings (not WRONG)

- g20 `our $x = "abc"; my $y = $x . substr($x, 0, 1, "Z");`: B::SoN emits a read at no memory version (V6 `read-unversioned:package`). The chalk loader refuses it as L13. A producer defect, refused by name.
- x09 `join(",", ($x, $y) = ($y, $x), $x)` with package `$x`/`$y`: a record Assign of package variables (V7). The loader refuses it as L12.
- e20 `our $x = "a"; eval { $x = $x . die("q\n") }`: REFUSED as `no program graph`. This is the harness's catch-all, not a named GAP.

## Against the literature

- **Click (Sea of Nodes).** Nothing new: three edge kinds, memory as a named edge, effects pinned on control. H1 and H2 are not graph-shape faults. They are the frontend choosing a value for an operand that Click would model as a load scheduled after the store. In Click's terms the load is anchored to the wrong memory state.
- **Braun et al. 2013.** Not involved: H1 and H2 are straight-line (u07 is in a loop, but the loop Phis are right; the wrong read is inside one iteration).
- **LLVM MemorySSA / Chow's HSSA.** The concatenation's operand is a MemoryUse whose defining access should be the clobber E makes (the `Assign`/`EntryWrite` of E). The wire attaches it to the def before E. A MemorySSA verifier checks that each use's defining access dominates it, and that holds here. Only a clobber walker would see that a nearer may-alias def exists, and SoN::Verify has no walker (V5 checks the nearest def along control for the read's own position, which is where the operand op ran). HSSA's χ/μ at the indirect store `$$r = ...` would name it as a may-def of `$s`. The producer's refusal tries to stand in for that may-def, by enumeration, and the two holes are where the enumeration is incomplete. This is the third audit in a row (F2, G1, H) where a guard listing the writers missed a sibling. The aliases-as-places design, where the consumer is the MemoryUse, is the general answer.

## What I did not check

- The 674 earlier probes, the gated probes, the census, the corpus and the full suites. I ran only `t/placement-one-constructor.t` (producer) and the two loader tests (chalk).
- Whether H1/H2 are older than fd5d80db. I did not bisect. The read-before-E placement is audit 12's G1, so they are very likely old.
- I did not trace chalk's lowering. H1 and H2 are called producer faults from the wire (the read's `mem_in`) and from the refusal code.
- Tied variables and magic beyond the match variables (m01-m14: refused or SAME), `local` on elements (refused), string eval, threads.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
