# ABOUTME: Compound assignment node in the Chalk IR.
# ABOUTME: Carries the operator (+=, -=, .=, etc.) for the combined read-modify-write.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# field $op

class SoN::IR::Node::CompoundAssign :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::CompoundAssign');
