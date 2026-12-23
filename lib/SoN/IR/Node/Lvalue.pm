# ABOUTME: IR node for perl's magic lvalue as an alias's place: a substr of a scalar variable
# ABOUTME: (inputs [variable, offset, length]) or an array's last index, $#a (inputs [array]).
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::Access;

class SoN::IR::Node::Lvalue :isa(SoN::IR::Node::Access) {
    # `substr` or `arylen`: what perl's PVLV is (type `x` or `#`). Always a
    # place -- a foreach, map or grep item perl binds its alias to; a read
    # through it is the substring or last index then, a store splices the
    # string or sets the length (docs/research/2026-12-06-a-magic-lvalue-place.md).
    field $kind :param :reader;
    # (each item its own PVLV: two `substr($x, 0, 1)` items are two places,
    # a store through one moves its length alone -- the op it is made for)
    field $site :param :reader = 0;

    method operation() { 'Lvalue' }

    method content_hash() {
        return join('|', 'Lvalue', "kind=$kind", "site=$site", $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::Lvalue');
