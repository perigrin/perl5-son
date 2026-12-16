# ABOUTME: The producer's MOP: its classes' metaobjects, a copy of Chalk::MOP's, part of the IR
# ABOUTME: as the nodes are. B::SoN builds each class's construction graph from it.
use 5.42.0;
use utf8;
use experimental 'class';
no warnings 'experimental::class';

use SoN::MOP::Class;

class SoN::MOP {
    field %classes;

    method declare_class ($name, %opts) {
        return $classes{$name} = SoN::MOP::Class->new(name => $name, mop => $self, %opts);
    }

    method for_class ($name) { return $classes{$name} }

    method classes () { return map { $classes{$_} } sort keys %classes }
}

1;
