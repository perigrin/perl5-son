---
name: a-threaded-store-is-not-a-made-store
description: "Last audit of the memory-model goal 2026-12-11 (read-only), heads d7071645 / 4756d644e: clauses (1)-(5) met; the verifier proves memory edges, not that a store was made or made to the right place; three walkers dispatch 20 op names each, a minority cause; aliases as copies and the op x storage matrix are the larger ones"
metadata:
  type: project
---

Last audit of the memory-model goal (2026-12-11;
docs/research/2026-12-11-memory-model-fable-final-audit.md). Producer
d7071645, chalk 4756d644e. No code changed.

- All five clauses met. The 59 W1-W10 probes: 52 SAME, 7 REFUSED.
- The verifier caught 6 of 6 wires with one write cut out of the chain, and
  0 of the wrong wires of audits 6-15: those are stores never made, or made
  to the wrong place. `_place` threads a store that is made; only the guard
  in `_translate_op` ("stores and its handler made no store") checks that
  one is, and only for `_step_op`.
- Of the 13 classes in audits 11-15: 6 are aliases kept as copies with
  write-back hooks (foreach, map, grep, sort), 5 are an in-place op meeting
  a storage kind its handler did not think of, 2-3 are walker drift.
- Three walkers (`_translate_from`, `_walk_loop_body`, `_walk_branch`)
  dispatch 20 op names each. Merge one op at a time into a shared handler,
  as audit 15 did for s///; never in one go.
- 73 probes not aimed at a known weak spot: 0 WRONG. The steady ~12% is
  what aimed probes find.

**How to apply:** when a fix is "the handler now stores X", ask which table
says the op writes X and who else reads that table (pre-scan, alias hook,
the other walkers). If the answer is "nobody", the neighbour is still wrong.
