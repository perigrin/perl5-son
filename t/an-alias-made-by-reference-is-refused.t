# ABOUTME: `\my $y = \$x`, `\$h{a} = \$x` and the like make a name an alias: refused by name.
# ABOUTME: On a pad they underflowed the walk's stack; an element's or a package variable's alias was dropped.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
for my $src (
    '\my $y = \$x; $y = 5; print $x',
    'my \$y = \$x; $y++; print $x',
    'my @b; \@b = [1]; print @b',
    'my %h = (a => 1); \$h{a} = \$x; $h{a} = 7; print $x',
    'my @a; \$a[0] = \$x; $a[0] = 7; print $x',
    'our $g; \$g = \$x; $g = 7; print $x',
    'my @s; \@s[0, 1] = (\$x, \$x); $s[0] = 7; print $x',
    ) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o qq{use feature "refaliasing", "declared_refs"; no warnings; my \$x = 1; $src;\n};
    close $o;
    like scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1 >/dev/null), qr/GAP: an assignment that makes a name an alias \(`\\\$x = \\\$y`\)/, "refused: $src";
}

done_testing;
