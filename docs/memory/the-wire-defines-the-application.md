---
name: The wire defines the application
description: One wire per program names each container's metaclass; Chalk::Impl::* is chalk's runtime, compiled once at chalk build, DCE'd to what the graph names; inlining Impl graphs is a later chalk pass, never B::SoN's
type: feedback
---

The program's wire is the whole application. It names each container's
metaclass by bare name (`ENV`, `SIG`, ...); chalk binds that to
`Chalk::Impl::<name>`. The Impl classes are chalk's runtime (like libperl's
magic vtables): compiled once when chalk is built, not read, compiled or
linked per program. Impl classes the graph does not name are dead code and
are dropped, as the reachable-runtime pruning already does. Later a chalk
optimisation pass may rewrite the graph to inline an Impl class's graph --
a chalk thing, not a B::SoN thing.

**Why:** owner, 2026-12-16: "Chalk::Impl shouldn't read the wire ... the
wire should define the application"; chose option (a), the ahead-of-time
runtime, over B::SoN emitting the Impl graphs, then: "obviously we'd DCE
any Impl that isn't actually needed by the graph". This replaces "B::SoN
emits them (with its methods' graphs)" in the-graph-is-described-by-the-mop.md.

**How to apply:** never give Chalk::Impl (or any chalk code) a second
B::SoN run, a wire cache or a linker. B::SoN only names metaclasses; the
Impl bodies come from chalk's build. Task: delete Impl::wire(), its cache
and link_json/link_wire when the runtime build lands.
