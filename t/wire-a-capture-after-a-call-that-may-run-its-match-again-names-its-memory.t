# ABOUTME: perl keeps a match's groups in one place however deep the calls are, so a call that may run the same
# ABOUTME: match again can change $1: a RegexCapture after such a call names the memory it reads (mem_in).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# The captures of main::f: "n" for one of its match alone, "n@" for one that names a memory version, in order.
sub captures ($src) {
    open my $fh, '>', "$dir/g.pl" or die $!; print $fh "use v5.42;\n$src"; close $fh;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/g.pl 2>$dir/err);
    my $g = ( eval { Sereal::Decoder->new->decode($wire) } // {} )->{methods}{'main::f'};
    if ( !$g ) { open my $e, '<', "$dir/err" or die $!; return join '', 'no graph: ', <$e> }
    my %by = map { $_->{id} => $_ } $g->{nodes}->@*;
    my %used = map { $_ => 1 } map { $_->{inputs}->@* } $g->{nodes}->@*;   # (one read again leaves the first read unused)
    my @c = grep { $_->{op} eq 'RegexCapture' && $used{ $_->{id} } } $g->{nodes}->@*;
    return join ' ', ( map { $_->{fields}{n} . ( defined $_->{mem_in} ? '@' : '' ) } @c ),
        ( grep { !defined $by{ $_->{inputs}[0] }{control_in} } grep { defined $_->{mem_in} } @c ) ? 'of a match not on the chain' : ();
}

for my $c (
    [ '1 1@', 'sub f ($s, $n) { if ($s =~ /(\w+)/) { my $a = $1; f("in", 0) if $n; return "$a$1" } "" }', 'a call of itself' ],
    [ '1 1@', 'sub g ($n) { f("in", 0) } sub f ($s, $n) { if ($s =~ /(\w+)/) { my $a = $1; g(1) if $n; return "$a$1" } "" }', 'one through another sub' ],
    [ '1 1@', 'sub f ($s, $c) { if ($s =~ /(\w+)/) { my $a = $1; $c->(); return "$a$1" } "" }', 'one of a sub not known' ],
    [ '1@',   'package D { sub DESTROY { main::f("in", 0) } } sub f ($s, $n) { if ($s =~ /(\w+)/) { { my $o = bless {}, "D"; 1 } return "$1" } "" }', 'a DESTROY' ],
    [ '1@',   'sub f ($s, $n) { $s =~ /(\w+)/ or return ""; return $1 . f("in", 0) . $1 }', 'both operands of a concat: perl reads them when it runs' ],
    [ '1 1@', 'sub f ($s, $n) { if ($s && $n < 9 && $s =~ /(\w+)/) { my $a = $1; f("in", 0) if $n; return "$a$1" } "" }', 'a match in the arm of an &&' ],
    [ '0 0@', 'sub f ($s, $n) { if ($s =~ /\w+/) { my $a = $&; f("in", 0) if $n; return "$a$&" } "" }', '$&, of a pattern with no groups' ],
    # (none of these can change it)
    [ '1',    'sub g ($n) { $n + 1 } sub f ($s, $n) { if ($s =~ /(\w+)/) { my $a = $1; g(1) if $n; return "$a$1" } "" }', 'a call that cannot reach it' ],
    [ '1',    'sub f ($s, $n) { if ($s =~ /(\w+)/) { my $a = $1; $n = 2; return "$a$1" } f("in", 0) }', 'a store, and a call past it' ],
    [ '1',    'sub f ($s, $n) { f("in", 0) if $n; if ($s =~ /(\w+)/) { return "$1$1" } "" }', 'a call before the match' ],
) {
    is captures( $c->[1] ), $c->[0], $c->[2];
}

done_testing;
