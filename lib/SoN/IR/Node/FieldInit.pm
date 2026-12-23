# ABOUTME: FieldInit node -- sets a field of an object being constructed (perl's initfield):
# ABOUTME: inputs [object, value]; an @ or % field's value is a reference to its new aggregate.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::FieldInit :isa(SoN::IR::Value) {
    field $field_index :param :reader;
    field $field_stash :param :reader;

    method operation() { 'FieldInit' }

    method content_hash() {
        return join('|', 'FieldInit', "field_index=$field_index", "field_stash=$field_stash", $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::FieldInit');

1;
