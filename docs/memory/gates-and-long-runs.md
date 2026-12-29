---
name: gates-and-long-runs
description: no deparse gate, ratchet skips the probes, gates.sh needs a git checkout; exit 0 is not a pass; a failing son-corpus-wide.t deadlocks prove
type: reference
---
- gates.sh's gates: producer-suite, chalk-suite, census, corpus-gate, probes, ratchet.
  The deparser floor is inside ratchet; ratchet does NOT verify the probes' wires.
- Read the log for `Failed test`, `Wstat` and the last `Result:`. A background job's
  exit 0 says its last command worked. A run that printed only an @INC error tested nothing.
- audit-probes.pl prints at the very end, and exits 1 at any LOUD.
- Run suites on frozen copies, never commit from one: a copied worktree shares its
  git dir. Write long runs as slices, each with a done file.
- A failing son-corpus-wide.t fills prove's pipe: write to a file with `prove -v`.
- Clean /tmp/chalk-test-*: the disk fills in a day of probes.
