# ABOUTME: The walk's stack simulator in C answers as the Perl class does: the same pushes, bindings
# ABOUTME: and merges in two processes, line by line.
use v5.42.0;
no warnings 'once';
use Test::More;
use FindBin qw($Bin);

my $ask = sub ($perl) {
    local $ENV{SON_PP} = $perl;
    local @ENV{qw(PERL_HASH_SEED PERL_PERTURB_KEYS)} = ( 0, 0 );
    open my $out, '-|', $^X, ( map {"-I$_"} @INC ), "$Bin/lib/SimAnswers.pl" or die $!;
    my @lines = <$out>;
    close $out;
    is( $?, 0, ( $perl ? 'the Perl' : 'the C' ) . ' answered to the end' );
    return @lines;
};
my @want = $ask->(1);
my @got  = $ask->(0);
cmp_ok( scalar @want, '>', 20_000, 'enough was asked' );
cmp_ok( scalar( grep {/^merge: </} @want ), '>', 300, '...and many merges made' );
is( scalar @got, scalar @want, 'as many answers' );
my @wrong = grep { ( $got[$_] // '' ) ne $want[$_] } 0 .. $#want;
is( scalar @wrong, 0, 'every answer the same' );
diag "line $_\nperl: $want[$_]   C: ", $got[$_] // 'nothing' for @wrong[ 0 .. ( $#wrong > 4 ? 4 : $#wrong ) ];

require SoN::FromOptree;
ok( $SoN::XS::PERL{"SoN::FromOptree::StackSim::$_"}, "$_ runs in C" )
    for qw(new push_node pop_node peek_node node_at replace_at pop_to_mark push_mark has_mark restore_marks mark_depth stack_depth
           control memory last_match capture_merge set_control set_memory set_last_match set_capture_merge
           define bind lookup scope_bindings defined_count defined_total snapshot merge arm_proj _joined_stamp);

done_testing;
