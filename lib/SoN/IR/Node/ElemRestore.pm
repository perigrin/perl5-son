# ABOUTME: The restore a `local` on a hash or array element makes at its block's exit.
# ABOUTME: Puts back the saved value, or deletes a key that did not exist; a memory version.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

# inputs: [container, key, saved value, existed, memory]. Never
# hash-consed: two restores of one element are two writes, as two
# Deletes are (see Delete).
# field $restore_id
# field $kind
# Made on a path that leaves the block -- a `return`, `next` or `last`:
# perl's leaving puts the element back itself.
# field $at_return

class SoN::IR::Node::ElemRestore :isa(SoN::IR::Value) { }

SoN::XS::overlay('SoN::IR::Node::ElemRestore');

1;
