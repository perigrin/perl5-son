---
name: a-method-cache-entry-is-not-a-classs-method
description: `->can` / any method lookup at compile time caches an inherited CV in the subclass stash (GvCVGEN set); B::SoN's class walk must skip it or the wire lists a method with no graph
metadata:
  type: project
---
Perl caches an inherited method in the SUBCLASS's stash when it is looked up
(`S1->can('x')`, any `$obj->x` run at BEGIN): a glob whose GvCVGEN is non-zero,
holding the parent's CV. B::SoN's class walk read it as the subclass's own
method, so {classes}{S1}{methods}{x} named `S1::x` -- a sub with no graph, and
chalk refused "S1::x has no Return".

**Why:** ModSets::closed_method (closed `$self` dispatch, 83745b03) calls
`$class->can($name)` during translation; the ratchet lost three files
(`$self->inputs` in Chalk::IR::Node::Concat, a :reader of Chalk::IR::Node).

**How to apply:** any walk of a stash that lists a package's own subs skips
`$gv->CVGEN`. Producer code that looks a method up at compile time pollutes the
stash it asks about; a walk must not trust a glob's presence. Re-run the
ratchet on the TAP_SAME baseline after any change to method dispatch or class
records -- neighbour tests and gates did not catch this.
