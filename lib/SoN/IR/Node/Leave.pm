# ABOUTME: The way out of a block that a call takes when the callee leaves it (`last LABEL` in a
# ABOUTME: sub, Test::More's skip): a control node after the call, its edge to the block's end.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node;

# The callee's own way out is an Unwind marked with the same kind and label.
class SoN::IR::Node::Leave :isa(SoN::IR::Node) {
    field $kind  :param :reader;   # last
    field $label :param :reader;

    method operation() { 'Leave' }
}

SoN::XS::overlay('SoN::IR::Node::Leave');

1;
