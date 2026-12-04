---
name: the-seventh-final-audit-s-chalk-classes-lowered-or-refused
description: "Audit 7's V2 V7 V8, tj70 and tf56 (branch f7-c): V2 and tj70 were producer bugs though the report said chalk; V2 lowered (undef of a capture is a CellWrite) and its map shape refused; V8 lowered (one code value per sub); V7 pinned, refused in an eval as U18's are; tf56 refused by name when the dying value is made past its branch"
metadata:
  type: project
---

Branch f7-c, 2026-12-04, from producer c50ff41f / chalk 0281d9e7.

- **V2 (21) was the producer's.** `undef $x` names its slot from the kid's
  targ and built `Assign [PadAccess $x, undef]` -- in a closure, a slot of a
  pad it does not own. `$x = undef` goes through the capture lookup and is a
  `CellWrite [CellParam, undef]`. The undef arm now asks
  `$ctx->{cell_params}{t} // $ctx->{cells}{t}` first. 20 SAME. The 21st
  (tn60, `map { undef $x; $_ } $x`) is a different hole: map/grep list a
  plain `my` scalar as its value, so a block store is not seen through `$_`
  (`map { $x = 5; $_ } $x` too). Refused by name, as foreach already was
  (`_map_block_writes_its_scalar`); a slot a reference or a sub reaches is
  a place already and stays lowered.
- **V8 (10), chalk.** Each `can()` and each `\&f` made a new code value
  (`t2_code_new`). `t2_code_named(wrapper)` keeps one per sub, keyed by its
  `_w` address (the stash's entry), and both hand it back. `\&f` from a sub
  called twice was wrong too (`g() == g()`), unprobed.
- **V7 (9).** Not the kind check: the slice was never made. It floated
  (unpinned, unread) and fell out of the eval -- or out of the program, so
  `my @c = @$h[0]; print "lived"` printed for perl's die, unprobed. B::SoN's
  `_may_die_through_ref` takes Slice (container = its last input before
  memory; `_op_derefs` knows aslice/hslice read, not OPf_MOD); chalk makes
  a pinned Slice as a statement. In an eval it is refused ("an eval whose
  body returns"), exactly as U18's pinned reads in an eval already are --
  a pinned read whose die is a T2 stop gives the eval no way out.
- **tj70 was the producer's.** `my %inv = reverse %h` was bound to the
  reverse Call (the `$YIELDS_LIST` shortcut, right for an array), so
  `$inv{k}` was a hash element of a List; the deparser's round trip was
  wrong too. A hash target takes the HashLiteral, as `my %x = f()` does.
- **tf56, chalk.** close_eval copied the dying node's body memo to the
  catch's way; for a deref that value (its pairs) is made past the dying
  branch. exc_block notes the block count before its exc block; a memo
  value made in an earlier block is copied, one made past it is
  `died_here` and refused by name where read. The first rule ("not a
  Call") broke division by zero in an eval; "has a reader" broke
  `eval { $$r }` -- the line is where the value is made, not its op.
- Sweep of every gated probe: no SAME became anything else; six LOUD
  (fab69 reh06 vvd38 vvj130 xxg09 yyc43) became SAME, BASELINE updated.

**Lessons:**
- **"Side: chalk" from one wrong wire is a guess.** Diff the wire of the
  wrong program against its right neighbour (`undef $x` vs `$x = undef`):
  the two shapes differed in the producer, and the fix was there.
- **A handler that names a slot by targ must ask what the slot is.** The
  capture lookup lives in the padsv arm; every op that pops the padsv and
  rebuilds the target from `->targ` (undef, TARGMY) bypasses it.
- **A shortcut keyed on the source forgets the target.** "a list builtin
  is already the aggregate" holds for `@`, not `%`.
