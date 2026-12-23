# ABOUTME: Nodes, stamps, graphs and their factory in C answer as the Perl classes do: the same
# ABOUTME: graphs built and changed in two processes, line by line.
use v5.42.0;
no warnings 'once';
use Test::More;
use FindBin qw($Bin);

my $ask = sub ($perl) {
    local $ENV{SON_PP} = $perl;
    local @ENV{qw(PERL_HASH_SEED PERL_PERTURB_KEYS)} = ( 0, 0 );
    open my $out, '-|', join ' ', map { "'$_'" } $^X, ( map {"-I$_"} @INC ), "$Bin/lib/NodesAnswers.pl" or die $!;
    my @lines = <$out>;
    close $out;
    is( $?, 0, ( $perl ? 'the Perl' : 'the C' ) . ' answered to the end' );
    return @lines;
};
my @want = $ask->(1);
my @got  = $ask->(0);
cmp_ok( scalar @want, '>', 20_000, 'enough was asked' );
is( scalar @got, scalar @want, 'as many answers' );
my @wrong = grep { ( $got[$_] // '' ) ne $want[$_] } 0 .. $#want;
is( scalar @wrong, 0, 'every answer the same' );
diag "line $_\nperl: $want[$_]   C: ", $got[$_] // 'nothing' for @wrong[ 0 .. ( $#wrong > 4 ? 4 : $#wrong ) ];

require SoN::IR::NodeFactory;
require SoN::IR::Graph;
ok( $SoN::XS::PERL{"SoN::IR::$_"}, "$_ runs in C" )
    for qw(NodeFactory::make Graph::nodes Stamp::join Node::inputs Node::new Node::Call::new Node::Call::name Node::Phi::content_hash);

done_testing;
