---
name: chalks-hash-alias-is-the-entry
description: "f8-b audit 8: chalk's alias of a hash value (t2_elv: the hash and a key, looked up where read) is not perl's SV -- after a delete perl's alias keeps the value, chalk's reads undef; a foreach/map/grep over a hash's values whose body may delete is refused by name (_body_may_delete); printf's element operands are OPpLVAL_DEFER, read as they are when printf runs"
metadata:
  type: feedback
---

`for my $e (values %x) { delete $x{k}; print $e }` printed undef for perl's
1 -- a silent wrong answer since before audit 8. Chalk's element alias
(`t2_elv`, made by t2_hslice_alias) is (container, key): the entry, not the
SV. Lowering it needs hash values held in cells that outlive their entry:
a runtime change, not taken. Refused by name instead: an item that is a
hash's values (`values`, the hash, an hslice/kvhslice) where the body may
delete -- a delete op, a peeped one (multideref OPpMULTIDEREF_DELETE), or a
call where the program deletes anywhere or runs code the walk cannot see.
Probes trt001-trt005.

**Why:** ModSets' subtree_effects does not report a delete as an effect on
the hash (no entry for multideref-delete, none for a call into a deleting
sub), so the effect-based refusals let it through. Look at the ops.

**R6 (tra368, trs148):** printf and sprintf flag their operands OPf_MOD
(and OPpLVAL_DEFER), so `_note_alias_operand` noted no element there and
`_refuse_unread_sv` refused. Noted now; and the reread is not guarded by
"existed where pushed": a deferred element is read as it is when printf
runs (`printf("%s", $x[5], c())` with c making $x[5] is c's value).

**How to apply:** a `my` cache at class scope in FromOptree.pm "will not
stay shared" (the class block): use `our`, keyed by the program
(`${ B::main_root() }`).
