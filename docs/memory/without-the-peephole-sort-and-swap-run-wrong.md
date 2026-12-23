---
name: without-the-peephole-sort-and-swap-run-wrong
description: suppress_peep is not only an optimization switch; code run while the program compiles needs two of rpeep's steps
type: project
---
B::SoN compiles the program with PL_rpeepp replaced, and BEGIN blocks and used
modules' files RUN from those ops. On 5.44 two things rpeep does are needed:

- OP_SORT: it takes the ex-op over a sort's block out of the outer op_next
  chain, then stores the block's start in that ex-op's op_next. Without it
  pp_sort runs the sort from inside its own comparison: a segfault.
- OP_AASSIGN: it sets OPpASSIGN_COMMON_*. Without it `($x, $y) = ($y, $x)`
  gives `2 2`, silently.

**Why:** a snapshot of a module's values was taken after that wrong run.
**How to apply:** FieldInfo.xs does the first in son_needed_peep and the second
in son_aassign, from a copy of the op: OPpASSIGN_COMMON_AGG is 0x10, the bit
the walk reads as OPpTARGET_MY. A new "peep is only an optimization" claim is
checked by running the same code with it on and off.
