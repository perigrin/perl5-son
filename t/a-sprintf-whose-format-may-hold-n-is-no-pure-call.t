# ABOUTME: A sprintf or printf whose format holds `%n` stores into an argument: refused by name; one whose format is
# ABOUTME: no constant (it may hold `%n`) is pinned, never dropped as pure when its value is dead (audit 15, Y1).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

my $N = qr/GAP: a sprintf or printf format with %n/;

# A CONSTANT FORMAT WITH %n (the walk may have folded it from a `my`): the
# store into the argument has no node; dead, the sprintf was dropped as pure.
for my $c (
    [ 'kg130, void',              q{my $x = 9; print "[$x]"; sprintf("abc%n", $x); print "[$x]\n";} ],
    [ 'kg129, an unused my',      q{my $x = 9; print "[$x]"; my $s = sprintf("abc%n", $x); print "[$x]\n";} ],
    [ 'kg131, an our',            q{our $x = 9; print "[$x]"; my $s = sprintf("ab%n", $x); print "[$x]\n";} ],
    [ 'kg133, an element',        q{my @a = (9, 9); my $s = sprintf("abc%n", $a[1]); print "[@a]\n";} ],
    [ 'kg137, a $_ alias',        q{my @a = (1, 2); for (@a) { my $s = sprintf("abc%n", $_); print "[$_]" } print "[@a]\n";} ],
    [ 'kg141, a folded format',   q{my $x = 9; my $f = "%s%n"; my $s = sprintf($f, "xyz", $x); print "[$x]\n";} ],
    [ 'kg142, in a sub',          q{sub g { my $s = sprintf("abcde%n", $_[0]); return 1 } my $x = 9; g($x); print "[$x]\n";} ],
    [ 'kg143, two %n, a length',  q{my ($x, $y) = (9, 9); my $s = sprintf("a%nbc%ln", $x, $y); print "[$x $y]\n";} ],
    [ 'kg147, a ?: arm',          q{my $x = 9; my $c = 1; my $s = $c ? sprintf("abc%n", $x) : ''; print "[$x]\n";} ],
    [ 'kg357, a sort block',      q{my @a = (1, 2); my $x = 9; my @s = sort { my $t = sprintf("ab%n", $x); $a <=> $b } @a; print "[@s][$x]\n";} ],
    [ 'a used sprintf',           q{my $x = 9; print sprintf("abc%n", $x), "[$x]\n";} ],
    [ 'kg355, printf',            q{my $x = 9; printf("abc%n", $x); print "[$x]\n";} ],
) {
    my ( $name, $src ) = @$c;
    graph_of($src);
    like producer_stderr(), $N, "$name: refused by name";
}

# A FORMAT THAT IS NO CONSTANT may hold %n: pinned, so its consumer sees it
# (chalk refuses a format made at run time by name).
for my $c (
    [ 'kg146, a computed format', q{my $x = 9; for my $i (1, 2) { my $s = sprintf("ab" x $i . "%n", $x); print "[$x]" } print "\n";} ],
    [ 'a format from @ARGV',      q{my $x = 9; sprintf($ARGV[0] // "%n", $x); print "[$x]\n";} ],
) {
    my ( $name, $src ) = @$c;
    my $data = graph_of($src);
    my $err  = producer_stderr();
    if ( $err =~ /\bGAP: / ) { like $err, $N, "$name: refused by name"; next }
    my @pinned = grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'sprintf' && defined $_->{control_in} }
        map { $_->{nodes}->@* } values( ( $data // {} )->{methods}->%* );
    ok scalar @pinned, "$name: the sprintf is pinned on the control chain";
}

# NOT %n: `%%n` is a percent sign and an n; `%s`, `%5.2f` and a dead sprintf
# of a constant format are translated as before.
for my $src (
    q{my $x = 9; my $s = sprintf("a%%n%s", $x); print "[$s][$x]\n";},
    q{my $x = 9; my $s = sprintf("%5.2fn", $x); print "[$s]\n";},
    q{my $x = 9; sprintf("%s", $x); print "[$x]\n";},
    q{my $x = 9; printf("%s %%n\n", $x);},
) {
    graph_of($src);
    is producer_stderr(), '', "translated: $src";
}

done_testing;
