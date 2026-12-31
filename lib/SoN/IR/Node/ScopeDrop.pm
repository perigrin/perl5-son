# ABOUTME: Where a variable's scope, or a temporary's statement, ends: its value is given up here,
# ABOUTME: and what perl runs then (a DESTROY, a file's close) runs. A memory version.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# field $drop_id
# Made by a sub's last statement: given up as its caller's statement ends.
# field $handed_on

class SoN::IR::Node::ScopeDrop :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::ScopeDrop');

1;
