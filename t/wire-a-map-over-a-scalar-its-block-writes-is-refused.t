# ABOUTME: `map { undef $x; $_ } $x`: perl's $_ is an alias of $x, the walk binds the list to
# ABOUTME: $x's value; refused by name when the block may write a `my` scalar it lists, lowered when it reads.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub warnings_of ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>&1 >/dev/null);
}

# AUDIT 7, V2 (probes/t tn60): the list was a literal of $x's value, so the
# block's store was not seen through $_ -- `my $x = 1; map { undef $x; $_ //
# "u" } $x` gave 1 for perl's u. The foreach of the same shape is refused.
my $GAP = qr/GAP: a map or grep over a `my` scalar its block may write is not yet lowered/;
my %refused = (
    'undef in a map block'   => 'my $x = 1; my @l = map { undef $x; $_ // "u" } $x; print "@l\n";',
    'a store in a map block' => 'my $x = 1; my @l = map { $x = 5; $_ } $x; print "@l\n";',
    'one item of two'        => 'my $x = 1; my @a = (1); my @l = map { $x = 5; $_ } $x, @a; print "@l\n";',
    'a grep block'           => 'my $x = 1; my @l = grep { $x++; 1 } $x; print "@l\n";',
    'a captured scalar'      => 'my $x = 1; my $g = sub { my @l = map { undef $x; $_ // "u" } $x; "@l" }; print $g->(), "\n";',
);
like warnings_of($refused{$_}), $GAP, "refused: $_" for sort keys %refused;

my %kept = (
    'a block that only reads'       => 'my $x = 1; my @l = map { $x + $_ } $x; print "@l\n";',
    'a scalar a reference reaches'  => 'my $x = 1; my $r = \$x; my @l = map { $$r = 5; $_ } $x; print "@l\n";',
    'a package scalar'              => 'our $x = 1; my @l = map { $x = 5; $_ } $x; print "@l\n";',
);
unlike warnings_of($kept{$_}), $GAP, "not refused: $_" for sort keys %kept;

done_testing;
