# ABOUTME: Logical AND operation node in the Chalk IR.
# ABOUTME: Binary data node wrapping the && operator.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::BinOp;

class SoN::IR::Node::And :isa(SoN::IR::Node::BinOp) {
    method operation() { 'And' }
    method op_str()    { '&&' }
}

SoN::XS::overlay('SoN::IR::Node::And');
