---
name: an-answer-key-must-not-call-the-port
description: A Perl sub kept as the C port's answer key calls its helpers by name, and those are the C ones - a wrong helper is then on both sides and the test passes
metadata:
  type: feedback
---

Seven deliberate breakages of son_lists.c passed a test that spelled their very
shapes: the kept Perl rule called `_sv_may_be_stored`, which was the C.
t/lib/InPerl.pm puts the whole group back to Perl while the key answers.

**Why:** the C and its key agreed because they were the same code.

**How to apply:** put every ported helper of the group in InPerl's list. A
mutation runner must also delete the object file before `make`: with a test
under a second, the changed source has the old object's timestamp and is not
built, and the mutant "passes".
