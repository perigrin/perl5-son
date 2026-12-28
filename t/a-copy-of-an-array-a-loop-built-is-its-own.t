# ABOUTME: `my @b = @a`, @a built by a map, grep or loop, is a new array: a store
# ABOUTME: through either name leaves the other as it was, as perl does.
use v5.42;
use Test::More;
use File::Temp qw(tempfile);
use lib 'lib';
use SoN::Deparse;
use SoN::Wire;
use Sereal::Decoder;

my @PROGRAMS = (
    'my @a = map { "x$_" } 1 .. 4; my @b = @a; $b[0] = "z"; say scalar(@b), $a[0];',
    'my @a = map { "x$_" } 1 .. 4; my @b = @a; $a[0] = "q"; say "@b @a";',
    'my @a = map { "x$_" } 1 .. 4; my @b = @a; push @a, "q"; push @b, "r"; say "@b @a";',
    'my @a = grep { $_ > 1 } 1 .. 4; my @b = @a; my $r = \@b; $r->[0] = "z"; say "@b @a";',
    'my @a = map { "x$_" } 1 .. 4; for my $i (1 .. 3) { my @b = @a; $b[0] = "z$i" } say $a[0];',
    'my @a = map { "x$_" } 1 .. 4; my @b; for my $i (1 .. 2) { @b = @a; $b[0] = "z$i"; @a = grep { $_ ne "x3" } @a; } say "@b @a";',
);

my $INC = join ' ', map { "-I$_" } @INC;
sub ran ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; no warnings; $src\n";
    close $fh;
    return $pl;
}
for my $src (@PROGRAMS) {
    my $pl    = ran($src);
    my $want  = qx($^X $pl);
    my $bytes = qx($^X $INC -MO=-q,SoN,sereal $pl 2>/dev/null);
    my $back  = eval { SoN::Deparse->new->render( Sereal::Decoder->new->decode($bytes) ) } // "die q($@)";
    my ( $fh, $re ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; no warnings; no strict;\n$back\n";
    close $fh;
    my $got = qx($^X $re 2>&1);
    is $got, $want, $src;
}
done_testing;
