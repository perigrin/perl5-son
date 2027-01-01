---
name: an-exemptions-reason-is-a-claim
description: The cause written beside a known difference was wrong three times and hid a silent wrong answer; reduce the program before writing it
type: feedback
---

Chalk's corpus lists named "use parent over more than one level" as the cause for three
programs (299, 316, 335). The cause was a class with two parents in one `use parent`, and
beside it `use mro 'c3'` was ignored without a word.

**Why:** a listed difference is not looked at again. The written cause was a guess.
**How to apply:** before a program joins a list of known differences, cut it down to the
few lines that fail, and write what those show. Try the same feature in a program that runs
to its end: a stop beside it may hide a wrong answer.

The fix itself stopped T2 compiling itself, though all its tests passed: the new code was
the first in T2's source with a shape that T2 got wrong. So lower T2's own source after the
last edit, and run the self-compile first.
