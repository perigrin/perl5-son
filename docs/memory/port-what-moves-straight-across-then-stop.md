---
name: port-what-moves-straight-across-then-stop
description: The owner dropped "under 100 times perl's parse" as the producer's speed target - finish the straight conversions to C, then stop before any redesign
metadata:
  type: project
---

The owner, 2026-12-23: "I'm re-considering my rule about 100s ... since what we
are doing is more akin to evaluating the code than simply parsing it. Let's get
all the reasonable conversion moved over but pause before we do any major
rearchitecting".

So: subs that move to C as they stand are moved. The peephole hook (a sub's
graph built as perl compiles it), and anything else that changes the design,
waits for the owner's word. Still report the ratio to perl's own parse.

Measured that day, CPU: chalk's whole lib 32.5s -> 30.0s with the list rules in
C; one test with the 190 files it loads, 77s all in Perl, 26s now.
An ordinary chalk test is NOT faster: it compiles a tiny program, and of the
producer's 0.26s, 0.21s is loading B::SoN.
