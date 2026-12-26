# ABOUTME: `for (1 .. 3)` whose body greps by $_ and calls a sub: the grep only reads its $_, so nothing is
# ABOUTME: stored into the global $_ and nothing is put back. One whose map writes $_ and calls a sub still is.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use lib 't/lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

sub writes_of ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; $src\n";
    close $fh;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null) );
    return scalar grep { $_->{op} eq 'EntryWrite' } $w->{methods}{'main::f'}{nodes}->@*;
}
my $c = 'sub c ($x) { $x > 1 } my @a = (1, 2);';
is writes_of("$c sub f { my \$n = 0; for (1 .. 3) { \$n += grep { c(\$_) } \@a } return \$n } f();"), 0, 'a grep that only reads $_';
is writes_of("$c sub f { my \$n = 0; for (1 .. 3) { for (\@a) { \$n += c(\$_) } } return \$n } f();"), 0, 'a foreach that only reads $_';
cmp_ok writes_of("$c sub f { my \$n = 0; for (1 .. 3) { \$n += map { \$_ *= 2; c(\$_) } \@a } return \$n } f();"), '>', 0, 'a map that writes $_, its body calling a sub';
done_testing;
