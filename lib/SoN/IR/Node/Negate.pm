# ABOUTME: Arithmetic negation operation node in the Chalk IR.
# ABOUTME: Unary data node producing the numeric negation of its operand.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::UnaryOp;

# Under `use integer`: the operands are read as IVs, the result wraps.
# field $integer

class SoN::IR::Node::Negate :isa(SoN::IR::Node::UnaryOp) { }

SoN::XS::overlay('SoN::IR::Node::Negate');
