# ABOUTME: `my @e = LIST if COND` binds @e to the list where the arm ran and to an empty
# ABOUTME: one where it was skipped -- or is refused by name where perl's pad keeps an older value.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT (sixth final audit, U3, 29 probes: u/uo01, uo11, uo12, un01,
# un13-un27, uo02-uo24, um50): the arm's `my` was bound only inside the arm's
# snapshot; the merge after a void `and` keeps only slots bound on both sides,
# so the store vanished -- no Assign, no GAP, `print "@e"` read an empty @e.
# perlsyn calls a `my` under a modifier undefined; perl 5.42 runs the
# assignment, and where the arm is skipped @e is what the pad holds: empty,
# unless the variable was written elsewhere and its scope re-entered (the
# `my $x if 0` static), which is refused by name.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $out = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1);
    return $out;
}
sub graph ($out, $name = 'main::__PROGRAM__') {
    my $w = eval { Sereal::Decoder->new->decode( $out =~ s/\A.*?(?==\xF3rl)//sr ) } or return {};
    my %by = map { ( $_->{id} => $_ ) } ( $w->{methods}{$name}{nodes} // [] )->@*;
    return \%by;
}
# (the join's list operand is a merge of the arm's list and an empty one)
sub merged_list ($by, $want_op, $want_n) {
    for my $t ( grep { $_->{op} eq 'TernaryExpr' } values %$by ) {
        my @arm = map { $by->{$_} } $t->{inputs}->@[ 1, 2 ];
        return 1 if ( grep { $_->{op} eq $want_op && $_->{inputs}->@* == $want_n } @arm )
                 && ( grep { $_->{op} eq $want_op && !$_->{inputs}->@* } @arm );
    }
    return 0;
}

for my $c (
    [ 'my $f = @ARGV ? 0 : 1; my @e = (7, 8) if $f; print "@e\n";',          'ArrayLiteral', 2 ],
    [ 'my $f = @ARGV ? 0 : 1; my @e = (7, 8) unless !$f; print "@e\n";',     'ArrayLiteral', 2 ],
    [ 'my $f = @ARGV ? 0 : 1; my %g = (b => 2) if $f; print keys %g, "\n";', 'HashLiteral',  2 ],
) {
    my $out = wire( $c->[0] );
    unlike $out, qr/GAP/, "lowered: $c->[0]";
    ok merged_list( graph($out), $c->[1], $c->[2] ), "the list or the empty one: $c->[0]";
}
# (in a sub or a loop, written nowhere else: the skipped pass has an empty pad)
for my $src (
    'sub f { my $c = shift; my @e = (7, 8) if $c; scalar @e } print f(1), f(0), "\n";',
    'for my $c (1, 0, 1) { my @e = (7, 8) if $c; print scalar(@e) } print "\n";',
) {
    unlike wire($src), qr/GAP/, "lowered: $src";
}
# (perl 5.42: f(0), f(0), f(1), f(0) is 1 2 3 1 -- the push lands in a pad
# the skipped `my` never cleared)
like wire('sub f { my $c = shift; my @e = (7, 8) if $c; push @e, 9; scalar @e } print f(0), "\n";'),
    qr/GAP: a `my` under a condition, skipped, keeps the value its pad held/,
    'refused: a `my` under a modifier written again where its scope is re-entered';

done_testing;
