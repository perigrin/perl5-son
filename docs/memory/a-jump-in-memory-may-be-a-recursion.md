---
name: a-jump-in-memory-may-be-a-recursion
description: the self-compile died at 13 GB for a wrong type that sent two methods round each other; and three tables that grew with the square of the program
type: project
---

Chalk's Flow over T2's own source (2026-12-30) was killed at 13.4 GB. It was not size: `$self` had been given
the type of a whole list (a method called through a reference, its object the first value of a list), and
two methods asked each other about it without end. perl had said "Deep recursion" in the log.
Its smaller witness was a wrong type: the method's parameters were `None`.

**How to look:** a timer (`$SIG{ALRM}`, `alarm 1`) that prints `caller`'s chain each time the process has
grown by 250 MB names the culprit in one run. Print what each table holds once a minute beside it.

Honest growth, 7.1 GB to 4.8:
- a set of places that is kept for good must be made at once: one more place at a time keeps every step
  (37 million entries), and adding one place looks it up by halves, not by a new sort;
- subs that run each other in a circle write the same places: one entry for the circle, not a copy each.

**A conversion that the program wrote is a copy.** `f("$x")` gives the sub a new text even where `$x` is text
already: a pass that drops conversions that "do nothing" handed over `$x` itself.
**Also:** a diagnostic run left behind held 6.6 GB and got the next one killed: `ps` first.
