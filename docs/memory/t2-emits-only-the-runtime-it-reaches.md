---
name: t2-emits-only-the-runtime-it-reaches
description: "Task #34 (reachable-runtime, 2026-12-09): chalk T2 printed its whole runtime (~310 KB of IR) into every .ll; Chalk::Target::LLVM::Runtime->reached($program) keeps the closure over @names from the program's text. 200 SAME probes: .ll 313 -> 71 KB median, lli eager 0.49 -> 0.13 s, lazy 0.24 -> 0.16 s, outputs identical; eager now beats orc-lazy at every size, so the gates' lazy wrapper no longer pays"
metadata:
  type: project
---

Branch reachable-runtime (chalk e0b4d5275, from 974451647). Follows
[[the-gates-share-one-load-of-b-son]], whose lazy lli existed only because
of the runtime's size.

**What changed.** Printer.pm printed `Runtime::prelude()` (311 KB of .ll
text) at every module's head. Runtime.pm is now a class: it splits the text
into top-level entities (a define up to its column-0 `}`, a multi-line
global up to its `]`, one-line declares and globals, each with the comment
lines before it) and `reached($program)` keeps the closure over the `@name`s
each holds, from the names in the rest of the module. Types, attribute
groups and anything unnamed stay whole.

**Why the static closure is the whole story.** Every runtime definition is
`internal` (t2_msort and t2_sort_cmp_ab are not, and nothing outside the
module calls them either), there is no dlsym and no global_ctors; vtables
(`@t2_vt_*`), END functions (`@x_N`, @chalk_ends), the symtab for symbolic
refs (`@t2_symtab_init`, printed per program), arity messages: all are named
in IR text, so the closure sees them. A name it missed would be lli's "use
of undefined value", loud. A `@` inside a string constant or comment only
keeps more.

**Measured, 200 SAME probes (every 78th of BASELINE.tsv's SAME, wires at
seed 0, LLVM 18, idle machine, sequential):**

| | before | after |
|---|---|---|
| .ll bytes, median (min / max) | 313742 (311486 / 364593) | 71437 (5062 / 128742) |
| lli eager, 200 probes | 98.5 s | 26.8 s |
| lli --jit-kind=orc-lazy | 47.1 s | 31.8 s |

stdout and exit status byte-identical before/after, eager and lazy. Per size
band after (25 KB bands up to 150 KB) eager was faster in every band
(e.g. 50-75 KB: 0.115 vs 0.141 s). **The 600 KB cutoff should go: run lli
eager always.** (gates.sh not changed by this task.)

**Checks.** t/bootstrap/ir/t2-emits-only-the-runtime-it-reaches.t (the
closure on a toy runtime; a print program defines no t2_each and is 6 KB; an
each program defines it; both print what perl prints); all 149
t/bootstrap/ir/t2-*.t pass; wire-verify over chalk's lib: 227 wires, 0
dropped, 0 violations.

**Lessons.**
- A cost paid per program by text the program never names is a reachability
  question over the text: no LLVM tool needed (opt/llvm-link would cost a
  process per probe).
- Labels sit at column 0 inside a define: split entities by their closing
  `}`/`]`, not by "a line at column 0".
- Keep `split ..., -1` so the kept text round-trips byte-identical when
  everything is reached (the parse's own self-check).
- The gates' full run was blocked twice: a container restart, then the
  volume at 0 MB free (ENOSPC in WireBatch's share dir broke the ratchet). A
  gates run needs ~2 GB of free disk under its --out; check `df` first.

**rtg1 (fast-p 16311977, lli eager, chalk e0b4d527): 1h50 wall against
fastg3's 2h29; probes 41m54, ratchet 70m, verdicts WRONG 0 changed 0.** Its
five failures, and what each taught:
- **Vacuous .ll greps.** llvm-lowering.t (`add i64`), llvm-bool-truthiness-
  guard.t (`icmp ne i64`, and every `phi`/`fcmp` there) and llvm-coerce-bool-
  str.t (`xor i1`) matched the RUNTIME printed ahead of @main. A top-level
  `Return($v)` drops $v (`ret i32 0`): the graph never lowered the op at all.
  Now each prints the value and greps @main. Two claims were never true of
  the program: Not is `icmp eq i1 %v, false`, not `xor i1`; And/Or of Int
  with Num or Str merges a boxed `phi %Slot`, not the join (`phi double` /
  `phi %Str`) -- kept as TODO, reported. Int/Num truth is
  `call i1 @t2_truth_i64` / `@t2_truth_num` (the icmp/fcmp live there).
  **Grep the program's part (@main) of a .ll, never the whole module.**
- **chalk's grammar parses `class X { ... }` only**, not the statement form
  `class X;` (grammar-conformance.t PARSE_OK). Every lib class is a block.
- **SHARE-CHECK `hits` is how often the cache answered, not its health.**
  rtg1's 24 (fastg3: 23538) is chalk's wire-verify.t asking for almost
  nothing: its own cache, /tmp/chalk-wire-verify-$UID/<sha of the producer's
  lib>, outside --out, was warm from fastg3 (same producer lib, so same hash).
  A cold one asks the share for every probe. All 24 compiled the same again.
- A test that `plan skip_all`s after tests ran is a Bad plan: skip in a SKIP
  block.

Related: [[the-gates-share-one-load-of-b-son]], [[one-wire-cache-keyed-on-every-input]].
