# ABOUTME: A /g match on the right of an `and` (a loop's condition, a value) is a store the
# ABOUTME: arm runs: the `and` builds an If, the match follows its Proj, and the wire verifies.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Verify;

# THE DEFECT (f6 merge regression; chalk's Bootstrap/Perl/Actions.pm:2830):
#
#     while ($depth && $text =~ /\G.../gc) { ... }
#
# U9 (t/a-g-match-in-a-loop-or-arm-is-placed.t) places a /g match wherever
# it is walked, as a store on the chain. The `and` scan that asks "does this
# arm need control flow" was not told, so no If was built: the match hung off
# the Loop beside the condition's If (the Loop had two control successors,
# nothing followed the match) and SoN::Verify refused the wire. A /g match
# also must not run when the left side is false (perl leaves pos() alone).

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;

sub wire ($src) {
    my $f = "$dir/p" . ++$n . ".pl";
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    return eval { Sereal::Decoder->new->decode($json) };
}

for my $src (
    q{sub f { my ($text) = @_; my $depth = 1; while ($depth && $text =~ /\G(?:([\[{(])|([\]})])|[^\[\]{}()]+)/gc) { $depth++ if defined $1; $depth-- if defined $2; } return $depth; } print f("a[b]c]"), "\n";},
    q{my $s = "aab"; my $d = 2; while ($d-- && $s =~ /a/g) { } print pos($s) // "u", "\n";},
    q{my $s = "aab"; my $c = @ARGV; my $v = $c && $s =~ /a/g; print pos($s) // "u", "\n";},
) {
    my $w = wire($src);
    ok $w, "a wire: $src" or do { diag `cat $dir/err`; next };
    is [ SoN::Verify::verify($w)->{violations}->@* ], [], '... that verifies';
}

done_testing;
