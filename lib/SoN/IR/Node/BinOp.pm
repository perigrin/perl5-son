# ABOUTME: Intermediate base class for binary operation IR nodes.
# ABOUTME: Provides left(), right(), and abstract op_str() accessors.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::BinOp :isa(SoN::IR::Value) {
    field $left  :param :reader = undef;
    field $right :param :reader = undef;
    # Under `use integer`: the operands are read as IVs, the result wraps.
    field $integer :param :reader = undef;

    method content_hash() { return $integer ? $self->SUPER::content_hash() . '|integer' : $self->SUPER::content_hash() }

    ADJUST {
        $left  //= $self->inputs()->[0];
        $right //= $self->inputs()->[1];
    }

    method op_str() {
        die "Subclass must implement op_str()";
    }
}

SoN::XS::overlay('SoN::IR::Node::BinOp');
