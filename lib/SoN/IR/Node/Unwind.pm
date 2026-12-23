# ABOUTME: CFG exceptional-exit node for a Chalk computation graph.
# ABOUTME: inputs[0] is the exception-args arrayref; control flows via control_in.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node;

class SoN::IR::Node::Unwind :isa(SoN::IR::Node) {
    method operation() { 'Unwind' }

    # THE BLOCK EVAL THAT LEXICALLY HOLDS THIS DIE in its graph (the same
    # eval_id is on that eval's Region), or undef: one not in an eval here
    # is caught by whichever eval is running when it fires.
    field $eval_id :reader = undef;

    method set_eval_id($id) {
        $eval_id = $id;
        return;
    }

    # THE FILE AND LINE OF ITS STATEMENT: perl's message names them when it
    # does not end in a newline ("MSG at FILE line N.").
    field $file :reader = undef;
    field $line :reader = undef;

    method set_site($f, $l) {
        ($file, $line) = ($f, $l);
        return;
    }

    # A RETHROW (design B1): the end of the way out of something that died
    # under a live `local` with no eval of its graph open -- its input the
    # Exc, its memory the last restore on that edge. The die goes on up.
    field $rethrow :reader = 0;

    method set_rethrow($v) {
        $rethrow = $v ? 1 : 0;
        return;
    }

    # A LEAVE, not a die: the sub's last statement is `last LABEL`, which
    # leaves the caller's block of that label (Test::More's skip). Each call
    # to the sub is followed by a Leave of the same kind and label.
    field $leave :reader = undef;
    field $label :reader = undef;

    method set_leave($kind, $l) {
        ($leave, $label) = ($kind, $l);
        return;
    }

    # The exception arguments (an arrayref). Control flows through the
    # control_in decoration (set via set_control_in), not through inputs.
    method value() { return $self->inputs->[0] }
}

SoN::XS::overlay('SoN::IR::Node::Unwind');
