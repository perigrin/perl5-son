# ABOUTME: tools/wire-verify.pl counts a wire the producer did not write (a compile
# ABOUTME: that was killed, timed out, or wrote none) as #dropped, and one it refused by name as #refused.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Path qw(make_path);

# A dropped wire used to take its violations out of every row in silence: a
# chalk module that ran past the timeout simply was not counted.
my $chalk = tempdir( CLEANUP => 1 );
make_path("$chalk/lib");
my %mod = (
    'Ok.pm'   => "package Ok; sub f { my \$x = shift; \$x + 1 } 1;\n",
    'Slow.pm' => "package Slow; BEGIN { sleep 30 } 1;\n",
    'Killed.pm' => "package Killed; BEGIN { kill 'KILL', \$\$ } 1;\n",
    # perl rejects it, and B::SoN still writes a wire (of what compiled): that
    # is a wire, as it always was -- chalk's Node/*.pm, compiled alone, are.
    'Bad.pm'  => "package Bad; sub g { 2 } sub f { 1 \n",
    # The producer refuses it by name (a GAP), so it writes no wire: no drop.
    'Refused.pm' => "package Refused; sub f { my \@k = map { \\\$_ } values %{ \$_[0] }; \@k } 1;\n",
    # The producer's own crash ends as a refusal does, and is a drop.
    'Crash.pm' => "package Crash; BEGIN { print STDERR qq{B::SoN: INTERNAL ERROR translating Crash::g: x\\n} } sub f { my \@k = map { \\\$_ } values %{ \$_[0] }; \@k } 1;\n",
    # A module that prints a refusal's words and is then killed is a drop.
    'Liar.pm' => "package Liar; BEGIN { print STDERR qq{B::SoN: no wire: 1 refused\\n}; kill 'KILL', \$\$ } 1;\n",
);
for ( keys %mod ) { open my $o, '>', "$chalk/lib/$_" or die $!; print $o $mod{$_} }

local $ENV{SON_WIRE_TIMEOUT} = 5;
# The compiles go through the fork server (SoN::WireBatch): with the built XS
# (SON_XS) and without it, where every job is -MO's.
for my $xs ( 'blib/arch', '' ) {
    my $with = length $xs ? 'SON_XS' : 'SON_XS empty';
    local $ENV{SON_XS} = $xs;
    my $wires = tempdir( CLEANUP => 1 );
    my $out = qx($^X tools/wire-verify.pl --tsv --chalk '$chalk' --wires '$wires' 2>&1);
    like $out, qr/^chalk\t#dropped\t4$/m, "$with: four wires dropped";
    like $out, qr/^dropped: chalk Slow\b/m, "$with: the timed-out one by name";
    like $out, qr/^dropped: chalk Killed\b/m, "$with: the killed one by name";
    like $out, qr/^dropped: chalk Liar\b/m, "$with: a killed compile is dropped whatever it printed";
    like $out, qr/^dropped: chalk Crash\b/m, "$with: the producer's INTERNAL ERROR is a drop, not a refusal";
    like $out, qr/^chalk\t#refused\t1$/m, "$with: one refused";
    like $out, qr/^refused: chalk Refused\b.*GAP: /m, "$with: the refused one by name, with its reason";
    unlike $out, qr/^dropped: chalk Refused\b/m, "$with: a refusal is not a drop";
    unlike $out, qr/^dropped: chalk Bad\b/m, "$with: a program perl rejects, with a wire written, is not dropped";
    like $out, qr/^chalk\t#wires\t2$/m, "$with: two wires written";
    # (stage 10: no per-graph lines -- every rule is hard, a violation is printed
    # by name -- but the graphs of the wires written are counted)
    like $out, qr/^chalk\t#graphs\t[1-9]\d*$/m, "$with: their graphs are counted";
    ok !-e "$wires/chalk/Slow.srl" && !-e "$wires/chalk/Killed.srl", "$with: a dropped wire is not cached";
}

# ONE WAY TO COMPILE: the tool has no -MO command of its own.
my $tool = do { local ( @ARGV, $/ ) = 'tools/wire-verify.pl'; <> };
unlike $tool, qr/-MO=/, 'tools/wire-verify.pl compiles only through SoN::WireBatch';

done_testing;
