# ABOUTME: CFG projection node for a Chalk computation graph.
# ABOUTME: Selects one control output (by index) from a multi-output node such as If.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node;

# field $index

class SoN::IR::Node::Proj :isa(SoN::IR::Node) { }

SoN::XS::overlay('SoN::IR::Node::Proj');
