# ABOUTME: An ADJUST block's metaobject: run on the object being built, after its class's fields,
# ABOUTME: in MRO order from the root, source order within a class.
use 5.42.0;
use utf8;
use experimental 'class';
no warnings 'experimental::class';

use SoN::MOP::Phaser;

class SoN::MOP::Phaser::Adjust :isa(SoN::MOP::Phaser) {
    field $class :param :reader;
}

1;
