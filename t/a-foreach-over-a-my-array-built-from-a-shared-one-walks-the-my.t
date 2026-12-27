# ABOUTME: `my @o = @m; ...; for (@o)` walks @o, the variable, where @m is one a closure or sub shares:
# ABOUTME: not a nameless copy of what @o was first built from, made before what was stored in it since.
use v5.42;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir( CLEANUP => 1 );

# walked($src) -> the symbol of each literal main::f's loops count, '' for one with no name
sub walked ($src) {
    my $f = "$dir/p.pl";
    open my $fh, '>', $f or die $!;
    print $fh "use v5.42; no warnings;\n$src\n";
    close $fh;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,package=main $f 2>$dir/err);
    my %by = map { ( $_->{id} => $_ ) } Sereal::Decoder->new->decode($wire)->{methods}{'main::f'}{nodes}->@*;
    return [ map { $by{ $_->{inputs}[0] }{fields}{symbol} // '' } grep { $_->{op} eq 'Count' } map { $by{$_} } sort { $a <=> $b } keys %by ];
}

my $of_o = sub ($got) { return !grep { $_ ne 'o' } @$got };
for my $c (
    [ 'an element stored'  => 'my @m = (1, 2); sub f { my @o = @m; $o[0] = "x"; say $_ for @o } f();' ],
    [ 'a value pushed'     => 'my @m = (1, 2); sub f { my @o = @m; push @o, "x"; for my $z (@o) { say $z } } f();' ],
    [ 'nothing since'      => 'my @m = (1, 2); sub f { my @o = @m; say $_ for @o } f();' ],
    [ 'a shared scalar in it, changed since' => 'my $p = 1; sub f { my @o = ($p); $p = 2; $o[1] = 3; say $_ for @o } f();' ],
) {
    my ( $name, $src ) = @$c;
    my $got = walked($src);
    ok $of_o->($got) && @$got, $name or diag "walks: @{[ map { qq('$_') } @$got ]}";
}

done_testing;
