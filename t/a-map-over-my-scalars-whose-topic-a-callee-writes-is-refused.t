# ABOUTME: A map or grep over a list of `my` scalars whose block writes $_ -- itself or through a
# ABOUTME: sub handed it -- is refused by name: $_ is the variable, and the walk binds it to the value.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub err ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err >/dev/null);
    return do { local (@ARGV, $/) = "$dir/err"; <> } // '';
}

# Found by the grep-places gates: chalk printed `1 2 1! 2!` for perl's
# `1! 2! 1! 2!` -- g wrote $x through $_[0], and the walk had bound $_ to 1.
for my $src (q{sub g { $_[0] .= "!" } my ($x, $y) = (1, 2); my @o = map { g($_); $_ } ($x, $y); print "$x $y @o\n";},
             q{sub g { $_[0] .= "!" } my ($x, $y) = (1, 2); my @o = grep { g($_); 1 } ($x, $y); print "$x $y @o\n";},
             q{my ($x, $y) = (1, 2); my @o = map { $_ .= "!"; $_ } ($x, $y); print "$x $y @o\n";}) {
    like err($src), qr/GAP: a map or grep over a `my` scalar its block may write/, "refused by name: $src";
}
# (a block that only reads $_ is lowered)
unlike err(q{my ($x, $y) = (1, 2); my @o = map { $_ + 1 } ($x, $y); print "@o\n";}), qr/GAP/, 'a reading block is lowered';
# (a field lives in memory: $_ aliases its cell, and the store is seen --
# probes kd465, ke106)
for my $src (q{use v5.38; use experimental 'class'; class P { field $n = 'ab'; method m { my @o = map { s/a/A/; $_ } $n; "@o $n" } } print P->new->m, "\n";},
             q{use v5.38; use experimental 'class'; class P { field $n = 'ab'; method m { my @o = map { $_ =~ tr/a/A/; $n } $n; "@o $n" } } print P->new->m, "\n";}) {
    unlike err($src), qr/GAP/, "a field's cell is lowered: $src";
}

done_testing;
