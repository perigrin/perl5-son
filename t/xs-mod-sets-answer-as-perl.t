# ABOUTME: SoN::FromOptree::ModSets in C answers every question the walker asks of it as its Perl
# ABOUTME: does: the same questions in two processes (its subs call each other), line by line.
# (With SON_CHALK, a checkout of Chalk, they are asked of Chalk's own modules too.)
use v5.42.0;
no warnings 'once';
use Test::More;
use FindBin qw($Bin);

my $ask = sub ($perl) {
    local $ENV{SON_PP} = $perl;
    local @ENV{qw(PERL_HASH_SEED PERL_PERTURB_KEYS)} = ( 0, 0 );
    open my $out, '-|', $^X, ( map {"-I$_"} @INC ), "$Bin/lib/ModSetsAnswers.pl" or die $!;
    my @lines = <$out>;
    close $out;
    is( $?, 0, ( $perl ? 'the Perl' : 'the C' ) . ' answered to the end' );
    return @lines;
};
my @want = $ask->(1);
my @got  = $ask->(0);
cmp_ok( scalar @want, '>', 15_000, 'enough was asked' );
is( scalar @got, scalar @want, 'as many answers' );
my @wrong = grep { ( $got[$_] // '' ) ne $want[$_] } 0 .. $#want;
is( scalar @wrong, 0, "every answer the same" );
diag "perl: $want[$_]   C: ", $got[$_] // 'nothing' for @wrong[ 0 .. ( $#wrong > 7 ? 7 : $#wrong ) ];

# (and it is C that answered)
require SoN::FromOptree;
ok( $SoN::XS::PERL{"SoN::FromOptree::ModSets::$_"}, "$_ runs in C" )
    for qw(stores_loc arg_localized_by_call _stores _target_effects _lex place aggregate_place _site summary op_effects subtree_effects own_effects callee_effects stores_var stores_invocant conflict);

done_testing;
