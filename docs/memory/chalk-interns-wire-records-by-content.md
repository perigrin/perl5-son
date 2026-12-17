---
name: chalk-interns-wire-records-by-content
description: Chalk's loader hash-conses wire nodes by content (op, inputs, mem_in); records that differ only by pin or mem_out were merged until chalk f42616967
metadata:
  type: project
---

Chalk's loader builds every non-CFG wire record through NodeFactory::make,
which interns by content: op, inputs and mem_in, not control_in or mem_out.
B::SoN read `$n->{inputs}` three times at one version in WireInvariant::check,
twice plain and once pinned as a version of its own. The pinned one became a
plain one: no version, and T2 refused the read resting on it with "a statement
Subscript that versions memory T2 does not order reads by". The wire itself
was valid. The failure moved with blank lines in the file, which looked like
nondeterminism but was not.

**Why:** a chalk refusal that names a node property the wire does have
(mem_out, a pin) can be the loader merging two records, not a producer bug.

**How to apply:** compare records by transitive content, not wire id. Walk
inputs and mem_in recursively, keep CFG nodes and Phis by id, and look for a
group that mixes mem_out or pinned records with plain ones (the script is
/tmp/fl/fg/dupmo2.pl in the session that found it). Chalk now gives such a
record its own node (`%placed` in Serialize/JSON.pm's _deserialize_graph).
