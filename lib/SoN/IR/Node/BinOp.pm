# ABOUTME: Intermediate base class for binary operation IR nodes.
# ABOUTME: Provides left(), right(), and abstract op_str() accessors.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# field $left
# field $right
# Under `use integer`: the operands are read as IVs, the result wraps.
# field $integer

class SoN::IR::Node::BinOp :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::BinOp');
