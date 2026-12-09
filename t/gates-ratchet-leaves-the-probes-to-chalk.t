# ABOUTME: tools/gates.sh runs the ratchet without the probes: chalk's wire-verify.t verifies
# ABOUTME: every probe's wire (the probes gate's own compiles), so compiling them twice is waste.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Path qw(make_path);

# WHY. The ratchet compiled the producer's ~23,400 probes with `partial` and
# its own hash order, the probes gate chalk's ~23,600 copies without: no key
# matched, so every probe was compiled twice (about 50 minutes of two cores).
# chalk's t/data/audit-probes holds all but ya57 and yp13 (perl gives those
# no fixed answer) and its wire-verify.t holds each wire to SoN::Verify. Seen
# through a stand-in `timeout` that writes down what the ratchet was run with.
my $chalk = tempdir( CLEANUP => 1 );
my $out   = tempdir( CLEANUP => 1 );
my $fake  = tempdir( CLEANUP => 1 );
open my $f, '>', "$fake/timeout" or die $!;
print $f qq{#!/bin/sh\nshift\necho "ARGS \$* NO_PROBES=\${SON_RATCHET_NO_PROBES:-}" >> "$fake/calls"\n};
close $f;
chmod 0755, "$fake/timeout";
make_path("$chalk/lib/Chalk");
open my $m, ">", "$chalk/lib/Chalk/X.pm" or die $!;    # (an empty checkout has no snapshot)
close $m;
system("git -C '$chalk' init -q") == 0 or die 'git init';

local $ENV{PATH} = "$fake:$ENV{PATH}";
qx(tools/gates.sh --chalk '$chalk' --out '$out/g' --only ratchet --jobs 1 2>&1);
my @calls = do { open my $c, '<', "$fake/calls" or die "no calls: the ratchet never ran"; <$c> };
my ($ratchet) = grep { /wire-verify-ratchet\.t/ } @calls;
ok $ratchet, 'the ratchet ran' or diag @calls;
like $ratchet // '', qr/NO_PROBES=1$/, 'without the probes';

done_testing;
