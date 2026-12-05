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

## A write through it (round 3)

`$$r = V` does what perl's `sv_setsv` on the PVLV does: the variable is
replaced by `substr($var, offset, length, V)`, with offset and length taken
from the entry when the write happens. Afterwards the entry's length is V's
length, because perl's PVLV then names the replacement. A later read gives
V itself while the variable keeps that shape. A write that falls outside
the string stops at run time, as a 4-argument substr outside the string
does. `t2_sstore` makes the change; `t2_sderef_cell` still stops for any
other use of the cell itself (`\$$r`, an alias), naming it.

## A `my` scalar chalk keeps in a register (round 3)

The variable of an LVALUE reference must be a place. The producer's
`_address_taken` pass already marks a `my` scalar that a mutating substr
names (`\substr` included), so every read of it is a memory read at its
version. Three more cases follow from that:

- **A captured `my`.** The substr's input is the variable's `MakeCell`,
  and that is accepted as the variable (V16 too). Chalk takes the cell
  itself.
- **A `my` made anew each pass.** The Ref carries `fresh_each_pass`, as
  `\$x`'s does, so chalk gives each pass's reference that pass's own cell
  (`fresh_var` reads the variable through `Ref::lvalue_variable`). Missing
  this, every reference named the last pass's variable.
- **The heap rule.** Chalk keeps a referenced `my` on the heap so a
  reference that outlives the call stays valid, and an LVALUE reference
  counts as referencing its variable.

# A hash flattened beside a store of a key that may be new (R9, tra158)

perl's list holds the hash's key and value scalars as they were when the
hash was pushed. A later item that stores into a value is seen through
that alias. A key the later item adds is not in the list. A whole-hash
read after the store would show that new key, so the producer could not
lower the case where a new key might be added, and refused it.

**Slice gains `kind: "kvhash"`.** Its inputs are the keys, then the hash,
as for `kind: "hash"`. It yields each key followed by the hash's value at
that key, or undef where the key no longer exists. This is perl's
`%h{...}`. For a hash flattened beside a later item whose only effects are
stores (including stores of new keys), the producer emits
`Slice(kvhash, [keys(h) at the memory where the hash was pushed, h at the
memory after the later items])`. The keys are the ones the list holds, in
its order, and the values are read where the list is used. A delete, a
clear or a call nothing can be said of is still refused, because there the
list holds a scalar the hash no longer holds. The deparser spells the
slice `%h{...}`. The wire version stays 2: a reader that does not know the
kind refuses it by name (chalk's "a slice of kind ...").
