---
name: the-perl-half-is-deprecated
description: A rule of B::SoN is in C or in Perl, never both - the Perl copies of what C does are gone since 2026-12-31
type: feedback
---

perigrin, 2026-12-30: "The Perl version of B::SoN is deprecated."

**Why:** two copies of a rule cost double work, and only the C one runs.

**How to apply:** the Perl copies, `SON_PP=1` and the tests that compared the two are gone; each rule's
comment is over its C function. Most of the walker, FromOptree.pm, is still only in Perl. One C sub does
not do all of its work: `_step` hands an op it has no handler for to `_step_in_perl`. When a sub moves to
C, compare the wires of the build before with those of the build after, then delete the Perl at once.
