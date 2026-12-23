# ABOUTME: String greater-or-equal comparison node in the Chalk IR.
# ABOUTME: Binary data node wrapping the ge operator.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::BinOp;

class SoN::IR::Node::StrGe :isa(SoN::IR::Node::BinOp) {
    method operation() { 'StrGe' }
    method op_str()    { 'ge' }
}

SoN::XS::overlay('SoN::IR::Node::StrGe');
