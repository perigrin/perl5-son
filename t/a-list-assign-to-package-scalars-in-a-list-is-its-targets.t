# ABOUTME: `join(",", ($x, $y) = ($y, $x), $x)` of package scalars: the assignment's value in a list is its
# ABOUTME: targets, read after the stores -- not a record of package variables (V7; probe n/x09).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Deparse;
use SoN::Verify;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return $f;
}
sub run_perl ($src) { my $f = file($src); return scalar qx($^X $f 2>&1) =~ s/\Q$f\E/FILE/gr }

# The wire breaks no rule, and rendered back it prints what perl prints.
sub says_what_perl_says ($src) {
    my $f    = file($src);
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,wire=2,not_package=SoN $f 2>$dir/err);
    my $err  = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> } =~ s/^.* syntax OK\n//mr;
    return fail( "a wire: $src", $err ) unless length $wire;
    my $w = Sereal::Decoder->new->decode($wire);
    is [ map { "$_->{op}#$_->{node} $_->{rule}" } SoN::Verify::verify($w)->{violations}->@* ], [], "clean: $src";
    my $d   = SoN::Deparse->new;
    my $out = $d->render($w);
    return fail( "renders: $src", $d->gap ) unless defined $out;
    is run_perl($out), run_perl($src), "perl's answer: $src" or diag $out;
}
says_what_perl_says("our (\$x, \$y) = ('a', 'b'); $_") for (
    'my $s = join(",", ($x, $y) = ($y, $x), $x); print "$s\n";',
    'my @l = (($x, $y) = ($y, $x)); print "@l\n";',
    'print(($x, $y) = ($y, $x)); print "\n";',
    'sub f { "@_" } print f(($x, $y) = ($y, $x)), "\n";',
    'for (($x, $y) = ($y, $x)) { print } print "\n";',
    'my $s = join(",", ($x, my $z) = ($y, $x), $x); print "$s$z\n";',
    'my $s = join(",", map { "<$_>" } ($x, $y) = (1, 2, 3)); print "$s\n";',
    'my @l = (($x, undef, $y) = (7, 8, 9)); print "@l $x$y\n";',
    'my @l = (($x, $y) = (7)); print scalar(@l), $x, defined $y ? 1 : 0, "\n";',
    'my @l = map { $_ . 1 } sort { $a cmp $b } (($x, $y) = ($y, $x)); print "@l\n";',
    'if ($x) { print join(",", ($x, $y) = ($y, $x)), "\n" } print "$x$y\n";',
    # (a stale read before a loop, not in it)
    '($x, $y) = ($y, $x); for ($x, $y) { print } print "\n";',
    # (each target is read when its consumer runs, after a later operand stores it)
    'my $s = join(",", (($x, $y) = ($y, $x)), ($x = 5)); print "$s\n";',
    # (in scalar context it is the count of the right side)
    'my $n = (($x, $y) = ($y, $x, 3)); print "$n$x$y\n";',
    'sub g { (7, 8, 9) } my $n = (($x, $y) = (g(), 1)); print "$n$x$y\n";',
);

# A store through the list's alias of a target reaches it, or the program is refused by name.
for my $src (
    'our ($x, $y) = ("a", "b"); $_ .= "!" for (($x, $y) = ($y, $x)); print "$x$y\n";',
    'our ($x, $y) = ("a", "b"); sub f { $_[0] = 9 } f(($x, $y) = ($y, $x)); print "$x$y\n";',
    'our ($x, $y) = ("a", "b"); my @l = map { $_ .= "!"; $_ } (($x, $y) = ($y, $x)); print "$x$y@l\n";',
) {
    my $f    = file($src);
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,wire=2,not_package=SoN $f 2>$dir/err);
    if ( length $wire ) { says_what_perl_says($src); next }
    open my $e, '<', "$dir/err" or die $!;
    like join( '', <$e> ), qr/skipped main::__PROGRAM__: GAP: /, "refused by name: $src";
}

done_testing;
