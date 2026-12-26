# ABOUTME: A foreach over an outer `my` gives the outer scalar back on every way out: a `last`,
# ABOUTME: a `last LABEL` out of a nested loop, as the normal end already did.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT (sixth final audit, U7, 12 probes: u/ue128, ui29, ui30, ui35,
# ui36, ui39, ui43, ui44, ui49, ui50, ui53, ui56): perl's foreach iterator is
# a scalar of the loop's own; `$j` is the old one again on every way out.
# The exit Phi took the iterator's value on the `last` edge: `my $j = "o";
# for $j (1..3) { last if $j == 2 } print $j` printed 2 for perl's o. Every
# break edge that leaves the loop -- to its own exit or an outer loop's --
# now carries the outer value, as the header's exit did.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub printed ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $w  = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    my %by = map { ( $_->{id} => $_ ) } $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    # (the last Print's string: Concat [value, "\n"]; the value's node)
    my ($p) = sort { $b->{id} <=> $a->{id} } grep { $_->{op} eq 'Print' } values %by;
    my $c = $by{ $p->{inputs}[0] };
    my $v = $by{ $c->{inputs}[0] };
    $v = $by{ $v->{inputs}[0] } while $v->{op} eq 'Coerce';
    return $v->{op} eq 'Constant' ? $v->{fields}{value} : $v->{op};
}

for my $src (
    'my $j = "o"; for $j (1..3) { last if $j == 2 } print "$j\n";',
    'my $j = "o"; for $j (1..3) { next if $j == 1; last } print "$j\n";',
    'my $j = "o"; OUT: for my $i (1..2) { for $j (1..3) { last OUT if $j == 2 } } print "$j\n";',
    'my $j = "o"; my @a = (1, 2, 3); for $j (@a) { last if $j == 2 } print "$j\n";',
    'my $j = "o"; for $j ("a", "b") { last if $j eq "a" } print "$j\n";',
) {
    is printed($src), 'o', $src;
}

done_testing;
