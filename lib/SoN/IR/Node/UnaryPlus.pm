# ABOUTME: Unary plus (numeric coercion) operation node in the Chalk IR.
# ABOUTME: Unary data node wrapping the + operator in unary context.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::UnaryOp;

class SoN::IR::Node::UnaryPlus :isa(SoN::IR::Node::UnaryOp) { }

SoN::XS::overlay('SoN::IR::Node::UnaryPlus');
