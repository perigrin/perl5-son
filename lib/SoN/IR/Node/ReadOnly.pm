# ABOUTME: A value that is perl's immortal yes, no or undef where a consumer aliases it: read-only.
# ABOUTME: With if_false, only a false value is; a true one is a new scalar.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# `$_++ for defined $x` dies in perl: `defined` pushes PL_sv_yes, which the
# loop aliases, and a store through the alias is "Modification of a read-only
# value attempted". `ref`, `blessed` and an s///g push the immortal only for
# a false answer. Design: docs/research/2026-12-05-wire-read-only-node.md.
class SoN::IR::Node::ReadOnly :isa(SoN::IR::Value) {
    field $if_false :param :reader = 0;

    method operation() { 'ReadOnly' }

    method content_hash() {
        return join('|', 'ReadOnly', "if_false=$if_false", $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::ReadOnly');
