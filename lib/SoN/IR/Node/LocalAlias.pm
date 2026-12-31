# ABOUTME: A foreach pass aliasing a package scalar to its element for the pass: `\local $_ = \$a[$i]`.
# ABOUTME: Lets a callee read or write the topic by name; restored where the pass's block ends.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# field $alias_id
# field $name

class SoN::IR::Node::LocalAlias :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::LocalAlias');

1;
