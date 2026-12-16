# ABOUTME: A field's default as code: run on the object being built with the fields before it set
# ABOUTME: (perl's initfields), in the field's context.
use 5.42.0;
use utf8;
use experimental 'class';
no warnings 'experimental::class';

use SoN::MOP::Phaser;

class SoN::MOP::Phaser::FieldInit :isa(SoN::MOP::Phaser) {
    # 'scalar' for a $ field; 'list' for an @ or % field (its default is a list).
    field $context :param :reader = 'scalar';
}

1;
