# ABOUTME: Each read of a tied `my` scalar is its object's FETCH, a method call pinned where the
# ABOUTME: read stands (`tied($c)->FETCH`): perl FETCHes once per read, in a loop too (audit 8 R26).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!; print $o $src; close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!; my $err = do { local $/; <$e> };
    return ( length $json ? Sereal::Decoder->new->decode($json) : undef, $err );
}

my $CNT = q{package Cnt; sub TIESCALAR { my $v = 0; bless \$v, shift } sub FETCH { ++${$_[0]} } package main; tie my $c, "Cnt"; };
for my $case (
    [ q{for (1 .. 3) { my $v = $c } print $c, "\n";}, 2 ],
    [ q{my $v = $c; $v = $c; print $c, "\n";}, 3 ],
    [ q{my $i = 0; while ($i++ < 3) { my $v = $c } print $c, "\n";}, 2 ],
) {
    my ( $src, $reads ) = @$case;
    my ( $w, $err ) = wire( $CNT . $src );
    unlike $err, qr/GAP/, "not refused: $src";
    my @n = ( $w->{methods}{'main::__PROGRAM__'}{nodes} // [] )->@*;
    my %by = map { $_->{id} => $_ } @n;
    my @f = grep { $_->{op} eq 'Call' && ( $_->{fields}{dispatch_kind} // '' ) eq 'method' && $_->{fields}{name} eq 'FETCH' } @n;
    is scalar(@f), $reads, "a FETCH for each read op: $src";
    ok !( grep { !defined $_->{control_in} } @f ), '... each pinned';
    ok !( grep { ( $by{ $_->{inputs}[0] }{fields}{name} // '' ) ne 'tied' } @f ), '... on tied($c)';
}
# A tie in an arm read twice, or a store of it, stays refused.
for my $src (q{if ($ENV{X}) { tie my $d, "Cnt"; print $d, $d } print "\n";}, q{$c = 5; print $c;}) {
    my ( undef, $err ) = wire( $CNT . $src );
    like $err, qr/GAP: a tie/, "refused: $src";
}

done_testing;
