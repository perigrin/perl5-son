# ABOUTME: `my $walk; $walk = sub { ... $walk->(...) }` -- stored once, captured only to be called --
# ABOUTME: is a callee the MOD sets know, from outside and from within itself; one a closure stores is not.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Deparse;
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire_err ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err >/dev/null);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
# output($src) -> what the program prints, rebuilt from its graph
sub output ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $text = eval { SoN::Deparse->new->render( Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) ) ) } // return "no text: $@";
    open $o, '>', "$f.d" or die $!;
    print $o $text;
    close $o;
    return scalar qx($^X $f.d 2>&1);
}
# (FOUND SELF-HOSTING: JSON::from_json hands `$graphs{$key}` to
# _phis_to_return, whose recursive $walk was a call not known, while Builder
# has `local $b->{...}`)
my $gap = qr/GAP: an element handed to a sub as its \$_\[N\] where that sub localizes it/;
my $head = 'use v5.36; sub w ($r) { local $r->{k} = 2; 1 } ';
my $tail = ' sub f { my %h = (k => 1); my $r = \%h; print p($h{k}, 3), "\n"; $r } f(); w({});';
my $ok = wire_err( $head . 'sub p ($g, $n) { my $walk; $walk = sub ($x) { return 0 unless $x; $walk->($x - 1) }; $walk->($n) }' . $tail );
unlike $ok, qr/compilation errors/, 'it compiles';
unlike $ok, $gap, 'a recursive closure stored once is a known callee';
is output( $head . 'sub p ($g, $n) { my $walk; $walk = sub ($x) { $walk = sub { 1 } if $x > 9; return 0 unless $x; $walk->($x - 1) }; $walk->($n) . $g }' . $tail ),
    "01\n", 'one the closure stores again: the element is handed on as perl does';
is output( $head . 'sub p ($g, $n) { my $walk; $walk = sub ($x) { return 0 unless $x; $walk->($x - 1) }; my $rr = \$walk; $walk->($n) . $g }' . $tail ),
    "01\n", 'one a reference reaches: likewise';
done_testing;
