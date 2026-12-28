# ABOUTME: Under `use bytes` perl's string ops take a string's bytes; the wire says that of `length` only,
# ABOUTME: so any other is refused by name, where it was written as the character op it is not.
use v5.42;
use Test::More;
use File::Temp qw(tempfile);

my $INC = join ' ', map { "-I$_" } @INC, 'lib';
sub said ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh qq(my \$s = "\\x{100}ab"; $src\n);
    close $fh;
    my $out = qx($^X $INC -MO=-q,SoN,sereal $pl 2>&1 >/dev/null);
    return $out =~ /GAP: (.*under `use bytes`)/ ? $1 : '';
}
like said('{ use bytes; my $n = ord($s); print $n; }'),            qr/\A`ord`/,    'ord';
like said('{ use bytes; my $n = substr($s, 0, 1); print "x"; }'),  qr/\A`substr`/, 'substr';
like said('{ use bytes; my $n = index($s, "b"); print $n; }'),     qr/\A`index`/,  'index';
like said('{ use bytes; my $n = $s eq "x"; print $n; }'),          qr/\A`seq`/,    'eq';
like said('{ use bytes; my $n = $s =~ /b/; print $n; }'),          qr/\A`match`/,  'a match';
like said('{ use bytes; print $s; }'),                             qr/\A`print`/,  'print of a string';
is said('{ use bytes; print length($s), "\n"; }'), '', 'length says so on the wire';
is said('{ use bytes; my $n = 1 + 2; print "x"; } print ord($s);'), '', 'and outside it nothing changes';
done_testing;
