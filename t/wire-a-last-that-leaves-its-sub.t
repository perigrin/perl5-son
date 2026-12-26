# ABOUTME: A sub whose last statement is `last LABEL` leaves its caller's block (Test::More's
# ABOUTME: skip): an Unwind marked leave in the sub, and a Leave after each call to the block's end.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Verify;

# `sub sk { ...; last SKIP }` called as `sk() if C` in a `SKIP: { }` block:
# perl leaves the caller's block from inside s. The sub's way out is an
# Unwind marked `leave: last, label: SKIP` (after its live locals are put
# back), and in the caller the call is followed by a Leave whose edge joins
# the block's end, the way a forward goto's does.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
my $err;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . ".pl";
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $w = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err) ) };
    $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    return $w;
}
sub graph ( $w, $name ) {
    my @n = ( $w->{methods}{$name}{nodes} // [] )->@*;
    return ( \@n, { map { $_->{id} => $_ } @n } );
}
sub f ( $x, $k ) { ( $x->{fields} // {} )->{$k} }
sub refused ($name) { $err =~ /skipped \Q$name\E: (GAP[^\n]*)/ ? $1 : undef }

my $S = q{our $g = 1; sub sk { local $g = 2; print "s\n"; last SKIP } };
for my $case (
    [ 'a bare call', $S . q{SKIP: { sk(); print "no\n" } print "after $g\n";} ],
    [ 'a call if C', $S . q{my $c = 1; SKIP: { sk() if $c; print "no\n" } print "after $g\n";} ],
    [ 'a call unless C', $S . q{my $c = 0; SKIP: { sk() unless $c; print "no\n" } print "after $g\n";} ],
) {
    my ( $what, $src ) = @$case;
    my $w = wire($src);
    is refused('main::sk'), undef, "$what: sk is lowered";
    is refused('main::__PROGRAM__'), undef, "$what: the program is lowered";
    my ( $sn, $sby ) = graph( $w, 'main::sk' );
    my ($u) = grep { $_->{op} eq 'Unwind' && f( $_, 'leave' ) } @$sn;
    ok $u, "$what: sk leaves by an Unwind marked leave" or next;
    is f( $u, 'leave' ), 'last', "$what: ... a last";
    is f( $u, 'label' ), 'SKIP', "$what: ... of SKIP";
    ok( ( grep { $_->{op} eq 'EntryWrite' } map { $sby->{$_} // () } $u->{mem_in} ), "$what: ... after \$g is put back" );
    my ( $pn, $pby ) = graph( $w, 'main::__PROGRAM__' );
    my ($l) = grep { $_->{op} eq 'Leave' } @$pn;
    ok $l, "$what: the program has a Leave" or next;
    is $pby->{ $l->{control_in} }{op}, 'Call', "$what: ... right after the call";
    is f( $l, 'label' ), 'SKIP', "$what: ... of SKIP";
    # (a Region where the fall-through lives on; the only way on where not)
    ok( ( grep { ( $_->{control_in} // -1 ) == $l->{id} || $_->{op} eq 'Region' && grep { $_ == $l->{id} } $_->{inputs}->@* } @$pn ), "$what: ... and the walk goes on from it" );    is [ map { "$_->{graph} $_->{rule}: $_->{why}" } SoN::Verify::verify($w)->{violations}->@* ], [], "$what: the wire verifies";
}

# REFUSED BY NAME: a leave with no block of the caller's to take it, a sub
# that leaves only sometimes, and a call that is not a statement of its own.
{
    wire( $S . q{sk(); print "after\n";} );
    like refused('main::__PROGRAM__'), qr/leaves/, 'a call with no SKIP block open is refused';
    wire( q{sub sk { last SKIP if $_[0]; 1 } SKIP: { sk(1); print "no\n" } print "after\n";} );
    like refused('main::sk'), qr/GAP/, 'a sub that leaves only sometimes is refused';
    wire( $S . q{SKIP: { my $x = sk(); print "no\n" } print "after\n";} );
    like refused('main::__PROGRAM__'), qr/leaves/, 'a call whose value is used is refused';
}

done_testing;
