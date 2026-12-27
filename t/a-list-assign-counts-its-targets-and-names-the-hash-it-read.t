# ABOUTME: `() = (($x, @a) = LIST)` counts the targets, an array's elements each, a hash's pairs;
# ABOUTME: `my ($x, $y) = %h` reads %h at a memory version, so a store after it is not seen.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::MOP::Type ();
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }
sub run_perl ($src) { my $f = file($src); scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null) }

for my $src (
    'my ($x, @a); my $n = () = (($x, @a) = (7, 8, 9)); print "$n|$x @a\n";',
    'my ($x, %h); my $n = () = (($x, %h) = (1, 2, 3, 2, 4)); print "$n\n";',
    'my ($x, @a); my $n = () = (5, (($x, @a) = (7, 8, 9)), 6); print "$n\n";',
    'my ($x, @a); my $n = () = (($x, @a) = ()); print "$n\n";',
    'my %h = (a => 1); my ($x, $y) = %h; $h{a} = 2; print "$x$y$h{a}\n";',
    'my %h = (a => 1); $h{a} = 5; my ($x, $y) = %h; $h{a} = 9; print "$x$y$h{a}\n";',
) {
    my $f   = file($src);
    my $w   = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $d   = SoN::Deparse->new;
    my $out = $d->render( eval { Sereal::Decoder->new->decode($w) } // {} );
    if ( !defined $out ) { fail("renders: $src"); diag( $d->gap // $@ ); next }
    is run_perl($out), run_perl($src), "round trips: $src" or diag $out;
}

done_testing;
