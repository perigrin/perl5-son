# ABOUTME: Numeric three-way comparison node in the Chalk IR.
# ABOUTME: Binary data node wrapping the <=> operator.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::BinOp;

class SoN::IR::Node::NumCmp :isa(SoN::IR::Node::BinOp) {
    method operation() { 'NumCmp' }
    method op_str()    { '<=>' }
}

SoN::XS::overlay('SoN::IR::Node::NumCmp');
