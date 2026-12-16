---
name: Construction is a T1 concern
description: 2026-12-16 owner: K->new is a graph B::SoN builds from its MOP copy (NewObject, FieldInit); the Builder must not encode perl's construction semantics, and the loader must not invent facts
type: feedback
---
Owner (2026-12-16): "Builder capturing Perl's construction semantics was a level violation ...
object construction protocol is soundly a T1 concern." And: "B::SoN leverages a copy of
Chalk::MOP ... to build and emit the graph into the wire JSON."

**Why:** the Builder (T2 lowering) had its own `construct`/`construct_with` that re-implemented
param checks, defaults and ADJUST order. That is perl semantics living in the backend. The
loader (Chalk::IR::Analysis) had also guessed facts such as a field default's context.

**How to apply:** each class's `new` is a graph: SoN::MOP::ConstructGraph writes it from
construct_instance, FromOptree translates it, the placeholders become NewObject and FieldInit.
FieldInit's field_index is perl's fieldix over the whole :isa chain, like FieldAccess. A fact
chalk needs (FieldInit context -> `default_context`) is emitted by B::SoN, never inferred by
the loader. A death names the class that owns the field, as perl does.
