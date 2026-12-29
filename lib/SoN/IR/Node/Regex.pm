# ABOUTME: Intermediate base class for regex operation nodes.
# ABOUTME: Groups RegexMatch and RegexSubst, carrying shared pattern and flags fields.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::Regex :isa(SoN::IR::Value) {
    field $pattern :param :reader = '';
    field $flags   :param :reader = '';
    # The bodies of its `(?{ ... })` blocks, in pattern order (a match only).
    field $code_bodies :param :reader = undef;

    method content_hash() {
        return join('|', $self->operation(), "pattern=$pattern", "flags=$flags",
            ( $self->stamp && $self->stamp->is('List') ? 'list' : () ),   # (its captures, not its truth)
            ( $code_bodies ? "code=" . join(',', @$code_bodies) : () ), $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::Regex');
