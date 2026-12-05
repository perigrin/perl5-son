# An LVALUE reference: `\substr(...)`, `\(substr(...) = ...)`

Branch f8-a (producer) / f8-a-c (chalk), 2026-12-05. Audit 8, R18 (trb812).
Wire and runtime change approved by the user.

perl: `substr` in an lvalue context returns a PVLV of type `x` that names
a string variable, an offset and a length. A reference to it is an LVALUE
reference: `ref` gives `LVALUE`. Reading `$$r` gives that substring of the
variable as it is when read. Assigning `$$r = V` replaces the substring in
the variable, and the length becomes V's length.
`\(substr($x, 0, 1) = "z")` stores first and then references the same PVLV.

## Wire

**`Ref` gains a field `lvalue: "substr"`.** Its one input is a 3-input
builtin `substr` Call `[target, offset, length]` (length a Constant undef
when it was not given), read at the version after any store. The target
is the variable itself: its read node (`PadAccess`/`EntryDef`/`CellRead`),
and the producer's `_address_taken` pass keeps such a `my` in memory, as it
does for `\$x`. No new node kind is added. A reader that does not know the
field sees a `Ref` of a value. That is what the producer emitted before for
`\substr(...)`, so the wire version stays 2.

**Verifier (SoN::Verify V16, `lvalue-ref`)**: a `Ref` with `lvalue` has
exactly one input, a builtin `substr` Call with 3 inputs. The Call's first
input is a scalar variable read: `PadAccess`, `EntryDef` or `CellRead`, with
sigil `$`.

## Runtime (chalk)

An LVALUE reference is a scalar reference (tag 9) to a fresh cell. The cell
is listed in `@t2_lvalues`, a table keyed by its address, as blessings
are. The entry is `[\target, offset, length]`.

- `t2_basetype`: a tag-9 cell in the table answers `LVALUE`. `ref`, `reftype`
  and stringification follow from that.
- `t2_sderef` (`$$r` read): a cell in the table reads the substring of the
  target now. A length of undef means to the end of the string.
- `t2_sderef_cell` (a write, or any use of the cell itself): stops with a
  run-time refusal named "a write through an LVALUE reference". A write is
  left unlowered: no probe writes through one, and no path may read the
  stale snapshot.

Everything else chalk does with a tag-9 value works unchanged: truth,
equality by address, and passing it around.
