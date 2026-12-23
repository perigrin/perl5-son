# ABOUTME: NewObject node -- a new object of a class of the class feature, its fields not yet set:
# ABOUTME: the first step of the class's constructor (SoN::MOP's construct_instance).
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::NewObject :isa(SoN::IR::Value) {
    field $class_name :param :reader;   # the class constructed (its field chain)

    method operation() { 'NewObject' }

    method content_hash() {
        return join('|', 'NewObject', "class_name=$class_name", $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::NewObject');

1;
