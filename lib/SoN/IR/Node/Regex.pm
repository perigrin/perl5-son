# ABOUTME: Intermediate base class for regex operation nodes.
# ABOUTME: Groups RegexMatch and RegexSubst, carrying shared pattern and flags fields.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# field $pattern
# field $flags
# The bodies of its `(?{ ... })` blocks, in pattern order (a match only).
# field $code_bodies

class SoN::IR::Node::Regex :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::Regex');
