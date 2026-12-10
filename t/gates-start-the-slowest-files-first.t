# ABOUTME: tools/gates.sh starts each suite's slowest files first, so the suite does not end
# ABOUTME: with one 40-minute file on one core and the other workers idle.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Path qw(make_path);

# WHY. A suite's files are started in name order; chalk's
# t/grammar-conformance.t (40 minutes of one core) came 1001st of 1002, and
# the suite waited on it alone for half an hour (gates fastg2, 2026-12-08).
my $chalk = tempdir( CLEANUP => 1 );
my $out   = tempdir( CLEANUP => 1 );
make_path( "$chalk/lib/Chalk", "$chalk/t/bootstrap/ir", "$chalk/t/grammar-conformance" );
for my $f (qw(t/a.t t/grammar-conformance/part-1.t t/grammar-conformance/part-2.t t/bootstrap/ir/wire-verify.t t/z.t)) {
    open my $o, '>', "$chalk/$f" or die $!;
    print $o "use Test::More;\nok 1;\ndone_testing;\n";
}
system("git -C '$chalk' init -q") == 0 or die 'git init';
my $summary = qx(tools/gates.sh --chalk '$chalk' --out '$out/g' --only chalk-suite --jobs 1 2>&1);
is $? >> 8, 0, 'the gate passes' or diag $summary;
chomp( my @order = do { open my $i, '<', "$out/g/chalk-suite/all.txt" or die $!; <$i> } );
is [ @order[ 0 .. 2 ] ], [ sort qw(t/grammar-conformance/part-1.t t/grammar-conformance/part-2.t t/bootstrap/ir/wire-verify.t) ], "the slow files first (chalk's grammar-conformance in parts)";
is [ @order[ 3, 4 ] ], [qw(t/a.t t/z.t)], 'then the rest, in name order';

done_testing;
