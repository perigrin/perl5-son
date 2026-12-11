# Final audit of the goal "Make the SoN memory model mechanical and checked, measured" (2026-12-11)

Producer `d7071645` (on `origin/pu` and `origin/wip/chalk-lib-roundtrip`). Chalk `4756d644e` (on `origin/pu` and `origin/bson/llvm-corpus`). No code was changed. This is audit 16 and the last one; its findings are backlog.

## Summary

The goal is met. The memory model the 2026-11-19 audit asked for exists, is on the wire, and is checked in both repos. All 59 of that audit's wrong answers are fixed (52) or refused by name (7).

What the goal did not buy is "no silent wrong answers" in general. Aimed probes still find about 12% wrong, and that rate has not fallen in 17 rounds. Those wrong answers are no longer memory-threading faults. They are stores that are never made, or made to the wrong place, and the verifier cannot see either.

The owner's two calls:

- **Audits 11 to 15 are new work, not validation of this goal: mostly right.** Of their 13 classes, 6 are perl aliases carried as copies. That is the 11-19 audit's finding 7, which it put last and "later". 2 are effect-table or handler drift, which do touch clause (2). None is a broken memory edge.
- **The three walkers are the structural cause: real, but a minority cause.** They explain 2 or 3 of the 13 classes. The larger cause is section 4's matrix.

## 1. Verdict per clause

**(1) No silent wrong answers from the audit: MET.**
- Chalk `t/data/audit-probes/BASELINE.tsv`: SAME 17044, REFUSED 8456, LOUD 83, WRONG 0 (25,583 rows).
- The 59 W1-W10 probes: 52 SAME, 7 REFUSED (`tp7`, `cl23`, `ar21`, `ar22`, `fl5`, `ca29`, `im6`). Hash truth (`m4`, `ht1`, `ht2`, `st10`): SAME.
- I re-ran 19 (16 originals, 3 of audit 15's): 17 SAME, 2 REFUSED by name, none different from the baseline.
- Caveat: a third of all probes are refused. The goal allows that.

**(2) Producer placement is mechanical: MET, with one soft spot.**
- One constructor: `_place` and `_pin`, `lib/SoN/FromOptree.pm:960-1000`. 101 calls to `_place`. The 26 other `set_memory` calls are all merges (a Phi, or one walk's memory copied to another). The 11-19 audit counted 89 hand sites.
- Package scalar in a loop: `pg1`'s wire reads `$g` as `EntryDef` with `mem_in` the header's memory Phi. No value Phi.
- Dynamic method call (`dyn1`), may-fault division (`fl1`: `Divide ^0`), list assignment (`slice1`, `swap1`, `la6`): pinned, SAME.
- Effect table: `lib/B/SoN/EffectTable.pm`, the verifier reads the same table.
- Soft spot: the table is hand-written claims per op name. Audit 15's Y1 was a wrong claim (`sprintf` pure; `%n` stores). It is fixed by a refusal.
- Not checked by reading: that no list-assign pin still keys on a stamp. `_is_aggregate_node` still has 17 uses.

**(3) Wire v2: MET for chalk. One leftover in the producer.**
- `pg1`'s wire: `Loop [5,26]` (way in, way round), `If [6,11]` for the test, memory `Phi [5,26]`, `Call ^25 m25 OUT`, `Return ^20 m15`.
- Record: `Assign [...] record=true`, on no chain. `_pin` dies if a record is put on the chain (`:981`).
- Eval: `Exc [call]` -> `Region catch=true` -> the `$@` store -> join `Region [body end, catch]` with a two-input memory Phi (`lo2`).
- Braun, one walk: `_braun_phis` / `_braun_seal` (`:17929-18060`). No scout sub is left. Nested loops at depth 8, 12, 14 take 0.30, 0.36, 0.40 s. It was 20 s at depth 14.
- Chalk: `Phi::is_memory` and `Assign::is_placed` are gone (`t/bootstrap/ir/loader-refuses-wire-v1.t:30`). `memory_input` has 0 hits in `lib`.
- Leftover: the producer's own deparser still reads v2 through `SoN::Wire::as_v1` (`lib/SoN/Wire.pm:70`), which guesses which `mem_in` was an operand. The clause names chalk, so this does not fail it.
- 33 stale comments in `FromOptree.pm` still describe the scout (for example `:25075` "TWICE: a scout pass").

**(4) Checked: MET.**
- `lib/SoN/Verify.pm`: V3 `write-unreachable` is the walk back from each Return's `mem_in`. V6 is "every read names a version". All rules are hard.
- Producer: `t/wire-verify-ratchet.t`, `t/wire-verify-rejects-hand-broken-wires.t`. Chalk: `t/bootstrap/ir/wire-verify.t` (its lib wires and the probes; `%HELD` is empty), `loader-enforces-the-memory-invariant.t`.
- Loader: `lib/Chalk/IR/Serialize/WireInvariant.pm` L1-L10, called at `JSON.pm:1381`.
- My check: 9 probe wires, 0 violations. I then cut one write out of the chain in 6 of them. The verifier caught all 6 (`write-unreachable`).

**(5) Verified and pushed: MET, on the gate numbers as handed over.**
- Producer suite 919 files, 0 failing. Chalk 1008, 0 failing. ROUNDTRIP 426, DIFFERS 0, LLI_FAIL 0. Corpus 222. Probes WRONG 0, SAME lost 0. Deparse round trip 429.
- `tools/gates.sh` and `tools/wire-verify.pl` are committed. Both heads are on both remotes' `pu`.
- I did not re-run the suites or the sweep.

## 2. The 2026-11-19 findings

Numbers are the departures table's rows.

| # | finding | now |
|---|---|---|
| 3, 4 | `Assign`, sub `Call`, `Return` take no memory | closed |
| 5 | writes pinned by hand | closed (`_place`) |
| 6 | records look like stores | closed (`record`, V7, L5) |
| 7 | reads with no version (W4, W10) | closed (V6 hard; `ef9`, `nv1` SAME) |
| 8 | package scalar as a loop value Phi (W1) | closed |
| 9 | effects riding value edges (W3) | closed; the table is hand claims |
| 11 | one node, three roles; no `Proj` on a call | open by choice; `Exc` was added |
| 12 | no verifier | closed |
| 13 | `local` restore on listed exits (W6) | closed on the probes; some nested-block `local` is refused |
| 15, 16 | no `If` for the loop test, no back edge | closed |
| 17 | scout double walk | closed |
| 18 | `redo`, backward `goto` refused | open, loud |
| 20 | dynamic method call unpinned | closed |
| 21 | arguments are values (W5) | **open.** Sub arguments can be places (`place => 1`, `:6628`). W5's three probes are refused. foreach, map, grep and sort aliases are still copies |
| 22 | eval join without a catch edge | closed |
| 23 | `Divide` / `Modulo` float (W7) | closed |
| 24 | pinned unread may-die read (`fl5`) | open, refused |
| 25 | `die` of a reference | closed |
| 26 | `DESTROY` (W8) | refused, as recommended |
| 27 | pinned hash-consed nodes | guarded: `_pin` refuses a second pin (`:985`) |
| 28 | type guess decides pinning (W2) | W2 all SAME; not proved by reading |
| 29 | autovivifying read (W9) | closed (`fl11` SAME) |

Rows 1, 2, 14, 19 were "sound, keep" and are kept. Row 10 needed nothing once edges were named.

## 3. Against the literature

**Where it matches.**

- *Memory SSA (Cytron's one heap variable; LLVM-style def, use, phi).* `mem_out` is a def, `mem_in` a use, a memory Phi a phi. One chain, no partition. Sound and simple.
- *Click, libFIRM, the VSDG.* Store, call and Return all name the state they follow. The Return consumes it. A write the Return cannot reach is an error (V3), not dead code.
- *Braun et al.* Header Phis before the body, one walk, sealing at the latch, trivial Phis forwarded (`phi-trivial` is a verifier rule).
- *Exceptional edges.* Each node that may die inside an eval gets its own `Exc` edge to the catch. The catch takes the memory at that node: in `eval { $g = 1; 1/$d; $g = 2 }` the `$@` store's `mem_in` is the `$g = 1` store. This is the factored-edge form and it is right.
- *Click on faults.* A division that may fault has a control input.

**Where it departs, and it matters.**

1. **Aliases are copies, not places.** Kelsey's rule (a captured, mutated variable is a cell) is followed for closures and partly for sub arguments. foreach, map, grep and sort `$a`/`$b` aliases are copied, then written back by hooks (`%ON_SLOT_STORE` inside `_place`, `:969`). A hook hears only the events someone listed. Audits 12 to 15: V1, W1, X1, X2, X3, Y3.
2. **Braun's Phis are placed by a pre-scan, not on demand.** `_may_write_targs` decides which slots get a Phi before the body is walked. Braun makes a Phi when a read needs one. The pre-scan is a second statement of "what does this op write". A miss is refused at sealing, so it is loud. It is one more list to keep in step.
3. **A read is not ordered before the store that kills its version on the wire.** Click schedules a Load before the next Store. Here chalk's chain walk does it by rule. The verifier cannot check a consumer's schedule.
4. **The effect table is keyed by op name.** An effect can depend on an argument (`%n`, a comparator that writes `$a`). The literature's answer is a conservative row plus a proof to relax it, not a pure row plus a shortcut.
5. **A call is still its value, its memory and its control point.** No wrong answer traces to this now.

**What the theory does not cover.** The verifier proves the memory edges are well formed. It cannot prove a store was made, or made to the right place. It flagged 0 of the wrong wires in audits 6 to 15. Only running the program against perl finds those.

## 4. Structural risks

**The trend.** Wrong per probes written, over 17 rounds (the goal audit, the re-audit, final audits 1 to 15): 19%, 14, 13, 7, 11, 9, 12, 11, 5, 4, 7, 4, 14, 16, 12, 20, 13. Flat. Each round's fixes hold; the next round finds the neighbour.

My own 73 fresh probes were not aimed at known weak spots: 8 statements in 5 walker positions, 30 alias and evaluation-order shapes, 3 evals with faults. Result: 60 SAME, 13 REFUSED, 0 WRONG. Ordinary code is in better shape than 12% suggests. The 12% is what a hunter finds.

**Is the three-walker duplication real? Yes.**
- `_translate_from` (main, 1400 lines, `:3127`), `_walk_loop_body` (1221, `:20920`), `_walk_branch` (907, `:25556`).
- 20 op names are dispatched in all three: `and`, `or`, `dor`, the three `*assign`, `cond_expr`, `enter`, `leave`, `nextstate`, `entertry`, `entertrycatch`, `enterloop`, `leaveloop`, `range`, `return`, `leavesub`, `leavesublv`, `die`, `subst`.
- `and` / `or` alone is about 450 lines in main, 750 in the loop body (8 guarded blocks, `:21336-22080`) and 330 in the arm walker.
- Value ops are already shared: all three reach `_step_op` (`:8152`) through one wrapper.
- Drift it caused: X3 (audit 14), Y2 (audit 15), part of W1 (audit 13).

**What merging costs.** A rewrite in one go is several weeks and puts the 17,044 SAME at risk. It is not needed. The cheap path is the one audit 15 already took for `s///`: move one op's handling into one sub that all three call. `cond_expr`, `entertry` and the `*assign` ops are mostly there already. What is left is `and`/`or`/`dor` (the bulk), scope enter and leave, `return` and `die`. Each step is days, and the probe gate is the safety net. Add a ratchet: the count of inline op-name branches per walker may fall, never rise.

**What else keeps producing wrong answers.**

1. **The op x storage matrix, kept by hand.** An in-place op (`s///`, `tr`, `.=`, `++`, `chop`, `substr`, op-assign) meets a target that is an SSA `my`, a `my` in memory, an `our`, an element, a field, an alias copy, or `($x = $y)`. Each handler finds its target and stores back in its own way. Audits 9 to 13 are five walks along this matrix (S2, T1, U1, U2, V2). `_place` threads a store that is made. Nothing guarantees one is made. The one mechanical guard is the wrapper at `:8076-8080` ("stores and its handler made no store" is a GAP). It covers `_step_op` only, not the walkers' inline handlers, and not "which place".
2. **Aliases as copies.** Section 3, point 1.
3. **Pre-scans as a second semantics.** `_may_write_targs`, `_body_writes`, the `_arm_has_*` family, `ModSets`. Each has its own idea of which ops write.
4. **Refusal in the consumer, behind dead-code removal.** Y1: chalk refused `%n` only where it emitted the `sprintf`, and a dead `sprintf` was never emitted. A refusal for a producer fact belongs in the producer.
5. **Shortcuts.** 21 `shortcut:` comments in `lib`. Audit 15 showed one become a wrong answer the first time it was probed.
6. **Refusals hide capability.** 33% of probes are refused. Several fixes turned WRONG into REFUSED (30 of audit 15's 46). That is right for safety, and it needs its own number so it does not grow unseen.

## 5. Next, ranked by silent wrong answers removed

1. **Make "a store was made, to this place" a checked fact for every op.** One table says, per op, which operand it writes. The walk, the pre-scans and the alias hooks all read it. Extend the `:8076` guard to the three walkers' inline handlers.
2. **Finish aliases as places** for foreach, map, grep and sort (`docs/plans/2026-11-24-aliases-as-places.md`, design 1). Until then, refuse any write through an alias over a list that is not a place.
3. **Replace audits with a standing differential fuzzer.** Generate op x storage kind x alias kind x walker position x context from a grammar, run a slice nightly, gate on WRONG 0. The audits' generators are the seed. The verifier will not find these.
4. **One handler per op across the walkers,** `and`/`or`/`dor` first, with the ratchet above.
5. **Probe every `shortcut:` and every `%PURE` row** whose effect can depend on an argument. Make the row conditional or refuse in the producer.
6. **Track REFUSED as a number** beside SAME, and move producer-fact refusals out of chalk's emission path.

## 6. What was not checked

- Neither suite, the census, the corpus gate, the ratchet or the full sweep. Section 1's gate numbers are as handed over.
- Whether every list-assign pin is by storage and not by stamp (finding 28): judged by probes only.
- Chalk's `Analysis.pm` and lowering beyond the loader.
- The catch edge for a store that itself faults (I read one wire with a faulting division).
- The literature is from `docs/research/ssa/` summaries and the 11-19 audit's quotes; I did not re-read the papers.
- My 73 probes are in the scratchpad, not committed. They found nothing wrong.
- The skill `i-have-adhd` named in `CLAUDE.local.md` is not installed here and was not loaded.
