# ABOUTME: A /g match writes pos() on its subject wherever it stands -- a loop body, an if's arm --
# ABOUTME: so it is a store on the chain (mem_out), as at statement level, never a floating read.

use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT (sixth final audit, U9 (a), 7 probes: u/uo44-uo47, uo50, uo51,
# un61): `for (1..2) { $s =~ /a/g; } print pos($s)` printed an empty line
# for perl's 2. The match was pinned only on the main walk; in a loop body
# it was a RegexMatch with no control, no mem_in, no mem_out -- a write of
# pos() placed nowhere, so nothing ran it. Every op that stores is placed or
# refused: the /g match is placed wherever it is walked.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub matches ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    return grep { $_->{op} eq 'RegexMatch' } $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
}

for my $src (
    'my $s = "aab"; for (1..2) { $s =~ /a/g; } print pos($s), "\n";',
    'my $s = "aab"; my $i = 0; while ($i++ < 2) { $s =~ /a/g; } print pos($s), "\n";',
    'my $s = "aab"; my @p; for (1..2) { my $ok = $s =~ /a/g; push @p, pos($s) } print "@p\n";',
    'my $s = "aab"; my $c = @ARGV ? 0 : 1; if ($c) { $s =~ /a/g; } print pos($s), "\n";',
) {
    my @m = matches($src);
    ok( @m && !grep( { !$_->{mem_out} } @m ), "every /g match is a store on the chain: $src" );
}

done_testing;
