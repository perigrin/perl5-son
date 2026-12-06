# A clean merge can undo a side's lowering

f8 merge, 2026-12-05. f8-a, f8-b and f8-c merged with textual conflicts
only in Ref (lvalue + anon: both kept) and MEMORY.md. The merge was still
wrong: f8-a made a map/grep over a lone hash a List ArrayLiteral of the
hash ("map { } %h read only its first key"); f8-b's chalk aliases a
hash's keys and values (HPairsAlias) only when the hash itself is the
input. Merged, `map { $_ *= 2 } %h` was refused, and five probes f8-b had
made SAME (trk0141 trk0142 trs073 trs074 trs080) went back to REFUSED.

Found by running each side's own tests on the merge (chalk's
llvm-a-map-over-a-hash-or-a-ternary-writes-through.t, 4 of 24), then by
running the probes in question with every producer x chalk pair: the
f8-a-p column was never better than f8-b-p, so the wrapper went (the
count was already keys and values, Multiply by 2).

How to apply: after a merge, run every test each side added or changed,
not only the conflicted files; when one fails, run its programs with
each side's producer under the merged chalk (and the reverse) to find
which side's change it is before choosing.

## The sweep found what each side's own probes did not

The chalk sweep of the merge (all 23430 rows, audit 8's as ttr*) found
six WRONG in older probes, none in audit 8's, each on one side alone:
f8-a lowered wantarray and a sub's value in its caller's context, f8-b
aliased a ?: container, and the older sets (tt, uu, xx, yy, zm) hold the
shapes they reached. ttc44 `@r ? @r : ()` (a list way made as one value),
uuc94 (the wire's `want: list` ignored for a guess from uses), uuc103 (one
call, two faces of a returned list, no `want`), zmi42 (scalar face of a ?:
of lists read as a count), yyc169 (`(@a, local $a[0]=9)` re-read after a
local, which puts a new scalar in the slot), xxk12 (SAME->WRONG: a ?: of
references taken for a list of aliases). Each fixed or refused by name; a
first refusal cost ttc13 ttn123 ttre13, so it was narrowed and those
re-run. A side that lowers what was refused must sweep every gated set,
not its own class's probes; and a sweep must not read a tree mid-edit
(stop it, fix, re-run the chunks the fix can reach).
