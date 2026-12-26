# ABOUTME: Assigning an already-aggregate value to an array must not re-wrap it.
# ABOUTME: ArrayLiteral[Array] has one INPUT but two ELEMENTS -- Count would read 1.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $PERL = $^X;
my $dir  = tempdir( CLEANUP => 1 );

sub translate ( $src, $name ) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "$src\n";
    close $fh;
    my $json = qx{$PERL -Ilib -MO=SoN,sereal $file 2>$dir/$name.err};
    my $err  = do { open my $e, '<', "$dir/$name.err"; local $/; <$e> } // '';
    return ( ( length $json ? Sereal::Decoder->new->decode($json) : undef ), $err );
}

sub nodes ( $w ) {
    return [ map { ( $w->{methods}{$_}{nodes} // [] )->@* }
             sort keys( ( $w->{methods} // {} )->%* ) ];
}

# A LIST IS NOT AN ARRAY, and the array-assignment path wraps each popped RHS
# value as one ELEMENT: `my @a = (1,2,3)` correctly builds ArrayLiteral with
# three inputs, and Count reads 3.
#
# But when the RHS is a SINGLE value that is ALREADY an aggregate -- what
# `grep`/`map` produce, an accumulated Array -- wrapping it makes
# ArrayLiteral[Array]: ONE input holding TWO elements. A consumer counting
# inputs reads 1 where perl says 2. That is a silent wrong answer, which is the
# outcome the refuse-or-lower contract exists to prevent, so the wrap must not
# happen when the value is already the aggregate being assigned.
subtest 'an aggregate RHS is assigned directly, not wrapped as one element' => sub {
    my ( $w, $err ) = translate(
        'my @g = grep { $_ > 1 } (1,2,3); print scalar(@g);', 'agg-rhs' );
    ok $w, 'it translates' or diag($err), return;

    my $all = nodes($w);
    my %by_id = map { $_->{id} => $_ } $all->@*;

    # Whatever Count feeds scalar(@g) must count the ACCUMULATOR, not a
    # one-input wrapper around it.
    my ($count) = grep { ( $_->{op} // '' ) eq 'Count' } $all->@*;
    ok $count, 'a Count computes scalar(@g)' or return;

    my $counted = $by_id{ $count->{inputs}[0] };
    isnt $counted->{op}, 'ArrayLiteral',
        'Count does not read a re-wrapped ArrayLiteral'
        or diag("Count reads $counted->{op} with "
              . scalar( $counted->{inputs}->@* ) . ' input(s)');
};

# The ordinary list assignment must keep wrapping: this is the case the wrap
# exists for, and a fix that skipped it everywhere would break it.
subtest 'a plain list RHS is still wrapped element-wise' => sub {
    my ( $w, $err ) = translate( 'my @a = (1,2,3); print scalar(@a);', 'list-rhs' );
    ok $w, 'it translates' or diag($err), return;

    my $all = nodes($w);
    my %by_id = map { $_->{id} => $_ } $all->@*;
    my ($count) = grep { ( $_->{op} // '' ) eq 'Count' } $all->@*;
    ok $count, 'a Count computes scalar(@a)' or return;

    my $counted = $by_id{ $count->{inputs}[0] };
    is $counted->{op}, 'ArrayLiteral', 'it counts an ArrayLiteral';
    is scalar( $counted->{inputs}->@* ), 3, '... with one input per element';
};

# A BUILTIN THAT YIELDS N VALUES MUST NOT BE REWRAPPED EITHER. The rule above
# keys on the operand's STAMP, so it fires for an aggregate VALUE (`my @a = @b`,
# stamped Array) and walks straight past a builtin CALL, which is stamped
# Unknown:
#
#     my %h = (b=>2, a=>1); my @k = keys %h; print scalar(@k);
#     perl: 2
#     graph: ArrayLiteral[Call(keys)] -- ONE input, so Count reads 1
#
# Same discriminating-property error as the map/grep contribution deny-list:
# what matters is whether the operand yields N values, and the stamp is a proxy
# for that which does not hold for a Call.
#
# Found by chalk while lowering `keys`: latent today, because keys GAPs in
# their backend before Count runs, and live the moment it does not.
subtest 'a list-yielding builtin is not rewrapped' => sub {
    for my $case (
        [ 'my %h = (b=>2, a=>1); my @k = keys %h; print scalar(@k);',
          '2', 'keys' ],
        [ 'my %h = (b=>2, a=>1); my @v = values %h; print scalar(@v);',
          '2', 'values' ],
    ) {
        my ( $src, $want, $label ) = $case->@*;

        # Run perl itself, so the expected count is measured rather than
        # asserted from memory.
        my $pf = "$dir/builtin-$label-run.pl";
        open my $rfh, '>', $pf or die $!;
        print {$rfh} "$src\n";
        close $rfh;
        is scalar(qx{$PERL $pf 2>/dev/null}), $want,
            "perl yields $want ($label)";

        my ( $w, $err ) = translate( $src, "builtin-$label" );
        ok $w, "... and it translates ($label)" or do { diag($err); next };

        my $ns = nodes($w);
        my %by = map { $_->{id} => $_ } $ns->@*;
        my ($count) = grep { ( $_->{op} // '' ) eq 'Count' } $ns->@*;
        ok $count, "... a Count reports the size ($label)" or next;

        # The Count must read the CALL, not an ArrayLiteral wrapping it: a
        # wrapper has one input and reports 1 whatever the hash holds.
        my $counted = $by{ ( $count->{inputs} // [] )->[0] // '' };
        ok $counted, "... and it counts something ($label)" or next;
        isnt $counted->{op}, 'ArrayLiteral',
            "... the counted node is not a rewrap of the builtin ($label)";
    }
};

done_testing;
