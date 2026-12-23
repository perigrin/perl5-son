# ABOUTME: The visitor that writes a class's constructor (K::new) and field setup (K::__INITFIELDS) from
# ABOUTME: SoN::MOP's protocol: perl source for each step, translated as any sub is; two steps are nodes.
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
    field $params;         # the params, as the sub being written has them

    sub _q ($s) { $s =~ s/([\\'])/\\$1/g; return "'$s'" }

    method _set ($f, $value) {
        push @src, sprintf '    SoN::Construct::field_init($self, %s, %d, %s);',
            _q( $f->class->name ), $f->fieldix, $value;
    }

    # A default's value in its field's context: a $ field's scalar, an @ or
    # % field's list made into its new aggregate (a reference to it).
    method _init ($f) {
        my $call = $f->initializer->graph . '($self)';
        return $f->initializer->context eq 'scalar' ? "scalar($call)" : $f->sigil eq '@' ? "[ $call ]" : "+{ $call }";
    }

    method field_param_or_init ($f) {
        my $p = _q( $f->param_name );
        $self->_set($f, "exists \$args->{$p} ? delete \$args->{$p} : " . $self->_init($f));
    }

    method field_param_or_die ($f) {
        my $p = _q( $f->param_name );
        # (perl names the class the field is of: a parent's, for its own)
        my ( $pn, $cn ) = ( $f->param_name, $f->class->name );
        push @src, "    unless (exists \$args->{$p}) { die qq{Required parameter '$pn' is missing for \"$cn\" constructor at \$file line \$line.\\n} }";
        $self->_set($f, "delete \$args->{$p}");
    }

    method field_init ($f) { $self->_set($f, $self->_init($f)) }

    method field_empty ($f) {
        $self->_set($f, $f->sigil eq '$' ? 'undef' : $f->sigil eq '@' ? '[]' : '+{}');
    }

    method adjust ($blk, $i) { push @src, '    ' . $blk->graph . '($self);' }

    # A class's field setup, given the object, the params not yet taken, and
    # where new was called (what a missing param's death names).
    method init_fields ($k) { push @src, '    ' . $k->name . "::__INITFIELDS(\$self, $params, \$file, \$line);" }

    method no_other_params () {
        my $cn = $class->name;
        push @src, "    if (%args) { my \$names = join(', ', keys %args); die qq{Unrecognized parameters for \"$cn\" constructor: \$names at \$file line \$line.\\n} }";
    }

    method refuse ($why) { die "GAP: ${\ $class->name }'s constructor: $why\n" }

    # source() -> the constructor as perl: `sub { ... }`.
    method source () {
        @src    = ();
        $params = '\%args';
        $class->construct_instance($self);
        return join "\n", 'sub {', '    my ($class, %args) = @_;',
            '    my $self = SoN::Construct::new_object(' . _q( $class->name ) . ');',
            '    my (undef, $file, $line) = caller(0);',
            @src, '    return $self;', '}';
    }

    # init_source() -> the class's field setup as perl.
    method init_source () {
        @src    = ();
        $params = '$args';
        $class->initialize_fields($self);
        return join "\n", 'sub {', '    my ($self, $args, $file, $line) = @_;', @src, '    return;', '}';
    }
}

1;
