# ABOUTME: String concatenation operation node in the Chalk IR.
# ABOUTME: Binary data node wrapping the . operator.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::BinOp;

class SoN::IR::Node::Concat :isa(SoN::IR::Node::BinOp) {
    method operation() { 'Concat' }
    method op_str()    { '.' }
}

SoN::XS::overlay('SoN::IR::Node::Concat');
