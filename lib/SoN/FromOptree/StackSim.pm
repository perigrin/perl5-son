# ABOUTME: Virtual stack state machine for optree translation.
# ABOUTME: Tracks SoN node references to reconstruct data flow from stack operations.

use v5.42.0;
use feature 'class';
use SoN ();
no warnings 'experimental::class';

class SoN::FromOptree::StackSim 0.01 {
    our $ONE_SIDED;   # see merge
    field @stack;
    field @marks;
    field %scope;
    field $control :param :reader;
    # The current aggregate-memory value (memory-SSA): MemStart at entry, a store
    # node after an element store, a Phi at a merge. An element read takes this as
    # its memory input so pre-store and post-store reads are distinct nodes.
    field $memory :param :reader = undef;
    # The most recent regex match node; $N capture reads resolve to it.
    field $last_match :reader;
    # The match whose captures were merged out of a branch's block under the
    # `#captureN` keys; they stand for it while it is still $last_match.
    field $capture_merge :reader;
















    # A BINDING THAT IS ALSO A STORE: a foreach's alias is the element, so a
    # write to it is a store where it stands (FromOptree's foreach walker sets
    # it, local to the body walk). key => code($sim, $new, $old).
    our %ON_DEFINE;

    # Scope: immutable-style variable bindings
    # (how many times a key was defined: a rebind to the node it had is one --
    # FromOptree asks whether a TARGMY op's handler bound its target)
    field %defined;











}

SoN::XS::overlay('SoN::FromOptree::StackSim');

1;
