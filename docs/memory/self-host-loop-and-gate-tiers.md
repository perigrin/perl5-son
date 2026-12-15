---
name: self-host-loop-and-gate-tiers
description: the owner's SDLC -- fix the lightest failing chalk t/ file, check census + corpus-gate + deparse, run the ratchet; suites and probes only on demand
metadata:
  type: project
---

The goal is chalk compiling its own t/**.t files, one at a time. Probe
parity is not the goal: thousands of probes cost about 75 minutes a run
and nobody could say how much of that moved self-compilation.

**Why:** the owner measured the per-push gate at over an hour, most of it
testing things not known to move the goal.

**How to apply:** take the failing t/ file that loads the fewest modules
(chalk's and everyone's: `tools/self-host.pl --next`). Fix it test first.
Along the way check only census, corpus-gate (`tools/gates.sh --only
census,corpus-gate`) and deparse (`tools/corpus-roundtrip.pl`). Then run
the ratchet. A gain of 1 or more means push and pick the next file. Less
than 1 means run the on-demand suites and probes and fix. Stop at +10
for review.
