---
name: an-eval-writes-the-error-variable
description: entertry is a store into $@ (ModSets, in C and in Perl): `$@ || 1, f()` where f evals reads it again
type: project
---
perl pushes the scalar, not its value, so a later eval in the same list changes what
is printed. Any op that writes a variable it does not name belongs in ModSets'
`_stores` AND in son_modsets.c's son_stores_of.
