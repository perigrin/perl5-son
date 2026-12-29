# ABOUTME: The typing passes in C stamp what the Perl ones do: random graphs, every pass in random
# ABOUTME: orders, built in two processes, line by line.
use v5.42.0;
no warnings 'once';
use Test::More;
use FindBin qw($Bin);

my $ask = sub ($perl) {
    local $ENV{SON_PP} = $perl;
    local @ENV{qw(PERL_HASH_SEED PERL_PERTURB_KEYS)} = ( 0, 0 );
    open my $out, '-|', join ' ', map { "'$_'" } $^X, ( map {"-I$_"} @INC ), "$Bin/lib/TypeAnswers.pl" or die $!;
    my @lines = <$out>;
    close $out;
    is( $?, 0, ( $perl ? 'the Perl' : 'the C' ) . ' answered to the end' );
    return @lines;
};
# (each seed other graphs: one alone hid that C kept `Maybe[Hash]` where Perl says List)
for my $seed ( 23, 1, 4, 24 ) {
local $ENV{SON_SEED} = $seed;
my @want = $ask->(1);
my @got  = $ask->(0);
cmp_ok( scalar @want, '>', 8_000, 'enough was asked' );
cmp_ok( scalar( grep { / derived \w+: (?!undef)./ } @want ), '>', 500, 'types were derived' );
cmp_ok( scalar( grep { /sites: ./ } @want ), '>', 300, 'coercions were wanted' );
is( scalar( grep { /dies/ && !/bad type/ } @want ), 0, 'no question was a mistake' );
is( scalar @got, scalar @want, 'as many answers' );
my @wrong = grep { ( $got[$_] // '' ) ne $want[$_] } 0 .. $#want;
is( scalar @wrong, 0, 'every answer the same' );
diag "line $_\nperl: ", substr( $want[$_], 0, 900 ), '   C: ', substr( $got[$_] // 'nothing', 0, 900 ) for @wrong[ 0 .. ( $#wrong > 3 ? 3 : $#wrong ) ];
}

require B::SoN;
ok( $SoN::XS::PERL{"B::SoN::$_"}, "$_ runs in C" )
    for qw(_set_type _settled _untyped _forget_types _count_unknown_stamps _stamp_merges _stamp_derived _derived_type _infer_backward _coercion_sites);

done_testing;
