# ABOUTME: A sub that may return early and otherwise ends in `()` returns the empty list on that
# ABOUTME: path, as a bare `return` does: its exit's value is no undef in a merge with the others.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT (sixth final audit, U5, 14 probes: u/un28, un30-un33, un39-un42,
# un45-un49, um45): audit 5 marked a Return `valueless` where a sub falls off
# its end with nothing, but only where the sub has one way out. With an
# earlier `return`, the exits merge into one Return and the valueless exit
# brought an undef: `my @a = c1(0)` had one element for perl's none. Each
# exit that yields nothing is now the empty list (and undef to a scalar
# caller), as a bare `return` already is.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub graph ($src, $name) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    return { map { ( $_->{id} => $_ ) } $w->{methods}{$name}{nodes}->@* };
}
# (the Return's list face merges an empty list; its scalar face an undef)
sub shape ($by) {
    my ($ret) = grep { $_->{op} eq 'Return' } values %$by;
    my ( $list, $scalar ) = map { $by->{$_} } $ret->{inputs}->@*;
    return 'no scalar face' unless $scalar;
    my $empty = grep { $_->{op} eq 'ArrayLiteral' && !$_->{inputs}->@* } map { $by->{$_} } $list->{inputs}->@*;
    my $undef = grep { $_->{op} eq 'Constant' && $_->{fields}{const_type} eq 'undef' } map { $by->{$_} } $scalar->{inputs}->@*;
    return $empty && $undef ? 'empty list, undef scalar' : 'other';
}

for my $src (
    'sub c1 { my $x = shift; $x and return "t"; () } my @a = c1(0); print scalar(@a), "\n";',
    'sub c1 { my $x = shift; return "t" if $x; () } my @a = c1(0); print scalar(@a), "\n";',
    'sub c1 { my $x = shift; if ($x) { return "t" } () } my @a = c1(0); print scalar(@a), "\n";',
    # (the bare `return` this matches)
    'sub c1 { my $x = shift; $x and return "t"; return } my @a = c1(0); print scalar(@a), "\n";',
) {
    is shape( graph( $src, 'main::c1' ) ), 'empty list, undef scalar', $src;
}

done_testing;
