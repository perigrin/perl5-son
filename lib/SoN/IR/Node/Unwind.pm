# ABOUTME: CFG exceptional-exit node for a Chalk computation graph.
# ABOUTME: inputs[0] is the exception-args arrayref; control flows via control_in.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node;

# THE BLOCK EVAL THAT LEXICALLY HOLDS THIS DIE in its graph (the same
# eval_id is on that eval's Region), or undef: one not in an eval here
# is caught by whichever eval is running when it fires.
# field $eval_id

# THE FILE AND LINE OF ITS STATEMENT: perl's message names them when it
# does not end in a newline ("MSG at FILE line N.").
# field $file
# field $line

# A RETHROW (design B1): the end of the way out of something that died
# under a live `local` with no eval of its graph open -- its input the
# Exc, its memory the last restore on that edge. The die goes on up.
# field $rethrow

# A LEAVE, not a die: the sub's last statement is `last LABEL`, which
# leaves the caller's block of that label (Test::More's skip). Each call
# to the sub is followed by a Leave of the same kind and label.
# field $leave
# field $label

class SoN::IR::Node::Unwind :isa(SoN::IR::Node) { }

SoN::XS::overlay('SoN::IR::Node::Unwind');
