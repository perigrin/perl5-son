---
name: The graph is described by the MOP
description: B::SoN's output is a SoN graph described by the MOP; every container's metaclass FETCH/STORE gives a read or store its meaning; specials are Impl metaclasses B::SoN emits, not something chalk builds or links
type: feedback
---

B::SoN converts the op tree into a Sea of Nodes graph that *uses* the MOP
to describe it, and hands both off as one artifact to an interpreter or a
lowering target. Every container has a metaclass: the default for a plain
scalar, an Impl class for a special (`$$`, `$!`, `%SIG`, `%INC` -- most if
not all specials), the tie class when tied. A store node means "the
container's metaclass STORE"; a read means its FETCH. A special or a tie is
just a container metaclass swap, as built for `$$` and `$!`.

**Why:** owner, 2026-12-16, after Chalk::Impl was found running B::SoN as a
subprocess, caching wires and splicing JSON -- chalk doing B::SoN's half.
I then re-argued the design (runtime naming, linkers, layouts) instead of
applying the model already agreed: "you're re-litigating work we just
completed".

**How to apply:** when a variable behaves specially, ask which metaclass
the MOP gives its container and make B::SoN name it (its methods' bodies
come from chalk's runtime: see the-wire-defines-the-application.md). The consumer only lowers or runs FETCH/STORE. Never add a second
compile, a linker or a cache on the consumer's side; never re-open a
settled design in a discussion -- restate it and apply it.
