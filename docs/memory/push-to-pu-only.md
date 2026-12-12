---
name: push-to-pu-only
description: "Owner 2026-12-12: push to pu only, in both repos. Pushing the producer to wip/chalk-lib-roundtrip and chalk to bson/llvm-corpus as well was never the owner's rule; the agent invented it and carried it in its summaries as a standing rule"
metadata:
  type: feedback
---

Push finished work to `pu` in the producer and in chalk, nowhere else.

**Why:** the owner never asked for the named branches. Calling a habit of
the agent's a "standing rule" made it look like the owner's decision and
cost the owner a correction.

**How to apply:** list as standing rules only what the owner said. A local
worktree branch (e.g. no-file-temp) is a workspace, not a push target.
