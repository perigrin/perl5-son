# ABOUTME: tools/wire-verify.pl counts a wire the producer did not write (a compile
# ABOUTME: that was killed, timed out, or wrote none) as #dropped, and one it refused by name as #refused.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use File::Copy qw(copy);
use Cwd qw(getcwd);

# A dropped wire used to take its violations out of every row in silence: one
# that ran past the timeout simply was not counted. (The tool run in a tree of
# its own, whose probes are these.)
my $root  = tempdir( CLEANUP => 1 );
my $probes = "$root/docs/research/son-ir-audit-2026-11-19/probes/x";
make_path( $probes, "$root/tools" );
symlink getcwd() . "/$_", "$root/$_" or die "$_: $!" for qw(lib blib);
symlink getcwd() . "/tools/lib", "$root/tools/lib" or die $!;
copy( 'tools/wire-verify.pl', "$root/tools/wire-verify.pl" ) or die $!;
my %mod = (
    'Ok.pl'   => "package Ok; sub f { my \$x = shift; \$x + 1 } 1;\n",
    'Slow.pl' => "package Slow; BEGIN { sleep 30 } 1;\n",
    'Killed.pl' => "package Killed; BEGIN { kill 'KILL', \$\$ } 1;\n",
    # perl rejects it, and B::SoN still writes a wire (of what compiled): that
    # is a wire, as it always was -- chalk's Node/*.pm, compiled alone, are.
    'Bad.pl'  => "package Bad; sub g { 2 } sub f { 1 \n",
    # The producer refuses it by name (a GAP), so it writes no wire: no drop.
    'Refused.pl' => "package Refused; sub f { my \@k = map { \\\$_ } values %{ \$_[0] }; \@k } 1;\n",
    # The producer's own crash ends as a refusal does, and is a drop.
    'Crash.pl' => "package Crash; BEGIN { print STDERR qq{B::SoN: INTERNAL ERROR translating Crash::g: x\\n} } sub f { my \@k = map { \\\$_ } values %{ \$_[0] }; \@k } 1;\n",
    # A module that prints a refusal's words and is then killed is a drop.
    'Liar.pl' => "package Liar; BEGIN { print STDERR qq{B::SoN: no wire: 1 refused\\n}; kill 'KILL', \$\$ } 1;\n",
);
for ( keys %mod ) { open my $o, '>', "$probes/$_" or die $!; print $o $mod{$_} }

local $ENV{SON_WIRE_TIMEOUT} = 5;
# The compiles go through the fork server (SoN::WireBatch): with the built XS
# (SON_XS) and without it, where every job is -MO's.
for my $xs ( 'blib/arch', '' ) {
    my $with = length $xs ? 'SON_XS' : 'SON_XS empty';
    local $ENV{SON_XS} = $xs;
    my $wires = tempdir( CLEANUP => 1 );
    my $out = qx($^X $root/tools/wire-verify.pl --tsv --probes --wires '$wires' 2>&1);
    like $out, qr/^probes\t#dropped\t4$/m, "$with: four wires dropped";
    like $out, qr/^dropped: probes x\/Slow\b/m, "$with: the timed-out one by name";
    like $out, qr/^dropped: probes x\/Killed\b/m, "$with: the killed one by name";
    like $out, qr/^dropped: probes x\/Liar\b/m, "$with: a killed compile is dropped whatever it printed";
    like $out, qr/^dropped: probes x\/Crash\b/m, "$with: the producer's INTERNAL ERROR is a drop, not a refusal";
    like $out, qr/^probes\t#refused\t1$/m, "$with: one refused";
    like $out, qr/^refused: probes x\/Refused\b.*GAP: /m, "$with: the refused one by name, with its reason";
    unlike $out, qr/^dropped: probes x\/Refused\b/m, "$with: a refusal is not a drop";
    unlike $out, qr/^dropped: probes x\/Bad\b/m, "$with: a program perl rejects, with a wire written, is not dropped";
    like $out, qr/^probes\t#wires\t2$/m, "$with: two wires written";
    # (stage 10: no per-graph lines -- every rule is hard, a violation is printed
    # by name -- but the graphs of the wires written are counted)
    like $out, qr/^probes\t#graphs\t[1-9]\d*$/m, "$with: their graphs are counted";
    ok !-e "$wires/probes/x/Slow.srl" && !-e "$wires/probes/x/Killed.srl", "$with: a dropped wire is not cached";
}

# ONE WAY TO COMPILE: the tool has no -MO command of its own.
my $tool = do { local ( @ARGV, $/ ) = 'tools/wire-verify.pl'; <> };
unlike $tool, qr/-MO=/, 'tools/wire-verify.pl compiles only through SoN::WireBatch';

done_testing;
