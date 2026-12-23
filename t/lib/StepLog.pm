# ABOUTME: Loaded beside -MO=SoN, writes a line to $STEP_LOG for each step of the walk: the op, where it
# ABOUTME: led, and what it left. Lines "perl: NAME" are the steps the C handed to the Perl step.
package StepLog;
use v5.42.0;
use Scalar::Util qw(blessed);

open my $log, '>:utf8', $ENV{STEP_LOG} or die "$ENV{STEP_LOG}: $!";

# (a value, and how the wire writes it: a number, a string, one of characters)
sub value ($v) {
    return 'undef' unless defined $v;
    my $flags = B::svref_2object( \$v )->FLAGS;
    return $v . ( $flags & B::SVf_IOK() ? ':i' : '' ) . ( $flags & B::SVf_POK() ? ':s' : '' ) . ( utf8::is_utf8($v) ? ':u' : '' );
}
sub node ($n) {
    return 'none' unless blessed $n;
    return join ',', $n->id, $n->operation, $n->stamp ? $n->stamp->type : '-', ( map { blessed $_ ? '<' . $_->id : '<-' } $n->inputs->@* ),
        map { $n->can($_) ? "$_=" . value( $n->$_ ) : () } qw(value const_type targ sigil symbol shared);
}

# (run before O's own CHECK block, which translates: the last made runs first)
CHECK {
    no warnings 'redefine';
    if ( my $perl = $SoN::XS::PERL{'SoN::FromOptree::_step'} ) {
        $SoN::XS::PERL{'SoN::FromOptree::_step'} = sub { say $log 'perl: ' . $_[1]->name; return $perl->(@_) };
    }
    my $step = \&SoN::FromOptree::_step;
    *SoN::FromOptree::_step = sub {
        my ( $op, $sim ) = @_[ 1, 2 ];
        my $name = $op->name;
        my @r = $step->(@_);
        my $note = $SoN::FromOptree::ALIAS_OPERAND{$$op};
        say $log join '|', $name, $r[1] // 'undef', ref $r[0], $r[0] && ${ $r[0] } ? $r[0]->name : '-', scalar(@r),
            $sim->stack_depth, $sim->has_mark, $sim->mark_depth, node( $sim->stack_depth ? $sim->peek_node : undef ),
            $SoN::FromOptree::CURRENT_PACKAGE, $SoN::FromOptree::STMT_LABEL // 'undef',
            join( ',', ( $SoN::IR::NodeFactory::SITE // [] )->@* ), $SoN::IR::NodeFactory::STRICT_REFS // 'undef',
            $note ? map { "$_=" . ( ref $note->{$_} ? node( $note->{$_} ) : $note->{$_} // 'undef' ) } sort keys %$note : ();
        return @r;
    };
}
1;
