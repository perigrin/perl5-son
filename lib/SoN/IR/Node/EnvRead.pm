# ABOUTME: EnvRead node — reads a %ENV entry via the host C interface (getenv).
# ABOUTME: Host process state, not libperl; key is a compile-time-known string.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::EnvRead :isa(SoN::IR::Value) {
    # Environment variable name (compile-time literal). The read takes the
    # memory version where it stands (mem_in): a call may set %ENV, so two
    # reads of one key are one node only at one memory version.
    field $key :param :reader;

    method operation() { 'EnvRead' }

    method content_hash() {
        return join('|', 'EnvRead', "key=$key", $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::EnvRead');
