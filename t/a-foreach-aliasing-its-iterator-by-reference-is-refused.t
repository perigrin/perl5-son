# ABOUTME: `for \my @r (LIST)` aliases the iterator by reference; perl 5.44 marks it on
# ABOUTME: enteriter/iter (OPpITER_REFALIAS) and the walk refuses it by name, never as a plain foreach.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub refusal ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>&1 >/dev/null);
}

# Measured on 5.44: `enteriter(...)[@r] vK/LVINTRO`, `iter s/REFALIAS`; under
# 5.42 the same loop had no iterator slot and was refused elsewhere.
like refusal(q{use feature 'refaliasing'; no warnings; for \my @r ([1], [2]) { print scalar @r } print "\n";}),
    qr/GAP: a foreach aliasing its iterator by reference/, 'at top level';
like refusal(q{use feature 'refaliasing'; no warnings; for my $i (1, 2) { for \my %h ({a => $i}) { print keys %h } }}),
    qr/GAP: a foreach aliasing its iterator by reference/, 'nested in a loop';

done_testing;
