# Memory model final audit 12

Date: 2026-12-15. Read-only audit; no repository file was changed, nothing committed.

- Producer (B::SoN): `/tmp/claude-0/wt/aw-p`, 78492bc2 (branch `audit16-wrongs`, pushed `pu`).
- Consumer (chalk): `/tmp/claude-0/wt/aw-c`, abb236784.
- Env for every command: `PATH=/opt/perl-5.44.0/bin:$PATH HOME=/home/runner LLI=/usr/bin/lli`, perl 5.44 as the oracle.
- Scratch: `.../scratchpad/a12/`. Probes are in `a12/probes/` (n01-n73, x01-x27 without x17, y01-y25, z01-z06: 130 files). Runner: `a12/one.sh FILE` (wraps `AuditProbe::run_probe`). Results: `a12/new1.txt`, `new2.txt`, `new3.txt`, `old11.txt`, `wrong-confirm.txt`.
- Not re-run, as agreed: probe dirs p, q, w, the producer `t/wire-verify*.t`, the full suites, the census, the corpus and the gated probes.

## Summary

Parts 2, 3 and 4 hold on the code and wires I checked. Audit 11's F1, F2 and F3 are fixed: F1's 11 probes print what perl prints, and the 13 F2 and 6 F3 probes are refused by name.

Of the 130 new probes, 65 are SAME, 43 REFUSED, 0 LOUD and **22 WRONG**. The 22 fall into three groups. All three are old: the same 12 probes I tried at the audit-10 producer (6d622be3) are wrong there too. `SoN::Verify` reports 0 violations on all 22 wires. Each one is a legal wire in which a read names the wrong version, or a refusal that should have fired did not.

- **G1 (10): `$x = $x . E`, where `$x` is a package scalar or an element and E writes `$x`.** The leading operand is read before E runs. The simplest case has no call: `our $x = "a"; $x = $x . ($x = "z");` prints `az` where perl prints `zz`.
- **G2 (7): a sort block in a package other than `main`.** The class C refusal ("calls a sub which may write `$a` or `$b`") checks `$main::a`, not the package's own `$a`. So even a callee that does a plain `$a .= "."` is missed. This is a sibling of F3.
- **G3 (5): sprintf siblings of F2.** One shape passes an element and a later `map`/`grep` body writes it through `$_`. The other passes `$1` and a later match changes it.

## Verdict per goal part

| part | verdict | evidence |
|---|---|---|
| 2. Placement is mechanical | **Met, with one placement defect (G1)** | One constructor: `_place` `lib/SoN/FromOptree.pm:960` = `_pin` (`:979`) + `mem_out` + the sim's memory; `_seat` (`:1023`) is the only `set_control_in` in FromOptree; `t/placement-one-constructor.t` holds this on the source. Two exceptions, both small: `_call_memory_barrier` (`:7920`) also makes versions (exempted by name in that test), and `lib/B/SoN.pm:4187` seats a field-default graph's `Return` by hand (a file the test does not scan; a trivial graph). Wire checks (`a12/w1.pl`, `w3.pl`): a package scalar `+=` in a `for` loop reads `EntryDef $g mem_in=<loop memory Phi>`; a dynamic method call `$o->$m()` is `Call dispatch_kind=dynamic_method` with `control_in`, `mem_in`, `mem_out`; `10 / $d` is a `Divide` with `control_in` (pinned, no version); `srand`, `rand`, `time`, `unlink` are on the control chain with `mem_in` and `push` is a version, following `B::SoN::EffectTable`; `($h{a}, $x, $g, $a[0]) = ...` is a placed `Assign` (targets 4) plus an `EntryWrite` for `$g`. Verify: 0 violations on both. **But** G1 is a read placed at the wrong version: in `n22.pl`'s wire the operand `EntryDef $x` has `mem_in=5` (the store before the call), while perl reads it after `Call main::f` (`mem_in=7`). |
| 3. Wire v2 | **Met** | Wires are `version: 2` with no `profile`. Every write/call/Return/read in `w1`, `w2`, `w3` carries `mem_in`. Memory is never in `inputs` (`mem_operand` flags it). Records are flagged (V7/L12). Eval (`a12/w2.pl`, `eval { local $g = 2; die ... }`): `Unwind` → `Exc` → `EntryWrite binds` (the `local` restore) → catch `Region` → `EntryWrite $@`, then the join `Region` and memory `Phi [27,32]`. Loop: `Loop inputs=[entry, back]`, test `If` + `Proj`, memory Phi on the Loop and a one-input exit Phi. Braun: `_braun_phis`/`_braun_mem_phi`/`_braun_seal`/`_braun_seal_memory` (`FromOptree.pm:18262-18392`): header Phis from a pre-scan, a single body walk, sealing at the latch, a scan miss refused by name. `%LOOP_HINTS` and the scout walk exist only in comments (31 stale "scout" comment lines remain). Chalk: `grep -rn 'is_memory\b\|is_placed' lib` finds only the comment `lib/Chalk/IR/Node/Phi.pm:42`. The loader takes `mem_in` by name (`lib/Chalk/IR/Serialize/JSON.pm:623-627`). Residue, not positional guessing: `Ref::element_ref_unseen` (`lib/Chalk/IR/Node/Ref.pm:162`) asks whether an array's consumer has a memory version among its value inputs, as a heuristic for "read through memory". |
| 4. Verifier and loader | **Met** | `lib/SoN/Verify.pm`: V3 `write-unreachable` (`:519-534`) walks back from each Return/Unwind `mem_in` and from headless-loop memory Phis; V6 `read-unversioned`; V1/V2/V5/V8/V9 as documented (`:350-380`). Chalk: `prove -Ilib -It/lib t/bootstrap/ir/loader-refuses-what-the-verifier-rejects.t t/bootstrap/ir/loader-enforces-the-memory-invariant.t` gives `All tests successful. Files=2, Tests=77`. The first holds L12-L14 = V7/V6/V2b, wire by wire against `SoN::Verify` (live wires and hand-broken ones). The second holds L1-L10, the `mem_in` invariant (L1 named versions, L2 versions on both chains, L3 Return/Unwind `mem_in`, L4 reachability, L9 values-only inputs). Limit: the verifier checks the wire's form, not which version is the right one. All 22 WRONG wires pass it. |
| 5. Audit 11 fixes, and siblings | **F1/F2/F3 fixed; siblings: not met (22 WRONG)** | Re-ran all 160 audit-11 probes (`a11`-`f11`): SAME 108, REFUSED 52, LOUD 2 (s12, u12: the known `lli` crash on a signature `new`), WRONG 2 (m6, m7: perl undefined behaviour, excluded). F1: u1, u2, u8, u11, t2, t3, t4, t6, t8, s10, s11 are all SAME. F2: d10, g5, g14, d30, g6, g7, d17, g4, d31, d32, g8, g10, g11 are all REFUSED with `B::SoN: GAP: a sprintf argument a later argument of the same call writes ...`. F3: c1, c8, c9, c12, c14, g15 are all REFUSED: B::SoN skips the comparator (`GAP: a sort comparator block that calls a sub which may write $a or $b`), so chalk says `a sort comparator with no body`. New probes: see below. |

## Every WRONG probe

All 22 were confirmed twice (`a12/wrong-confirm.txt`), and each has 0 `SoN::Verify` violations. "old" means also WRONG with the audit-10 producer (`scratchpad/p-6d622be3`) and today's chalk.

### G1. `$x = $x . E` reads `$x` before E (high; producer; old)

Perl fuses `$x = $x . E` into a STACKED `multiconcat`, which reads its operand SVs when it runs, after E. The producer reads the leading operand at the version before E. A `my` destination is right (y01, z01). So is `.=` (x01, x03, x04, z06), `my $s = $x . f()` (x02), `$x = "$x" . f()` (y08) and `+` (x05, x06, z04).

| probe | source | perl | chalk |
|---|---|---|---|
| n22 (old) | `our $x = "a"; sub f { $x = "z"; "b" } $x = $x . f(); print "$x\n";` | `zb` | `ab` |
| x07 | `our $x = "a"; sub f { $x = "z"; "b" } $x = $x . "-" . f(); print "$x\n";` | `z-b` | `a-b` |
| y02 | `my @a = ("a"); sub f { $a[0] = "z"; "b" } $a[0] = $a[0] . f(); print "@a\n";` | `zb` | `ab` |
| y03 | `our $x = "a"; sub f { $x = "z"; "b" } $x = $x . f() . "c"; print "$x\n";` | `zbc` | `abc` |
| y04 | `our $x = "a"; sub f { $x = "z"; "b" } sub t { $x = $x . f(); $x } print t(), "\n";` | `zb` | `ab` |
| y05 (old) | `our $x = "a"; $x = $x . ($x = "z"); print "$x\n";` | `zz` | `az` |
| y06 | `our $x = "a"; for my $i (1 .. 2) { $x = $x . ($x = "z$i") } print "$x\n";` | `z2z2` | `az1z2` |
| y07 | `our %h = (k => "a"); sub f { $h{k} = "z"; "b" } $h{k} = $h{k} . f(); print "$h{k}\n";` | `zb` | `ab` |
| z03 (old) | `our $x = "a"; $x = $x . "-" . $x++; print "$x\n";` | `b-a` | `a-a` |
| z05 (old) | `our @a = ("a"); $a[0] = $a[0] . ($a[0] = "z"); print "@a\n";` | `zz` | `az` |

Where: the STACKED-destination branch of the multiconcat handler (`FromOptree.pm:14282-14560`, package store at `:14483-14519`). The fail-closed "an SV perl hands on is read when its consumer runs" rule (`_refuse_unread_sv`, `:29186`) does not reach this form.

### G2. A sort block outside package `main` (high; producer; old; F3 sibling)

`translate_sort_body` takes `$pkg = $cv->STASH->NAME` (`FromOptree.pm:1785`), which is the stash of the enclosing CV (`main` for the program, or a sub's home package). Perl's sort aliases the current package's `$a`/`$b` (the COP's stash). Under `package P;` the class C check looks at `$main::a`, and both `_scalar_stored` and the new `_ab_handed_to_a_writer` miss.

| probe | source | perl | chalk |
|---|---|---|---|
| n28 (old) | `package P; my @a = ("b", "a"); sub g { $_[0] .= "." } sub f { g($P::a) } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| x21 (old) | `package P; my @a = ("b", "a"); sub g { $_[0] .= "." } sub f { g($a) } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| x22 (old) | `package P; my @a = ("b", "a"); sub f { $a .= "." } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| x23 | `package P; my @a = ("b", "a"); sub f { $P::a .= "." } my @s = sort { f(); $a cmp $b } @a; print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| x24 (old) | `package P; my @a = (2, 1); sub f { $a *= 10 } my @s = sort { f(); $a <=> $b } @a; print "[@a][@s]\n";` | `[20 1][1 20]` | `[2 1][1 2]` |
| y15 | `my @a = ("b", "a"); my @s; { package P; sub f { $a .= "." } @s = sort { f(); $a cmp $b } @a } print "[@a][@s]\n";` | `[b. a][a b.]` | `[b a][a b]` |
| y16 | `sub srt { package P; my @a = ("b", "a"); sub f { $a .= "." } my @s = sort { f(); $a cmp $b } @a; "[@a][@s]" } print srt(), "\n";` | `[b. a][a b.]` | `[b a][a b]` |

These are refused correctly: the same shapes in `main` (n24, x25, n30), a direct write in the block under `package P` (x27, a different check), and a callee writing via `my $r = \$_[0]` or `for (@_)` (n25, n26).

### G3. sprintf reads an argument a later argument changes (medium; producer; old; F2 siblings)

`_argument_written_later` (`FromOptree.pm:10349`) knows a passed package scalar, the topic or an element. As writers it knows a call, an in-place `s///`/`tr` on the topic, and an OPf_MOD op naming the same key. It misses two shapes:

- An element whose write goes through `$_` inside a `map`/`grep` body: the key is `$main::_`, not `elem`.
- `$1`, whose "write" is a later match: no OPf_MOD op is involved.

`print`, `join`, `.` and list assignment refuse the `$1` shape by name (x10-x13), and so does `printf` (y09). `printf` with the element shape is right (y11).

| probe | source | perl | chalk |
|---|---|---|---|
| n06 (old) | `my @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(map { $_++ } @a)); print "$s @a\n";` | `2 2 2 3` | `1 2 2 3` |
| x16 (old) | `my @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(grep { $_ .= "x" } @a)); print "$s @a\n";` | `1x 2 1x 2x` | `1 2 1x 2x` |
| x19 (old) | `our @a = (1, 2); my $s = sprintf("%s %s", $a[0], scalar(map { $_ *= 3 } @a)); print "$s\n";` | `3 2` | `1 2` |
| n10 (old) | `"ab" =~ /(a)/; my $s = sprintf("%s %s", $1, ("b" =~ /(b)/ ? 1 : 0)); print "$s\n";` | `b 1` | `a 1` |
| x15 (old) | `"ab" =~ /(a)/; my $s = sprintf("%s %s", $1, scalar("b" =~ /(b)/)); print "$s\n";` | `b 1` | `a 1` |

## Findings, ranked

1. **G1, high.** The shape is ordinary code (`$total = $total . f()`, where `f` logs into the same global). It is a wrong version on a legal wire, so neither the verifier nor the loader can see it. Fix idea: read the STACKED multiconcat's operands that name its destination at the version where the multiconcat runs (as `.=` already does), or refuse when a later operand may store the destination (`_later_may_store_sv`).
2. **G2, high.** This is a one-line cause (`$cv->STASH` instead of the sort op's COP stash), and it makes the whole class C refusal, by-name stores included, blind outside `main`. Any module that sorts with a block calling a helper is exposed. Fix idea: key on `CopSTASH` of the `nextstate` before the sort op.
3. **G3, medium.** The F2 rule still enumerates writers instead of failing closed. Fix idea: in `_argument_written_later`, treat any later `mapwhile`/`grepwhile`/`sort` body or `foreach` that may store through `$_` as a writer of any passed element, and any later match (`match`, `subst`, `qr` use) as a writer of a passed capture variable. Or reuse `_later_may_store_sv`, which already refuses these for print/join.
4. **Notes, not defects.** The audit-11 m6/m7 remain WRONG (perl UB). s12/u12 remain LOUD (an `lli` crash, visible). n29 (`sort { $n++; ... }` comparison count) is SAME.

## Probes that held (what the 108 non-WRONG new probes covered)

- `my` scalars passed to sprintf and written later, by a call, assignment or `++` (n01-n03, n14): SAME.
- printf by alias (n12-n14, y11): SAME.
- `$x + f()` with package and closure `$x` (n19, n20, x05, x06, z04): SAME.
- `$i + $i++`, `$a[0] + $a[0]++` (n21, n23): SAME.
- Calls writing `$_[0]`: through `\@_`, `&g`, `shift` then `$_[0]`, `@_ = ()`, `$$r`, a topic loop, a closure (n37-n40, n43, n44, n50): SAME. `goto &g` and `for (@_)` writes were refused.
- Closures (n47-n49): SAME. The two-instance case (n46) was refused.
- `local` of scalars, a die out of a `local` frame, `last` out of a `local` (n51, n55, n56): SAME. `local` of elements was refused.
- eval: lexical/array state kept after `die`, nested `$@`, eval inside a loop (n57-n60): SAME.
- Loops over package scalars, `next LABEL`, `while` with `shift`/`push` (n61-n63, n72): SAME.
- Swaps and slices (n64, n65), references to globals and elements (n67-n70): SAME or refused.
- map/grep aliasing (n31-n35): SAME or refused.
- Class `new` with element, `$g[0]`, sub, `($g = 5)` and map-topic arguments (y18-y23, y25): SAME. These are F1 siblings, and all held.

## Against the literature

- **Click's Sea of Nodes (Click and Paleczny 1995; Click 1995).** The wire keeps Click's three edge kinds. Values are `inputs`. Control is `control_in`, with `If`/`Proj`/`Region`/`Loop`. Memory is now its own named edge instead of an input slot, which is cleaner than Click's positional memory input. It departs from Click in three ways:
  - Every memory-touching node, and every may-fault node, is also pinned on the control chain in program order. That gives little scheduling freedom: closer to a CFG in SSA form than to a floating sea. For a correctness-first consumer that is a sound trade.
  - There is one memory state and no alias classes (no C2-style `MergeMem` or slices), so every write orders against every read. That is conservative and correct.
  - The hard part is not in the graph. It is the frontend's choice of which version an operand read names under perl's "operands are SVs read when the consumer runs" rule. Click's model has nothing to say about that. G1 and G3 are both here.
- **Braun et al. 2013, "Simple and Efficient Construction of SSA Form".** The loop construction follows the paper's seal step: incomplete header Phis, one walk, seal at the latch, trivial Phis forwarded, memory handled as one more variable (`#mem`). Braun creates incomplete Phis lazily on a read in an unsealed block. This producer instead pre-creates them for a pre-scanned may-write set, then checks the scan at sealing and refuses a miss. That is a fail-closed hybrid; it is not a lazy `readVariableRecursive`. Trivial-Phi removal is done for loop Phis at sealing (V8 `phi-trivial` checks it). I did not see Braun's recursive re-check of a Phi's users after removal, so a Phi made trivial by a forward may stay (a size cost, not a correctness one).
- **Memory SSA (Chow et al. 1996 HSSA; Novillo 2007; LLVM MemorySSA).** The mapping is direct:
  - `MemStart` = liveOnEntry.
  - A node with `mem_out` = MemoryDef.
  - A read with `mem_in` = MemoryUse.
  - A memory `Phi` = MemoryPhi.

  The verifier's V3 (every def reaches a root), V5 (`mem_in` is the nearest def back along control) and L1 (every `mem_in` names a def) match MemorySSA's own verifier checks. Like LLVM's MemorySSA, there is one memory variable and no clobber walker, so a consumer must treat `mem_in` as "may be clobbered by any earlier def". The gap the literature does not cover is perl's aliasing: a pushed scalar is a place, read at the consumer. The aliases-as-places work (`fields.place`, L10, V12) is the principled answer, because it makes the consumer the MemoryUse. G1 and G3 are shapes still modelled as an early value read, and patched by enumerating refusals instead.

## What I did not check

- The full suites, census, corpus, gated probes, the p/q/w probe dirs and the producer `t/wire-verify*.t` (excluded by the brief, or measured by the owner).
- I did not trace chalk's lowering. G1-G3 are called producer faults from the wire (G1: the read's `mem_in`) and from the refusal code (G2, G3). I did not bisect beyond the audit-10 producer.
- That `placement-one-constructor.t` still passes: I read it but did not run it. I also did not run Verify on wires other than w1-w3 and the 22 WRONG ones.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed in this session and was not loaded.

## Follow-up (2026-12-15)

The audit's 130 probes are kept in `son-ir-audit-2026-11-19/probes/m/`.
All 22 WRONG are now refused by name (producer, tests first):

- G1: `_step` refuses a STACKED multiconcat (`$x = $x . E`) whose later
  operand may write the assigned scalar (`_argument_written_later($cv, $op, 1)`).
- G2: `_ab_may_be_written` checks every package whose `$a`/`$b` is stored or
  handed to a call, not only the sub's stash.
- G3: `_argument_written_later` also refuses a later map/grep when an element
  is passed, and a later match when a capture variable is passed.

Rerun of the 130: SAME 64, REFUSED 66, WRONG 0. y17 went SAME -> REFUSED: its
callee writes `$P::b` (`.= ""`), the G2 class; it matched only because the
write changed nothing.
