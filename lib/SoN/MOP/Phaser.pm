# ABOUTME: A phaser's metaobject: code a class runs at a point of its protocol, held as a graph.
# ABOUTME: The base of ADJUST and of a field's initializer.
use 5.42.0;
use utf8;
use experimental 'class';
no warnings 'experimental::class';

class SoN::MOP::Phaser {
    field $graph :param :reader = undef;   # (its body, opaque to the MOP)
}

1;
