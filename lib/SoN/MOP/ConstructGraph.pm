# ABOUTME: The visitor that writes a class's constructor (K::new) from SoN::MOP's construct_instance:
# ABOUTME: perl source for each step, translated to a graph as any sub is; two steps are nodes.
use 5.42.0;
use utf8;
use experimental 'class';
no warnings 'experimental::class';

# Each step is written as the perl that does it, then the source is compiled
# and translated (SoN::FromOptree), so the constructor's control flow, memory
# and deaths are perl's own. SoN::Construct::new_object and ::field_init
# become the NewObject and FieldInit nodes; a default or ADJUST is a call of
# its graph (K::__DEFAULT_N, K::__ADJUST_i) on the object.
class SoN::MOP::ConstructGraph {
    field $class :param;   # the SoN::MOP::Class constructed
    field @src;

    sub _q ($s) { $s =~ s/([\\'])/\\$1/g; return "'$s'" }

    method _set ($f, $value) {
        push @src, sprintf '    SoN::Construct::field_init($self, %s, %d, %s);',
            _q( $f->class->name ), $f->fieldix, $value;
    }

    # A default's value in its field's context: a $ field's scalar, an @ or
    # % field's list made into its new aggregate (a reference to it).
    method _init ($f) {
        my $call = $f->initializer->graph . '($self)';
        return $f->sigil eq '$' ? "scalar($call)" : $f->sigil eq '@' ? "[ $call ]" : "+{ $call }";
    }

    method field_param_or_init ($f) {
        my $p = _q( $f->param_name );
        $self->_set($f, "exists \$args{$p} ? delete \$args{$p} : " . $self->_init($f));
    }

    method field_param_or_die ($f) {
        my $p = _q( $f->param_name );
        push @src, "    die sprintf(qq{Required parameter '%s' is missing for \"%s\" constructor at %s line %d.\\n}, $p, \$class, (caller(0))[1, 2]) unless exists \$args{$p};";
        $self->_set($f, "delete \$args{$p}");
    }

    method field_init ($f) { $self->_set($f, $self->_init($f)) }

    method field_empty ($f) {
        $self->_set($f, $f->sigil eq '$' ? 'undef' : $f->sigil eq '@' ? '[]' : '+{}');
    }

    method adjust ($blk, $i) { push @src, '    ' . $blk->graph . '($self);' }

    method no_other_params () {
        push @src, '    die sprintf(qq{Unrecognized parameters for "%s" constructor: %s at %s line %d.\n}, $class, join(", ", keys %args), (caller(0))[1, 2]) if %args;';
    }

    method refuse ($why) { die "GAP: ${\ $class->name }'s constructor: $why\n" }

    # source() -> the constructor as perl: `sub { ... }`.
    method source () {
        @src = ();
        $class->construct_instance($self);
        return join "\n", 'sub {', '    my ($class, %args) = @_;',
            '    my $self = SoN::Construct::new_object(' . _q( $class->name ) . ');',
            @src, '    return $self;', '}';
    }
}

1;
