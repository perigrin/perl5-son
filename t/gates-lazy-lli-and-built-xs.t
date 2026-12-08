# ABOUTME: tools/gates.sh gives every gate an lli that compiles lazily (--jit-kind=orc-lazy) and
# ABOUTME: the snapshot's XS built (SON_XS), so the fork server can serve the wires.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Path qw(make_path);

# WHY. chalk emits its whole runtime (313 KB of IR) with every program, and an
# eager lli compiles all of it: half of lli's time per probe. The lazy JIT
# compiles what runs; the verdicts are the same. A test reads its lli from
# $ENV{LLI} (chalk's Harness::LLI), the census from PATH: the gates set both.
# The tools beside lli (llvm-as) must still be beside it.
my $chalk = tempdir( CLEANUP => 1 );
my $out   = tempdir( CLEANUP => 1 );
make_path( "$chalk/lib/Chalk", "$chalk/t/bootstrap/ir" );
open my $o, '>', "$chalk/t/bootstrap/ir/wire-verify.t" or die $!;
print $o <<'T';
use Test::More;
my $lli = $ENV{LLI};
like `cat '$lli'`, qr/--jit-kind=orc-lazy/, 'LLI runs lli lazily';
like `'$lli' --version`, qr/LLVM version \d+/, 'and says which LLVM it is';
my ($dir) = $lli =~ m{\A(.*)/[^/]+\z};
ok -x "$dir/llvm-as", 'llvm-as is beside it';
my ($on_path) = grep { -x } map { "$_/lli" } split /:/, $ENV{PATH};
is $on_path, $lli, 'and it is the lli on PATH';
ok -e "$ENV{SON_XS}/auto/SoN/SoN.so", 'SON_XS holds the built XS';
done_testing;
T
close $o;
system("git -C '$chalk' init -q") == 0 or die 'git init';

-x '/usr/bin/lli' or skip_all 'no /usr/bin/lli';
my $summary = qx(tools/gates.sh --chalk '$chalk' --out '$out/g' --only chalk-suite --jobs 1 2>&1);
is $? >> 8, 0, 'the gate passes' or diag $summary, `cat $out/g/chalk-suite/log/* 2>/dev/null`;

done_testing;
