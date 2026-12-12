---
name: an-exit-is-not-a-returning-exit
description: "_build_single_exit's 'dies' test (FromOptree.pm) knew Unwind but not a builtin exit Call, so a sub with `return $obj->m unless $c; ...; exit 0` had two returning exits and the unknown-count merge refusal fired: Chalk::CodeGen::Harness::LLI::lli blocked 8 of 72 sampled chalk t/ files. Fixed: an exit path ending on a builtin exit Call never returns"
metadata:
  type: project
---

Found compiling chalk's t/** (2026-12-12). `exit` is a pinned effect Call
(`$void_effect_call`), and control goes on through it, so the exit's control
is the Call itself, not an Unwind.

**Why:** "does this path return" was answered by node kind (Unwind), and exit
is a different kind that also never returns.

**How to apply:** anything that asks whether a path returns must treat die
and exit alike. Test: t/an-exit-is-not-a-value-a-returned-call-merges-with.t.
The 8 tests now stop at blocker 1 (`@_` argument reads, File::Temp).
