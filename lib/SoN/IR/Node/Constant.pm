# ABOUTME: IR node representing a constant value in the Chalk Sea of Nodes graph.
# ABOUTME: Holds a typed literal (string, integer, etc.) with a stable content_hash.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# field $value
# field $const_type
# A qr// literal's modifiers (`ix`, and a charset when not perl's default).
# field $flags

class SoN::IR::Node::Constant :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::Constant');
