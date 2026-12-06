---
name: subst-does-not-pass-the-step-wrapper
description: "f8-b R3/R7 lessons: s/// is walked by _translate_subst, never through the per-op step wrapper -- a hook there (_note_alias_operand, _mark_readonly) misses it; perl reads a freed SV when a call shifts the array an earlier flattened item came from, so a copy is only for `grows`"
metadata:
  type: feedback
---

Two traps met while lowering audit 8 R3 and R7:

1. A per-op hook in the step wrapper (after `_note_alias_operand`) never
   sees an s///: its call sites call `_translate_subst` directly. The
   ReadOnly mark for `s///` (no /g, false) had to be added around both
   `_translate_subst` calls, with the stack top taken before.
2. `f(@a, shift @a)`-like shapes: perl flattens @a onto the stack as SV
   pointers and a later shift frees the first -- perl then reads a freed
   (reused) SV. A snapshot copy gives a "sane" answer that is not perl's.
   The copy (`_array_copy_here`) is made only where every effect on the
   array `grows` it (push, unshift): a grow reallocates, the SVs survive.

**How to apply:** for a hook on "every op", grep the op's own handler
call sites too; for an aliasing fix, check perl (5.44 since 2026-12-06; this said 5.42) on shrinking shapes
before calling them the same as growing ones.
