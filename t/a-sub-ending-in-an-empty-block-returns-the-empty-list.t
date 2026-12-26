# ABOUTME: A sub ending in an empty bare block, or in an `if` with an empty arm, returns the empty
# ABOUTME: list there (undef to a scalar caller); one ending in an eval block that may die is lowered.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# Eighth final audit, R15 (trs296 trs303 trs305 trd1168-trd1211): the walk
# took what an earlier statement left on its stack (the `shift`) as the value
# of `{ ; }`, `if ($x) { }`, `unless ($x) { }`. Perl gives the empty list for
# the empty block, in its caller's context: `()` where the walk kept undef.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return ( join( '', <$e> ), $json );
}
# the Return's value in $name: its op, and how many of its inputs are `()`
sub ret_value ($json, $name) {
    my $w = eval { Sereal::Decoder->new->decode($json) } or return ('', 0);
    my %by = map { ( $_->{id} => $_ ) } ( $w->{methods}{$name}{nodes} // [] )->@*;
    my ($ret) = grep { $_->{op} eq 'Return' } values %by or return ('', 0);
    my $v = $by{ $ret->{inputs}[0] };
    my $empty = sub ($n) { $n && $n->{op} eq 'ArrayLiteral' && !$n->{inputs}->@* && !defined $n->{fields}{symbol} };
    return ( $v->{op}, $empty->($v) ? 1 : scalar grep { $empty->( $by{$_} ) } $v->{inputs}->@* );
}

for my $src (
    'sub c1 { my $x = shift; { ; } } my @a = c1(0); print scalar(@a), "\n";',
) {
    my ( $err, $json ) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
    is [ ret_value( $json, 'main::c1' ) ], [ 'ArrayLiteral', 1 ], "the empty list: $src";
}
for my $case (
    # (an and/or whose arm is `()` is the ternary with a `()` arm: audit 9, S1)
    [ 'sub c1 { my $x = shift; if ($x) { } } my @a = c1(0); print scalar(@a), "\n";', 'TernaryExpr' ],
    [ 'sub c1 { my $x = shift; unless ($x) { } } my @a = c1(0); print scalar(@a), "\n";', 'TernaryExpr' ],
    [ 'sub c1 { my $x = shift; if ($x) { } else { 3 } } my @a = c1(0); print scalar(@a), "\n";', 'TernaryExpr' ],
) {
    my ( $src, $op ) = @$case;
    my ( $err, $json ) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
    is [ ret_value( $json, 'main::c1' ) ], [ $op, 1 ], "its empty arm is the empty list: $src";
}
for my $src (
    'sub c1 { my $x = shift; return "t" if $x; { ; } } my @a = c1(0); print scalar(@a), "\n";',
    'sub c1 { my $x = shift; return "t" if $x; eval { die "x\n" } } my @a = c1(0); print scalar(@a), "\n";',
) {
    my ($err) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
}

done_testing;
