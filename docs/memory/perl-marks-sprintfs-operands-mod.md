---
name: perl-marks-sprintfs-operands-mod
description: sprintf and printf only read, though each operand has OPf_MOD: padav, padhv, rv2av and the rest must ask _op_formatted
type: project
---
A handler that takes OPf_MOD for "stored through" gives the operand as a place with
no memory version, read whenever its user runs. `_op_formatted($op)` says the op is
only read. Each new aggregate handler needs it.
