# ABOUTME: A class's metaobject: its fields, ADJUST blocks and :isa, and perl's construction
# ABOUTME: protocol over them (construct_instance), the same as Chalk::MOP::Class's.
use 5.42.0;
use utf8;
use experimental 'class';
no warnings 'experimental::class';

use SoN::MOP::Field;
use SoN::MOP::Phaser::Adjust;
use SoN::MOP::Phaser::FieldInit;

class SoN::MOP::Class {
    field $name        :param :reader;
    field $mop         :param :reader;
    field $parent_name :param :reader = undef;
    field $is_class    :param :reader = 0;
    field @fields;
    field @adjust_blocks;
    field $methods     :param = 0;   # (how many methods it declares)

    method fields ()        { return @fields }
    method adjust_blocks () { return @adjust_blocks }

    method declare_field ($fname, %opts) {
        push @fields, my $f = SoN::MOP::Field->new(name => $fname, class => $self, fieldix => scalar(@fields), %opts);
        return $f;
    }

    method declare_adjust (%opts) {
        push @adjust_blocks, my $a = SoN::MOP::Phaser::Adjust->new(class => $self, %opts);
        return $a;
    }

    # is_feature_class: a class of the class feature (its new constructs).
    method is_feature_class () { return @fields || $methods || $is_class ? 1 : 0 }

    # construct_instance($visitor): perl's construction protocol, at compile
    # time, for every call of new at once (which params a call gives is known
    # only when it runs). Every field of the chain set (initialize_fields);
    # then the ADJUST blocks of each class from the root (:isa); last, the
    # check that no other param was given. The visitor builds each step and
    # says each refusal (refuse($why), which does not return).
    # (chalk: docs/plans/2026-12-16-construction-protocol-in-the-mop.md)
    method construct_instance ($visitor) {
        my @chain;
        for (my $k = $self; $k; ) {
            $visitor->refuse('an :isa of a package not of the class feature') unless $k->is_feature_class;
            $visitor->refuse('an :isa cycle') if @chain > 64;
            unshift @chain, $k;
            my $p = $k->parent_name;
            $k = defined $p && length $p ? $mop->for_class($p) // $visitor->refuse("an :isa of a class not here ($p)") : undef;
        }
        $visitor->init_fields($self);
        for my $cls (@chain) {
            my $i = 0;
            $visitor->adjust($_, $i++) for $cls->adjust_blocks;
        }
        $visitor->no_other_params;
        return;
    }

    # initialize_fields($visitor): perl's initfields, one a class: its
    # parent's fields set by the parent's own, then each of its fields by
    # fieldix.
    method initialize_fields ($visitor) {
        my $p = $self->parent_name;
        $visitor->init_fields( $mop->for_class($p) // $visitor->refuse("an :isa of a class not here ($p)") ) if defined $p && length $p;
        my @byix;
        $byix[ $_->fieldix ] = $_ for $self->fields;
        for my $f (grep { defined } @byix) {
            $visitor->refuse('a field default the producer does not model (' . $self->name . ' ' . $f->name . ')') if $f->default_unmodeled;
            my $param = defined $f->param_name;
            if    ($param && $f->has_default) { $visitor->field_param_or_init($f) }
            elsif ($param)                    { $visitor->field_param_or_die($f) }
            elsif ($f->has_default)           { $visitor->field_init($f) }
            else                              { $visitor->field_empty($f) }
        }
        return;
    }
}

1;
