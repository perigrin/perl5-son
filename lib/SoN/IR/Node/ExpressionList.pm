# ABOUTME: First-class IR node for comma-separated expression lists.
# ABOUTME: Represents the parameter list of a call or any other list context.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::ExpressionList :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::ExpressionList');
