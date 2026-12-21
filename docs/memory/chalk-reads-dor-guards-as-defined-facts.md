---
name: chalk-reads-dor-guards-as-defined-facts
description: "Past `$x // return`, chalk knows $x defined from the If on Not(Defined($x)) itself (rx_ok, Regex.pm _rx_arm) -- no stamp, no Coerce/pi node; a foreach over `?:` of derefs reads its list once (memo), and its reads are kept from being hoisted ahead of the guard (through_lists)"
metadata:
  type: project
---

Self-hosting wire-check-a-value-in-its-callers-context-is-a-subs-value.t
(2026-12-21) needed chalk to see that an element read whole past
`my $ns = $g->{n} // return 0` is no autovivified array.

- **Owner's design answer:** "Defined isn't really something you can coerce
  to... the check is already happening in the //, which is effectively
  `If(Undefined(x))`." No new stamp, no identity Coerce (chalk's Analysis
  drops those anyway). Chalk reads the guard: `_rx_arm` records the Defined
  node as true on the arm that goes on, and `if_stmt`'s one-sided
  continuations carry `rx_ok` forward.
- **The foreach list is taken once** (#82 copy-on-flatten): Values.pm's alias
  read and Calls.pm's arg_alias share a `foreach-list:` memo, so a read past
  a call is of the same list, not the state there.
- **Hoisting:** `_through_ref` counts a list written out of reads through a
  reference as one, but only for reads_before's hoist (`through_lists`). In
  hash_reads_settled it made foreach-over-`?:` reads "waiting across a call"
  and refused three passing cases.

**Why:** a guard already on the wire is the fact; a second representation of
it is a second thing to keep in step.

**How to apply:** when chalk needs a fact a branch establishes, read it from
the branch (rx_ok) before asking B::SoN for a stamp. When widening
`_through_ref`, check both callers: the hoist and the waiting-read refusal.
