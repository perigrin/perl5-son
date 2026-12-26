# ABOUTME: `while (1) { ... return ... }` -- a loop whose only way out is a return --
# ABOUTME: is lowered: the path ends at the loop, as at a return, and its returns are the exits.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub wire_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $err = "$f.err";
    my $j = qx($^X -Ilib -MO=SoN,sereal $f 2>$err);
    my $e = do { open my $h, '<', $err; local $/; <$h> // '' };
    return ( scalar( eval { Sereal::Decoder->new->decode($j) } ), $e );
}

# Chalk::Test::Temp::_free's shape: refused "loop without a lowerable
# condition", so a module that called it could not be compiled.
for my $src (
    q{sub f { my $n = 0; while (1) { $n = $n + 1; return $n if $n > 3 } } print f(), "\n";},
    q{use v5.36; sub f ($s) { my $n = 0; while (1) { $n = $n + 1; my $p = "x$n$s"; return $p unless $n < 2 } } print f("y"), "\n";},
) {
    my ( $w, $e ) = wire_of($src);
    unlike $e, qr/skipped main::f/, "not refused: $src";
    ok ref $w eq "HASH" && $w->{methods}{'main::f'}, 'f is on the wire';
}

# A loop with no way out at all stays refused.
my ( undef, $e ) = wire_of(q{sub g { my $x = 0; while (1) { $x = $x + 1 } } print "z\n";});
like $e, qr/skipped main::g: GAP: loop without a lowerable condition/, 'a loop with no exit is still refused';

done_testing;
