# ABOUTME: Where a variable's scope, or a temporary's statement, ends: its value is given up here,
# ABOUTME: and what perl runs then (a DESTROY, a file's close) runs. A memory version.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::ScopeDrop :isa(SoN::IR::Value) {
    # inputs: [the value]. Never hash-consed: two are two ends.
    my $drop_counter = 0;
    field $drop_id :reader;
    # Made by a sub's last statement: given up as its caller's statement ends.
    field $handed_on :param :reader = 0;

    ADJUST { $drop_id = $drop_counter++; }

    method operation() { 'ScopeDrop' }

    method content_hash() {
        return join('|', 'ScopeDrop', "drop_id=$drop_id", $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::ScopeDrop');

1;
