# ABOUTME: SoN::Verify::verify keeps nothing of the wire it read once it returns: no closure
# ABOUTME: that calls itself holds the graph's nodes, so a sweep of 24k wires does not grow.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use Scalar::Util qw(weaken);
use SoN::Verify;

# WHY (audit 8 gates). chalk's t/bootstrap/ir/wire-verify.t verifies every
# lib and probe wire in one process, and ran out of memory at 4 GB: verify
# grew about 80 KB a wire. `my $f; $f = sub { ... $f->(...) ... }` is a
# closure that holds itself, and with itself the node index it closed over.
my @wires;
for my $f ( sort glob 't/corpus/*.pl' ) {
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null);
    push @wires, $json if length $json;
}
cmp_ok scalar @wires, '>=', 20, 'the corpus compiled';

my @kept;
for my $json (@wires) {
    my $w = Sereal::Decoder->new->decode($json);
    my @nodes = map { ( $_->{nodes} // [] )->@* } values( ( $w->{methods} // {} )->%* );
    SoN::Verify::verify($w);
    my @weak = @nodes;
    weaken $_ for @weak;
    undef $w;
    @nodes = ();
    push @kept, grep { defined } @weak;
}
is scalar @kept, 0, 'every node the wires held is freed once verify returns';

done_testing;
