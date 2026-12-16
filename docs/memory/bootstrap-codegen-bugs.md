---
name: Bootstrap Perl-to-Perl codegen bugs
description: 2026-12-16 regenerating the MOP goldens showed the bootstrap codegen rewrites postfix for, quotes a bare defined, turns $i++ into $i += 1 and repeats my $k; lib code was written in plain forms to avoid them
type: project
---
Regenerating t/fixtures/codegen-goldens for Chalk::MOP::Class showed the bootstrap Perl->Perl
codegen:
- turns a postfix `for` into `while`;
- turns `grep { defined }` into `grep { 'defined' }` (a wrong answer);
- turns `$i++` used as an argument into `$i += 1` (a wrong answer: the value changes);
- emits an extra `my $k`.

**Why:** the goldens are faithful only for code that avoids these forms.

**How to apply:** owner (2026-12-16): the bootstrap Perl target was on no compile path, so it
was deleted with its goldens, scripts and the codegen-harness built on it (chalk baba38524).
Nothing to work around now. The lesson stands: check a regenerated golden by reading it, not
by its passing.
