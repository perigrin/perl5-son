---
name: push-only-pu
description: push work to pu alone; the per-topic branches (self-host, self-host-ratchet) are no longer pushed
metadata:
  type: feedback
---

The owner asked "why two branches?" about pushing both the work branch
and pu at the same commit, then said: "only push pu".

**Why:** the two branches always held the same commit, so the second
push added nothing.

**How to apply:** `git push origin HEAD:pu` (a fast-forward: check
`git merge-base --is-ancestor origin/pu HEAD` first), in chalk and the
producer alike. Keep the local branch names as they are.
