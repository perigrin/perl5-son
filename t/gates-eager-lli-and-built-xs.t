# ABOUTME: tools/gates.sh hands every gate the lli it was given, run eagerly (no lazy wrapper),
# ABOUTME: and the snapshot's XS built (SON_XS), so the fork server can serve the wires.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Path qw(make_path);

# WHY EAGER. The gates used to wrap lli in --jit-kind=orc-lazy because chalk
# emitted its whole runtime (313 KB of IR) with every program. Chalk now emits
# only the runtime a program reaches (chalk e0b4d5275) and eager beat lazy at
# every size measured (docs/memory/t2-emits-only-the-runtime-it-reaches.md),
# so the gates leave LLI and PATH as they are. Seen through a stand-in lli
# that prints its arguments: a wrapper would add --jit-kind or replace $LLI.
my $chalk = tempdir( CLEANUP => 1 );
my $out   = tempdir( CLEANUP => 1 );
my $fake  = tempdir( CLEANUP => 1 );
open my $f, '>', "$fake/lli" or die $!;
print $f qq{#!/bin/sh\ncase "\$1" in --version) echo "LLVM version 18.1.3";; *) echo "ARGS \$*";; esac\n};
close $f;
chmod 0755, "$fake/lli";

make_path( "$chalk/lib/Chalk", "$chalk/t/bootstrap/ir" );
open my $o, '>', "$chalk/t/bootstrap/ir/wire-verify.t" or die $!;
print $o <<'T';
use Test::More;
my ($out) = $ENV{CHALK_WORKLIST_OUT} =~ m{\A(.*)/worklist\.json\z};
is $ENV{LLI}, $ENV{GATES_TEST_FAKE_LLI}, 'LLI is the lli the gates were given';
my $dir = "$out/eager-probe";
mkdir $dir;
open my $s, '>', "$dir/small.ll"; print $s "x" x 1000; close $s;
like `$ENV{LLI} $dir/small.ll`, qr/^ARGS \S*small\.ll$/m, 'it runs a module eagerly';
ok !-e "$out/lli", 'no lli wrapper under the gates\' --out';
my ($on_path) = grep { -x } map { "$_/lli" } split /:/, $ENV{PATH};
unlike $on_path // '', qr/\A\Q$out\E/, 'and none put first on PATH';
ok -e "$ENV{SON_XS}/auto/SoN/SoN.so", 'SON_XS holds the built XS';
done_testing;
T
close $o;
system("git -C '$chalk' init -q") == 0 or die 'git init';

local $ENV{LLI} = "$fake/lli";
local $ENV{GATES_TEST_FAKE_LLI} = "$fake/lli";
my $summary = qx(tools/gates.sh --chalk '$chalk' --out '$out/g' --only chalk-suite --jobs 1 2>&1);
is $? >> 8, 0, 'the gate passes' or diag $summary, `cat $out/g/chalk-suite/log/* 2>/dev/null`;

done_testing;
