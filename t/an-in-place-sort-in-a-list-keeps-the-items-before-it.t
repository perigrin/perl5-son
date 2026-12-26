# ABOUTME: `@x = reverse @x` or `@x = sort @x` inside a `do` in a list keeps the list's
# ABOUTME: items before it: the in-place op's leftover mark is the do block's, not the list's.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT (sixth final audit, U20: uk233, uk239). perl folds `@x = reverse
# @x` into an INPLACE reverse and leaves the folded list's pushmark live; the
# enclosing `do` block drops that mark at its end. The walk kept it, so the
# `join` popped to it and joined nothing: `join ",", $x[1], do { @x = reverse
# @x; "d" }` was "" for perl's "2,d".

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

sub round_trips ($src) {
    my $f   = file($src);
    my $j   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { Sereal::Decoder->new->decode($j) } // {} );
    return fail("renders: $src") || diag( $d->gap // do { local ( @ARGV, $/ ) = "$dir/err"; <> } ) unless defined $out;
    is run_perl($out), run_perl($src), "round trips: $src" or diag $out;
}

round_trips($_) for
    'my @x = (1, 2); my $s = join ",", 7, do { @x = reverse @x; "d" }; print "$s @x\n";',
    'my @x = (2, 1); my $s = join ",", 7, do { @x = sort @x; "d" }; print "$s @x\n";',
    'my @x = (1, 2); my @l = (7, do { @x = reverse @x; "d" }, 8); print "@l @x\n";',
    'my @x = (1, 2); @x = reverse @x; print "@x\n";';

done_testing;
