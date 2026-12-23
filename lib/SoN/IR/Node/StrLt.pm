# ABOUTME: String less-than comparison node in the Chalk IR.
# ABOUTME: Binary data node wrapping the lt operator.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::BinOp;

class SoN::IR::Node::StrLt :isa(SoN::IR::Node::BinOp) {
    method operation() { 'StrLt' }
    method op_str()    { 'lt' }
}

SoN::XS::overlay('SoN::IR::Node::StrLt');
