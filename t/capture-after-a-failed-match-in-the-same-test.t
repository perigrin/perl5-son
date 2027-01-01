# ABOUTME: Where `$x =~ /(a)/ && $x !~ /b/` held, the second match failed, so $1 is the first one's:
# ABOUTME: the wire tied it to the second. So it is in the arm of a test of one match alone that failed.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub translate ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!;
    return ( (eval { Sereal::Decoder->new->decode($json) }), join '', <$e> );
}

# The patterns of the matches the program's captures read (sorted, once each).
sub captured ($w) {
    my $g = $w->{methods}{'main::f'} or return 'no program';
    my %by = map { $_->{id} => $_ } $g->{nodes}->@*;
    my %p = map { ( $by{ $_->{inputs}[0] }{fields}{pattern} // '?' ) => 1 }
        grep { $_->{op} eq 'RegexCapture' } $g->{nodes}->@*;
    return join ' ', sort keys %p;
}

for my $c (
    [ 'sub f ($l) { if ( $l =~ /(\w)x/ && $l !~ /y/ ) { return $1 } return 0 } print f("ax");',                    '(\w)x' ],
    [ 'sub f ($l) { return $l =~ /(\w)x/ && $l !~ /(y)/ && $l !~ /q/ ? $1 : 0 } print f("ax");',                    '(\w)x' ],
    # (both held: the later one)
    [ 'sub f ($l) { if ( $l =~ /(\w)x/ && $l =~ /z(\w)/ && $l !~ /q/ ) { return $1 } return 0 } print f("ax zb");', 'z(\w)' ],
) {
    my ( $src, $want ) = @$c;
    my ( $w, $err ) = translate("use v5.42;\n$src\n");
    like captured($w // {}), qr/(?:\A| )\Q$want\E(?: |\z)/, $src or diag $err;
    unlike captured($w // {}), qr/y|q/, 'and no failed one';
}

# one match is the test: where it failed, the one before it, if that is known to be the last
for my $c (
    [ q{if ( $l !~ /(y)/ ) { return $1 } return 0},                        '(k)' ],
    [ q{unless ( $l =~ /(y)/ ) { return $1 } return 0},                    '(k)' ],
    [ q{if ( $l =~ /(y)/ ) { return 0 } else { return $1 }},               '(k)' ],
    [ q{return $l =~ /(y)/ ? 0 : $1},                                      '(k)' ],
    [ q{return $1 unless $l =~ /(y)/; return 0},                           '(k)' ],
    [ q{if ( $l !~ /(y)/ ) { if ( $l !~ /(z)/ ) { return $1 } } return 0}, '(k)' ],
    [ q{if ( $l !~ /(y)/ ) { { $l =~ /(z)/ } return $1 } return 0},        '(k)' ],
    [ q{if ( $l =~ /(y)/ ) { return $1 } return 0},                        '(y)' ],
    # (after the arms either may have been the last, and a match of an arm that is over, in place of this one)
    [ q{if ( $l !~ /(y)/ ) { $n++ } return $1},                            '(y)' ],
    [ q{$n && $l =~ /(z)/; if ( $l !~ /(y)/ ) { return $1 } return 0},     '(y)' ],
    # (a later turn may read what an earlier one matched)
    [ q{for ( 1, 2 ) { if ( $l !~ /(y)/ ) { return $1 } } return 0},       '(y)' ],
) {
    my ( $src, $want ) = @$c;
    my ( $w, $err ) = translate("use v5.42;\nour \$n;\nsub f (\$l) { 'k' =~ /(k)/ or die; $src }\nprint f('ax');\n");
    is captured($w // {}), $want, $src or diag $err;
}

done_testing;
