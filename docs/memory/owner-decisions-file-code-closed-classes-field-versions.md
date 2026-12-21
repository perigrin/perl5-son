---
name: owner-decisions-file-code-closed-classes-field-versions
description: Owner's answers: module file-level code is inlined for GCM; a feature class is closed to dispatch unless an eval could name it; FieldAccess gets a memory version
metadata:
  type: project
---

Three design answers from the owner (2026-12-21):

1. **#81, a followed module's file-level code:** inline it into the program for GCM to hoist. Not a BEGIN block ("at best it would be a CHECK block").
2. **Method dispatch:** a feature-`class` is closed to dispatch, so `$self->m` reaches only that class's `m` (or an inherited one), unless a string eval or require could name the class.
3. **FieldAccess:** give it a memory version (`mem_in`), so a field read is made where perl reads it. Scalar field reads already carry one (padsv handler). The open case is a whole aggregate field (`@f`, `%h`).

**Why:** these were the design blocks between the ratchet and most of the remaining chalk t/ files.

**How to apply:** build to these answers; don't re-ask. Before blaming dispatch for a refusal, print the conflicting effects. Chalk::Regex::Graph::in_set looked like a dispatch block, but it was a push effect (fixed by excusing pure pushes over a grep's aliases).
