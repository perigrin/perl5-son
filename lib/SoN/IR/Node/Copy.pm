# ABOUTME: A new scalar holding its input's value, read where the input was read.
# ABOUTME: What a post-increment or post-decrement hands an aliasing consumer (perl's TARG copy).
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# `g($x--, c())`: perl's pp_postdec copies the old value into its TARG, so g
# gets 1 however c stores $x. The old value on the wire is the read the
# store's arithmetic takes, which a consumer that aliases its list passes as
# the variable. A Copy is no place: a consumer that aliases makes a new cell
# of it. Design: docs/research/2026-12-05-wire-copy-node.md.
class SoN::IR::Node::Copy :isa(SoN::IR::Value) {
    method operation() { 'Copy' }
}

SoN::XS::overlay('SoN::IR::Node::Copy');
