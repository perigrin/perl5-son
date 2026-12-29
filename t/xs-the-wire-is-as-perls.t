# ABOUTME: The serializer in C writes what the Perl one does: random graphs of every kind of node,
# ABOUTME: built in two processes, line by line.
use v5.42.0;
no warnings 'once';
use Test::More;
use FindBin qw($Bin);

my $ask = sub ($perl) {
    local $ENV{SON_PP} = $perl;
    local @ENV{qw(PERL_HASH_SEED PERL_PERTURB_KEYS)} = ( 0, 0 );
    open my $out, '-|', join ' ', map { "'$_'" } $^X, ( map {"-I$_"} @INC ), "$Bin/lib/WireAnswers.pl" or die $!;
    my @lines = <$out>;
    close $out;
    is( $?, 0, ( $perl ? 'the Perl' : 'the C' ) . ' answered to the end' );
    return @lines;
};
# (each seed other graphs: one alone hid that C lost an input of a node only control joins)
for my $seed ( 11, 1, 4, 7, 9 ) {
local $ENV{SON_SEED} = $seed;
my @want = $ask->(1);
my @got  = $ask->(0);
cmp_ok( scalar @want, '>', 5_000, 'enough was asked' );
cmp_ok( scalar( grep { /\A\d+ graph: \{/ } @want ), '>', 100, 'whole graphs were written' );
is( scalar @got, scalar @want, 'as many answers' );
my @wrong = grep { ( $got[$_] // '' ) ne $want[$_] } 0 .. $#want;
is( scalar @wrong, 0, 'every answer the same' );
diag "line $_\nperl: ", substr( $want[$_], 0, 1500 ), '   C: ', substr( $got[$_] // 'nothing', 0, 1500 ) for @wrong[ 0 .. ( $#wrong > 4 ? 4 : $#wrong ) ];
}

require SoN::Serialize::Sereal;
ok( $SoN::XS::PERL{"SoN::Serialize::Sereal::$_"}, "$_ runs in C" ) for qw(_serialize_graph _extract_fields);

done_testing;
