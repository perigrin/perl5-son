---
name: state-is-a-location-and-a-once-flag
description: A named sub's `state` lowers as a file-lexical-like location plus a once-flag slot; a module's start values come from the compiling process, the flag from PADSTALE
metadata:
  type: project
---
A named sub's `state` variable lowers as a shared slot, like a file lexical (`_state_slots`, `%STATE_SLOT`). The `once` op's pad flag is a second slot. The walk reads the flag, stores 1 into it, and walks `$was or INIT`. A closure's or a `my sub`'s state stays refused, and so do an initialiser that may die and a `state @a`.

**Why:** the owner's decision (2026-12-17): "state is a my without scope re-initialisation". In a followed module, a BEGIN can run the sub, and perl keeps what it set (the `m1m1` probe). So the start values are those the compiling process left. The once-flag SV holds no value. perl's flag is its PADSTALE bit (B::SVs_PADSTALE, 0x40000), set until the first run.

**How to apply:** in `%FILE_LEXICALS`, record a state variable as is. Record a once-flag as `\(FLAGS & PADSTALE ? undef : 1)`, never the SV itself. Never record a state slot as undef "to be safe": that silently runs the initialiser twice.
