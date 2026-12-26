# ABOUTME: An SV a list item hands on is checked against every store a later item makes, not only the
# ABOUTME: later item's value: `map { $_ } ($z // $x), do { $x = 9; "d" }` prints perl's `9,d` or is refused.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U14: u/ud12 ud156 ud162 ud168 ud174 ud18
# ud294 ud30 ud330 ud354 ud360 ud366 uk34 uk454 uk46 uk556 uk604 uk610 uk616
# uk658 un76 un77). _refuse_list_stored_later asked whether a later item
# may store an earlier one by the later item's handed-on leaves -- a `do`
# block's value, `"d"` -- so the block's statements were never asked.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

# check($src, $lowered): perl's answer through the deparser, or refused by
# name ($lowered: perl's answer only -- these are SAME through chalk too)
sub check ( $src, $lowered = 0 ) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    return $lowered ? fail("refused: $src") : pass("refused by name: $src") if $err =~ /GAP: /;
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    return pass("refused by the deparser: $src") unless defined $out;
    is run_perl($out), run_perl($src), "perl's answer: $src" or diag $out;
}

# (a choice of a `my` scalar is that scalar: the late store is seen)
check( $_, 1 ) for
    'my $x = 1; my $z = shift @ARGV; my @l = map { $_ // "u" } ($z // $x), do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my $x = 1; my $z; my @l = map { $_ // "u" } ($z ? $z : $x), do { $x = 9; "d" }; print join(",", @l), "\n";';
check($_) for
    'my $x = 1; my $z; my @l = map { $_ // "u" } ($z // $x), do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my $x = 1; my @l = map { $_ // "u" } do { $x }, do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my $x = 1; my @l = map { $_ // "u" } do { $x if 1 }, do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my $x = "a"; my @l = map { $_ // "u" } reverse($x), do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my $x = 1; my @l = map { $_ // "u" } sort($x), do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my $x = 1; my @l = map { $_ // "u" } grep({ 1 } $x), do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my @a = (1,2,3); my $s = join ",", map { $_ // "u" } sort(@a), do { $a[1] = 9; "d" }; print "$s\n";',
    'my @a = (1,2,3); my $r = \$a[0]; my $s = join ",", map { $_ // "u" } shift(@a), do { $$r = 9; "d" }; print "$s\n";',
    'my %x = (a => 1); my @l = map { $_ } scalar(keys %x), do { $x{b} = 9; "d" }; print "@l\n";',
    'my $x = 1; sub lx :lvalue { $x } my @l = map { $_ // "u" } lx(), do { $x = 9; "d" }; print join(",", @l), "\n";';
# (no store after; or an item the consumer reads again itself, or a `do` of
# statements, which copies: lowered as before -- u/ud270 ud282 ud336 ud372
# ud396 ud414 uk76 ud36)
check( $_, 1 ) for
    'my $x = 1; my @l = map { $_ + 1 } $x, do { my $y = 9; "d" }; print "@l\n";',
    'my $x = 1; my $z = 0; my $s = join ",", map { $_ // "u" } ($z, $x), do { $x = 9; "d" }; print "$s\n";',
    'my $x = 1; my $z = 0; my $s = join ",", map { $_ // "u" } ($z xor $x), do { $x = 9; "d" }; print "$s\n";',
    'my $x = 1; my $s = join ",", map { $_ // "u" } do { 1; $x }, do { $x = 9; "d" }; print "$s\n";',
    'my $x = 1; my $s = join ",", map { $_ // "u" } scalar($x), do { $x = 9; "d" }; print "$s\n";',
    'my $x = 1; my $s = join ",", map { $_ // "u" } ++$x, do { $x = 9; "d" }; print "$s\n";',
    'my $x = 1; my $s = join ",", map { $_ // "u" } ($x .= 1), do { $x = 9; "d" }; print "$s\n";',
    'my $x = 1; my @l = map { $_ // "u" } (($x) x 1), do { $x = 9; "d" }; print join(",", @l), "\n";',
    'my %h = (a=>1); my $s = join ",", map { $_ // "u" } values(%h), do { $h{a} = 9; "d" }; print "$s\n";';
done_testing;
