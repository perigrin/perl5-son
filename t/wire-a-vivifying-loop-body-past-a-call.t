# ABOUTME: A foreach whose body derefs its iterator as a list (perl makes an undef one an array) after a call:
# ABOUTME: built where the call is proven to move no element of the list walked, refused by name where it may.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }

for my $case (
    [ 'a constructor', 1, 'package F; sub new { bless {}, shift } sub make { $_[1] * 2 } package main; sub f { my ($gs) = @_; my $n = 0; for my $g (@$gs) { my $o = F->new(); for my $x (@$g) { $n += $o->make($x) } } return $n } my @a = (undef, [1, 2]); print f(\@a), join(",", map { ref } @a), "\n";' ],
    [ 'a sub that reads its argument', 1, 'sub id { $_[0] } sub f { my ($gs) = @_; my $n = 0; for my $g (@$gs) { my $k = id(3); for my $x (@$g) { $n += $k } } return $n } my @a = (undef, [1, 2]); print f(\@a), join(",", map { ref } @a), "\n";' ],
    [ 'a sub that shifts the list, by reference', 0, 'sub mv { my $r = shift; shift @$r } sub f { my ($gs) = @_; my $n = 0; for my $g (@$gs) { mv($gs) if $n == 0; $n++; for my $x (@$g) { $n++ } } return $n } my @a = (undef, undef, [1]); print f(\@a), "\n";' ],
    [ 'a sub that shifts the list, by name', 0, 'our @A = (undef, undef, [1]); sub mv { shift @A } sub f { my $n = 0; for my $g (@A) { mv() if $n == 0; $n++; for my $x (@$g) { $n++ } } return $n } print f(), "\n";' ],
    [ 'a code value', 0, 'sub f { my ($gs, $c) = @_; my $n = 0; for my $g (@$gs) { $c->(); for my $x (@$g) { $n++ } } return $n } my @a = (undef, [1, 2]); print f(\@a, sub { shift @a if @a > 1 }), "\n";' ],
) {
    my ( $name, $built, $src ) = @$case;
    my $f   = file($src);
    my $w   = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$dir/err) ) };
    my $err = do { open my $h, '<', "$dir/err" or die $!; local $/; <$h> };
    if ( !$built ) { like $err, qr/skipped main::f: GAP: a foreach whose body writes its alias and may reshape the array/, "$name: refused by name"; next }
    unlike $err, qr/skipped/, "$name: built" or next;
    my $d   = SoN::Deparse->new;
    my $out = $d->render($w) // 'print q{GAP}';
    my $g   = file($out);
    is scalar qx($^X $g 2>&1), scalar qx($^X $f 2>&1), "... and perl's answer";
}
done_testing;
