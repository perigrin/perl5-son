# ABOUTME: A field's metaobject: its name, sigil, place in its class, :param, and its default as
# ABOUTME: code (an initializer) -- or that the producer cannot model it.
use 5.42.0;
use utf8;
use experimental 'class';
no warnings 'experimental::class';

class SoN::MOP::Field {
    field $name              :param :reader;
    field $sigil             :param :reader;
    field $class             :param :reader;
    field $fieldix           :param :reader = 0;
    field $param_name        :param :reader = undef;
    field $initializer       :param :reader = undef;   # a SoN::MOP::Phaser::FieldInit
    field $default_unmodeled :param :reader = 0;

    method has_default () { return defined $initializer ? 1 : 0 }
}

1;
