---
name: the-perl-half-is-deprecated
description: Where B::SoN has a rule in C and in Perl, the C is the one that counts; the Perl copy is deprecated
type: feedback
---

perigrin, 2026-12-30: "The Perl version of B::SoN is deprecated."

**Why:** two copies of a rule cost double work, and only the C one runs.

**How to apply:** where the C and its Perl twin (`SON_PP=1`) differ, ask whether the C is right, and
do not chase the Perl. Most of the walker, FromOptree.pm, has no C twin yet: there the Perl is still
all there is. The tests that compare the two (t/xs-*.t) are still run.
