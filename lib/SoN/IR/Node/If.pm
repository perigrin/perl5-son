# ABOUTME: CFG conditional branch node for a Chalk computation graph.
# ABOUTME: Takes control and condition inputs; produces two Proj outputs (true/false).
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node;

# Post-construct merge point. The IfStatement action constructs a
# Region that joins this If's two Proj outputs; storing a reference
# here lets Block's control-chain fixup advance past the If without
# rediscovering the structure from annotations.
# field $region

# CFG nodes carry their control input in inputs[0] (convention),
# not in the base $control_in field. Override the reader so a
# walker that calls $node->control_in() gets a consistent answer
# regardless of whether the node is a CFG control-flow node or a
# statement-position data node. Without this override, the base
# reader would return the unset $control_in field (undef) even
# though the CFG control input is live at inputs[0].
# method control_in

# Late-binding setter for the post-construct Region. Called by
# the IfStatement / ElsifChain action right after the Region is
# built. Also installs the back-pointer Region.head → this If
# so the scheduler can jump past the Region in the effect chain.
# method set_region

# Late-binding setter for the forward control input. Mutates
# inputs[0] (the convention for CFG nodes) while maintaining the
# bidirectional use-def edge. Called by Block's control-chain
# fixup pass when the parsing-time control assigned at If
# construction needs to be replaced with the actual chain
# predecessor at statement-list position.
# method set_control_in

class SoN::IR::Node::If :isa(SoN::IR::Node) { }

SoN::XS::overlay('SoN::IR::Node::If');
