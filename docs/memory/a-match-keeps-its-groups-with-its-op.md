---
name: a-match-keeps-its-groups-with-its-op
description: a recursive call, a callback or a DESTROY that runs the same match again changes $1 for its caller; how B::SoN and T2 carry that
type: project
---
perl keeps `$1`, `$&` and the rest in one place per match op, whatever the call
depth. A nested run that matches overwrites them for the caller too; one that
fails leaves them. `$1 . f() . $1` reads both after the call: the operand pushed
is the variable itself. An ordinary method that walks its children does this.

B::SoN: ModSets::runs_again says whether a call or a DESTROY may come back to the
sub; then its matches are pinned, count as writes (an `&&` arm with one needs an
If), and a RegexCapture read after such a call names the memory it reads.
T2 keeps the last result that matched, and its subject, in two scalars per match.

A s///e's replacement hangs off pmreplroot: _subtree_ops does not walk it.

**How to apply:** a rule that pins or orders a node must be told to every "does
this arm need control flow" scan (_arm_advances_control_from), or two nodes hang
off one control. Test it on `A && MATCH` and `?:`, not on straight lines alone.
