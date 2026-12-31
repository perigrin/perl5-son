# ABOUTME: IR node for accessing a class field by index and stash (package) name.
# ABOUTME: Used to represent reads of Perl 5.42 class fields in the Sea of Nodes graph.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::Access;

# field $field_index
# field $field_stash

class SoN::IR::Node::FieldAccess :isa(SoN::IR::Node::Access) { }

SoN::XS::overlay('SoN::IR::Node::FieldAccess');
