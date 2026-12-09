# ABOUTME: tools/gates.sh records each suite file's wall seconds in DIR/secs/<file>,
# ABOUTME: so a slower suite can be traced to the files that got slower.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Path qw(make_path);

# WHY. The producer suite went 2200 -> 3409 s between two gates runs
# (rtg2, sg1, 2026-12-09) and nothing said which files grew.
my $chalk = tempdir( CLEANUP => 1 );
my $out   = tempdir( CLEANUP => 1 );
make_path( "$chalk/lib/Chalk", "$chalk/t/bootstrap/ir" );
for ( [ "slow", 2 ], [ "quick", 0 ], [ "bootstrap/ir/wire-verify", 0 ] ) {
    my ( $n, $s ) = @$_;
    open my $o, '>', "$chalk/t/$n.t" or die $!;
    print $o "use Test::More;\nsleep $s;\nok 1;\ndone_testing;\n";
}
system("git -C '$chalk' init -q") == 0 or die 'git init';
my $summary = qx(tools/gates.sh --chalk '$chalk' --out '$out/g' --only chalk-suite --jobs 1 2>&1);
is $? >> 8, 0, 'the gate passes' or diag $summary;
my %secs = map {
    open my $i, '<', "$out/g/chalk-suite/secs/t__$_.t" or die "no seconds for $_: $!";
    chomp( my $v = <$i> );
    ( $_ => $v )
} qw(slow quick);
ok $secs{slow} >= 2,  "the 2-second file took $secs{slow}";
ok $secs{quick} < 2, "the quick file took $secs{quick}";

done_testing;
