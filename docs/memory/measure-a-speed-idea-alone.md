---
name: measure-a-speed-idea-alone
description: Four speed fixes for Flow, measured one at a time - two of the four promising ideas did nothing or harm; count work, not time, in the tests
type: feedback
---

Flow over Chalk::IR::Loader's own source (79,870 values), 2026-12-31, all with the same types:

| Change | Time |
|---|---|
| before | 102 s |
| an index of the writes by place (believed to be half of the time) | 99-102 s |
| and only what is new is handed on; a program-wide fact wakes its readers | 97 s |
| and a call's list made once for all subs; a copy takes only what grew | 85 s |
| and one item for all who read `$_` | 83 s |
| run the earliest item in program order first | 378 s |
| ... in sweeps, or sub by sub | 120 s, 123-131 s |
| work a question out at once, as it is asked | 85 s |

**Why:** a stack sampler says which rule is on the stack, not what would go away. A rule that
walks far is cheap if it asks for little on the way.
**How to apply:** one change, one timing, one comparison of every type. In tests count calls of the
method (t/bootstrap/flow/does-no-work-twice.t), at two sizes, and see the count fail on the old code:
three of my first four programs did not. An order that puts the last item first shows repeated work.

An experiment may be what is wrong: the sub-by-sub order gave three other types because its own queue
lost items, and two explanations of mine were wrong before a printout of the leftovers showed it.
