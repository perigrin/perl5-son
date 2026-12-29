---
name: a-parity-test-needs-several-seeds
description: one lucky seed hid two C/Perl mismatches; removing a node field shifted the random graphs and showed them
type: feedback
---
t/xs-the-types-are-as-perls.t and t/xs-the-wire-is-as-perls.t make random graphs
and compare the C with the Perl. With one seed each they passed over two old bugs:
the plain form of an undef-or-list type, and the marks (wire, place, state) a node
kept from the graph before, since a son_id lives as long as the process.

**How to apply:** SON_SEED=N picks the graphs; sweep forty when a rule moves. The
`unknown:` progress count can differ where graphs share nodes: bookkeeping only.
