---
name: push-to-pu-only
description: "Owner 2026-12-12: the point of a branch is to protect pu. Push work to its own topic branch in each repo; once every gate passes, Claude fast-forwards pu to it. Never push untested work straight to pu. Pushing to wip/chalk-lib-roundtrip and bson/llvm-corpus as well was never the owner's rule; the agent invented it"
metadata:
  type: feedback
---

Work goes to a topic branch per repo (e.g. chalk `no-file-temp`), pushed
there. When all gates pass on it, fast-forward `pu` to it (ff only; if pu
moved, rebase the topic and gate again).

**Why:** pu is what others build on; a branch keeps unverified work off it.
The old habit -- push to a "work" branch and pu together, every time --
protected nothing, and was presented as the owner's rule when it was not.

**How to apply:** list as standing rules only what the owner said. Gate
first, then ff pu.
