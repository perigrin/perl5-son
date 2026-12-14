# Memory model final audit 11

Date: 2026-12-14. Read-only audit; no repository file was changed.

- Producer (B::SoN): `/tmp/claude-0/wt/aw-p`, 9d7d9ab1.
- Consumer (chalk): `/tmp/claude-0/wt/aw-c`, 258e77696.

## Summary

The audit-16 commits fix what they aimed at: every research probe that is outside chalk's gate now prints what perl prints or is refused by name. They do not close the classes. 164 new hand-written probes around the five audit-16 classes and the two new lowerings found 30 silent wrong answers in three groups:

- **F1 (11, old):** a class's generated `new` reads a package scalar argument as empty. The simplest program is three statements long.
- **F2 (13):** the class D refusal (`sprintf`/`printf` argument written by a later argument) misses five shapes. Six of the 13 are new since the base of the audited range (L13 refusals there, silent now).
- **F3 (6, old):** the class C refusal (sort comparator calling a writer of `$a`/`$b`) misses a callee that hands `$a` on to a sub writing `$_[0]`.

`SoN::Verify` reports 0 violations on all 18 of these wires that I checked. No finding is a misplaced node, a missing `mem_in`, an eval edge or a loop.

## Verdict per goal part

| part | verdict | evidence |
|---|---|---|
| (1) Probes print what perl prints or are refused | **Holds for the probes directory; does not hold beyond it** | I ran the 1,589 probes under `docs/research/son-ir-audit-2026-11-19/probes` whose names are not in chalk's `t/data/audit-probes`: SAME 1213, REFUSED 366, LOUD 9, WRONG 1. The one WRONG is `y/yp13.pl`, where perl itself prints 8 or 9 from run to run (5 and 3 of 8 runs). The 57 `kh` WRONG probes of audit 16 are now SAME 49, REFUSED 8; the 25 `kh/unverified` are all REFUSED. The gated 22,339 were not re-run (measured today by the owner: WRONG 0). New probes: 30 WRONG (findings below). |
| (2) Placement is mechanical | **Holds with caveats** | One constructor still places every node: `_place` `lib/SoN/FromOptree.pm:960`, `_pin` `:979`. The audit-16 changes add no second path: `_package_subject_now` (`:27907`) builds an `EntryDef` with `mem => $sim->memory`; the field-array `shift`/`pop` goes through the existing pinned branch (`:15926`). Caveat: classes C, D and E are scans beside the walk (`_written_before_consumer` `:10323`, `_scalar_stored` `:2670`, `_refuse_args_after_removal` `:2587`), each with its own idea of "what may write". F2 and F3 are holes in those scans, not in placement. |
| (3) Wire v2 | **Holds** | Every wire I produced is version 2 and `SoN::Verify::verify` accepted it (`lib/SoN/Verify.pm:40-43` dies otherwise). Chalk has no `is_memory` or `is_placed` method left; the only mention is a comment at `lib/Chalk/IR/Node/Phi.pm:42`. The loader takes memory from the named `mem_in` (`lib/Chalk/IR/Serialize/JSON.pm:623-627`). I did not prove the absence of positional guessing beyond that grep. Contract gap, as in earlier audits: a value read taken too early (F2) and a `place` argument the consumer reads wrongly (F1) are both legal wires. |
| (4) Verifier in both suites, `mem_in` in the loader | **Holds** | Neither `lib/SoN/Verify.pm` nor chalk's `WireReads.pm` changed in the audited range, apart from c44685aa, which reverts a verifier loosening made inside the range (net zero). Producer tests: `t/wire-verify-v2.t`, `t/wire-verify-ratchet.t`, `t/wire-verify-rejects-hand-broken-wires.t`. Chalk: `t/bootstrap/ir/wire-verify.t` (in `CHALK_MUST_RUN`, `tools/gates.sh:60`), loader checks L12/L13/L14 at `lib/Chalk/IR/Serialize/WireReads.pm:114-274`. The loader refused by L13 in my runs (probe a4, and the base-producer runs of F2). I ran neither test file. |
| (5) Gates | Not re-measured | Taken as given. None of the 30 new wrong answers is in a gated set, so the gates cannot see them. |

## Findings, by severity

Every program below was run under perl 5.44.0 and through B::SoN, chalk and `lli` with `AuditProbe::run_probe`. "Base" is the producer at 629e5ca3~12 (4a365144) with today's chalk. The probe files are in `/tmp/claude-0/-home-user-repo/adb6f1fb-b446-5864-9f34-e919755b5de6/scratchpad/` under `a11`, `b11`, `c11`, `d11`, `e11`, `f11`.

### F1. A class's `new` reads a package scalar argument as empty (high; consumer; old)

```perl
use v5.38; use experimental "class";
class P { field $n :param; method s { "[$n]" } }
our $g = 1; my $p = P->new(n => $g); say $p->s;     # perl [1], chalk []
```

- Confirmed, 11 probes (u1, u2, u8, u11, t2, t3, t4, t6, t8, s10, s11). Also wrong: `$g = 2 if @ARGV` before the call (u2), `$Cfg::N` (u11), `$_ = 4; P->new(n => $_)` (u8), and with a second parameter `P->new(n => $g, m => $g++)` prints ` 1` for perl's `2 1` (t3, t4, t6, t8).
- Right: the same call inside a sub (u3), `"$g"` or `$g + 0` (u6, u7), a `my` variable (t5, u14, u15), an element (u4, u5, t7), a foreach or map topic (u9, u10), a hand-written `sub new` (t11-t14).
- The wire looks right: the argument is `EntryDef $g` with `place: true`, the call has `mem_in` at the store of `$g`, and the verifier reports 0 violations. So the fault is in how chalk lowers a place argument of a generated constructor. I did not trace the lowering.
- Not from the audited range: wrong with the producer at 6d622be3 (audit 10) and at fa851f31 too. It may be older in chalk; I did not bisect chalk.

### F2. `sprintf`/`printf` reads an argument before a later argument writes it (high; producer; partly new)

Perl passes the scalar itself, so the call sees the write. The class D refusal (`FromOptree.pm:11381-11397`, scan at `:10323-10341`) catches only a by-name store of a package scalar found by following `op_next`.

| probe | program (after `our $g = $ENV{CHALK_NO_SUCH} // 1;` where `$g` is used) | perl | chalk | base |
|---|---|---|---|---|
| d10 | `sub w { $g = 9; return 5 } my $s = sprintf("%s %s", $g, scalar(w())); print "$s\n";` | `9 5` | `1 5` | refused (L13) |
| g5 | the same with a method call `scalar($o->bump)` that sets `$main::g` | `9 5` | `1 5` | refused (L13) |
| g14 | `sub w { $g++; return $g } sprintf("%s %s %s", $g, scalar(w()), scalar(w()))` | `3 2 3` | `1 2 3` | refused (L13) |
| d30 | `local $_ = "ab"; my $s = sprintf("%s %s", $_, (s/a/z/)); print "$s\n";` | `zb 1` | `ab 1` | refused (L13) |
| g6 | `$_ = "ab"; sprintf("%s %s", $_, scalar(tr/a/z/))` in a loop | `zb 1` | `ab 1` | refused (L13) |
| g7 | `for (@a) { sprintf("%s %s", $_, scalar(s/a/z/)) }` | `zb 1` | `ab 1` | refused (L13) |
| d17 | `my $c = ... // 1; sprintf("%s %s", $g, ($c ? $g++ : 0))` | `2 1` | `1 1` | wrong |
| g4 | `sprintf("%s %s", $g, ($c && $g++))` | `2 1` | `1 1` | wrong |
| d31 | `our %h = (k => 1); sprintf("%s %s", $h{k}, $h{k}++)` | `2 1` | `1 1` | wrong |
| d32 | `my @a = (1); sprintf("%s %s", $a[0], $a[0]++)` | `2 1` | `1 1` | wrong |
| g8 | `my %h = (k => 1); sprintf("%d-%d", $h{k}, ++$h{k})` | `2-2` | `1-2` | wrong |
| g10 | `my @a = (1, 2); sprintf("%s %s", $a[1], ($a[1] = 7))` | `7 7` | `2 7` | wrong |
| g11 | `my $r = { k => 1 }; sprintf("%s %s", $r->{k}, $r->{k}++)` | `2 1` | `1 1` | wrong |

All confirmed. The five missed shapes:

1. **The writer is a call** (d10, g5, g14). The scan looks for `gvsv`/`rv2sv` ops with `OPf_MOD`; a callee's store is not one.
2. **The writer is an implicit `$_` op** (d30, g6, g7). `s///` and `tr///` on the topic have no `gvsv` op.
3. **The writer is in a conditional arm** (d17, g4). The scan follows `->next` only, never `->other`.
4. **The argument is an element** (d31, d32, g8, g10, g11). The refusal is keyed on a package scalar.
5. Not wrong: a `my` scalar (d1, d25, g3 SAME), `print`, `join`, `.`, a user call, a list (d3-d7, d11-d16, d23, d24 SAME).

Shapes 1 and 2 are regressions inside the audited range: at the base the loader refused them (L13, a read at no version), and 1620382c gave the read a version. The audit-16 memory note already says 1620382c made class D silent; the fix 01329afb covers the by-name store only.

### F3. A sort comparator whose callee hands `$a` or `$b` to a writer of `$_[0]` (medium; producer; old)

```perl
my @a = ("b", "a"); sub g { $_[0] .= "." } sub f { g($a) }
my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";   # perl [b. a][a b.], chalk [b a][a b]
```

- Confirmed: c1, c8 (prints `[a b]` for `[a b.]`), c9 (`[3 1 2][1 2 3]` for `[4 2 3][2 3 4]`), c12 (through a method `$o->t($a)`), c14 (under a `map`), g15 (`[b a c][a b c]` for `[B A C][A B C]`). All wrong at the base too.
- Cause: the class C refusal asks `_scalar_stored` (`FromOptree.pm:1785-1789`, `:2670`), which leaves out a `$a` that is only a call's argument (`:2753-2757`). That exclusion was added so `sort { $a->v cmp $b->v }` still lowers. A callee that passes `$a` on is then seen by nobody: the comparator does not hand `$a` to anything itself, so audit 15's rule does not fire either.
- Refused correctly: a direct `g($a)` in the block (c6), a named comparator (c4), a callee that writes through `for ($a)`, `\$a` or a `map` (c2, c3, c7, c10, c11, c13), a code value (c5).

### Notes, not findings

- **`map` over an array a callee shrinks** (m6, m7): `sub f { shift @a; 1 } my @r = map { f(); defined $_ ? $_ : "u" } @a;` prints `2 u u|` for perl's `1 2 3|`. Perl is reading freed scalars here (its stack does not own them; m7 prints `1 1 8`), so this is not a fair wrong answer. It does show the new `AliasList` path is not what runs for a named callee.
- **LOUD, not silent:** a signature `sub new($class, %a)` called with a package scalar value crashes `lli` (s12, u12). Nine of the 1,589 research probes are LOUD (run-time refusals by name).
- Class A (`tr`/`s///` subject), class B (anon callee sees `$_`) and class E (`@_` after removal) held on every new probe: 19 class A, 12 class B, 4 class E, all SAME or refused by name. `chop`, `chomp`, `.=`, `++`, `*=`, a counting `tr`, `s///r` and a match on a package scalar after a callee's write are right.
- The new lowerings in the range held where F1 is not involved: signature callees taking arguments at entry (s1-s9 SAME or refused) and grep collecting places (m1-m4, m8-m20 SAME or refused).

## Recommendations

1. F1 first: it needs no unusual code. Refuse a `place` argument to a generated `new` in chalk until it is read where the constructor reads it.
2. F2: make the reader rule fail closed. Treat a `sprintf`/`printf` argument as a value only when nothing between it and the call can write: no call, no in-place topic op, no branch, and extend the rule to elements. Otherwise refuse.
3. F3: in a comparator that calls a sub, use `_scalar_written` (call arguments included) for every sub but the comparator's own block.

## What I did not check

- Neither full suite, the census, the corpus gate, the ratchet or the gated 22,339 probes. Part (5) is the owner's measurement.
- The 1,589 "ungated" probes were picked by file name; a research probe that shares a name with a gated one was counted as gated and not run.
- Chalk's lowering was not traced. F1 is called a consumer fault from the wire alone.
- I did not bisect chalk for F1, or run the new probes with `SON_NO_PROMOTE=1` or under several hash seeds. Each new probe is deterministic by construction (no hash iteration).
- Positional memory guessing in chalk was checked by grep only.
- The SSA literature summaries were not re-read against the code; audits 10 and 16 cover that ground and the verifier did not change.
- The class E refusal's `'*'` shortcut (`FromOptree.pm:2590-2593`, a code value's callee that removes elements) was read but only probed once (e2, refused by chalk).
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.
