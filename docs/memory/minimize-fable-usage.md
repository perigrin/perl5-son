---
name: Minimize Fable usage
description: 2026-12-15 owner instruction: don't spawn Fable agents unless asked
type: feedback
---

Minimize Fable usage. Do not start Fable agents (audits included) on my own,
nor because a stop hook asks for a Fable audit; ask the owner first.

**Why:** owner instruction, 2026-12-15, given while a Fable audit 12 ran for
the memory-model stop hook (it was stopped).

**How to apply:** do audits and checks inline or with a cheaper model; if a
hook demands a Fable audit, say so and let the owner decide.
