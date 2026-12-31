# ABOUTME: FieldInit node -- sets a field of an object being constructed (perl's initfield):
# ABOUTME: inputs [object, value]; an @ or % field's value is a reference to its new aggregate.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# field $field_index
# field $field_stash

class SoN::IR::Node::FieldInit :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::FieldInit');

1;
