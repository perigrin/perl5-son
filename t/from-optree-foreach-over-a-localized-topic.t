# ABOUTME: `for my $v ($_) { local $_ = 5; print $v }` prints the old $_ in perl. The wire keeps a localized $_ by
# ABOUTME: value, so the walk refuses the loop by name; it gave 5.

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

my $gap = qr/GAP: a foreach over \$_ itself under another iterator, in a program that localizes \$_/;
like refusal('$_ = 1; for my $v ($_) { local $_ = 5; print $v }'), $gap, 'localized in the body';
like refusal('$_ = 1; sub f { local $_ = 7; print $_[0] } for my $v ($_, 2) { f($v) }'), $gap, 'in a sub the body calls';
like refusal('$_ = 1; our $v; for $v ($_) { local $_ = 5; print $v }'), $gap, 'under a package iterator';
unlike refusal('{ local $_ = 3; for my $v ($_) { $_ = 4; print $v } }'), qr/GAP/, 'localized before the loop, not in it';
unlike refusal('local $_ = 1; sub c { $_ = 9; "c" } my @o; for my $v ($_, c()) { push @o, $v }'), qr/GAP/, 'a call in the list, over before the first pass';
unlike refusal('$_ = 1; for my $v ($_) { print $v }'), qr/GAP/, 'nothing localizes it';
unlike refusal('$_ = 1; for ($_) { local $_ = 5; print } print'), qr/GAP/, 'under $_ itself';
unlike refusal('our $g = 1; for my $v ($g) { local $g = 5; print $v }'), qr/GAP/, 'another variable';

done_testing;
