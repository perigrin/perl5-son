# Wire: `Lvalue` -- a magic lvalue as a foreach, map or grep item (2026-12-06, f8-alias)

Audit 8 trb804 (`$_ .= "!" for (substr($x, 0, 1) = "z")`, perl `|z! ...`) and
audit 3 N11: perl's alias of a `substr` or `$#a` item is a PVLV. A read through
it is the substring (or last index) as it is now; a write splices the string
(or sets the array's length). The wire had no place for it, so B::SoN refused
every such item by name.

## The change (one node, rule V17; wire version stays 2, as V16 did)

**Lvalue** (an Access, `place` set, no `mem_in`), field `kind`:

- `substr`, inputs `[variable, offset, length]`: the variable is a scalar
  variable's place (PadAccess/EntryDef/CellRead/MakeCell, sigil `$`, past a
  Coerce); offset and length are values (length `Constant undef` when open).
  After `substr(...) = V` the length is `Length[V]` (perl's PVLV then names
  the replacement), for a constant offset >= 0 and a constant length.
- `arylen`, input `[array]`: the array's place (`my`, `our`, `$#$r`).

Each item is its own PVLV (the content hash includes the item op's address).
An old reader refuses the unknown op by name.

V17 (`lvalue-place`): place set, no mem_in, and the shapes above. V6 counts an
Lvalue's first input as a place use, not a read.

## Chalk

The alias Slot is an Elv of kind 2 (`t2_lv_alias`: [sref, off, len], read by
`t2_lvread`, stored by `t2_lvwrite`, perl's magic_setsubstr) or kind 3
(`t2_arylen_alias`: read AvFILL, store av_fill). It is made once per Lvalue
node (memoized), so a store's moved length and offset survive a rebuilt alias
list; `$_` is held as the raw alias (topic_alias) when the program reads `$_`;
a `my` iterator over such an item is its element (address-taken).

## Still refused by name

- substr of other than a scalar variable (`substr($a[0], ...)`): the target
  has no place.
- an assigned substr with an offset or length the walk cannot read, or a
  negative offset.
- `$#a` of a `my` array assigned whole inside the loop (SSA rebinds it).
- `$#a = N` as an item; substr/`$#a` handed to a sub that may store `$_[N]`.
- a 4-argument substr is a value (perl's is no lvalue): lowered as one.
- chalk: a reference to such an alias stops at run time; the deparser has no
  rule for `Lvalue`.
