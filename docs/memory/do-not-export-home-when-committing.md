---
name: do-not-export-home-when-committing
description: HOME=/home/runner is for running tests; exported into a shell that then commits, git loses its identity
metadata:
  type: feedback
---

`export ... HOME=/home/runner` followed by `git commit` in the same
shell failed with "Author identity unknown". Twice.

**Why:** git reads its identity from $HOME/.gitconfig.

**How to apply:** pass `HOME=/home/runner` on the test command alone,
never in an `export` that a commit shares.
