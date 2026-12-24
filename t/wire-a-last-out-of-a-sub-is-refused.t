# ABOUTME: `last LABEL` in a sub with no loop of its own leaves its caller's block: a Leave after the
# ABOUTME: call (Test::More's skip). A next or redo there is refused by name, not dropped.
use 5.42.0;
use Test::More;
use FindBin ();
use lib "$FindBin::Bin/lib";
use WireText;
use File::Temp qw(tempfile);

for my $op (qw(next redo)) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "sub f { $op SKIP }\nSKIP: { f(); print \"no\\n\" }\nprint \"yes\\n\";\n";
    close $fh;
    my $err = qx($^X -Ilib -MO=-q,SoN,sereal $pl 2>&1 >/dev/null);
    like $err, qr/skipped main::f: GAP: a `$op` with no loop of its sub to leave/, "$op out of a sub: refused by name";
}
my ( $fh, $pl ) = tempfile( SUFFIX => ".pl", UNLINK => 1 );
print $fh "sub f { last SKIP }\nSKIP: { f(); print \"no\\n\" }\nprint \"yes\\n\";\n";
close $fh;
my $w = wire_text( scalar qx($^X -Ilib -MO=-q,SoN,sereal $pl 2>&1) );
unlike $w, qr{skipped}, "last out of a sub: built";
like $w, qr{"op" : "Leave"}, "... with a Leave after the call";
done_testing;
