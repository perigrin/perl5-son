# ABOUTME: A splice's Call says the context it ran in (`want`), as each's does: in a list it yields all it
# ABOUTME: removed, in a scalar the last of them, and nothing else on the wire told the two apart.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) { my $f = "$dir/p" . ++$n . '.pl'; open my $o, '>', $f or die $!; print $o $src; close $o; $f }

for my $case (
    [ 'my @a = (1 .. 6); my @r = splice @a, 1, 2; print "@r @a\n";',                          'list' ],
    [ 'my @a = (1 .. 6); my ($x, $y) = splice @a, 1, 2; print "$x $y @a\n";',                 'list' ],
    [ 'my @a = (1 .. 6); while (my ($c, $r) = splice @a, 0, 2) { print "$c$r " }',            'list' ],
    [ 'my @a = (1 .. 6); my $l = splice @a, 1, 2; print "$l @a\n";',                          'scalar' ],
    [ 'my @a = (1 .. 6); print "x" . splice(@a, 1, 2), "@a\n";',                              'scalar' ],
    [ 'my @a = (1 .. 6); splice @a, 1, 2; print "@a\n";',                                     'void' ],
    [ 'sub f { my @a = (1 .. 6); return splice @a, 1, 2 } my @r = f(); my $l = f(); print "@r $l\n";', 'caller' ],
) {
    my ( $src, $want ) = @$case;
    my $f = file($src);
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) );
    my ($call) = grep { $_->{op} eq 'Call' && $_->{fields}{name} eq 'splice' } map { $_->{nodes}->@* } values $w->{methods}->%*;
    is $call->{fields}{want}, $want, "$want" . ": $src";
    next if $src =~ m{while};   # (two effects at the top of a loop: the deparser refuses it by name)
    my $d   = SoN::Deparse->new;
    my $out = $d->render($w);
    my $g = file( $out // '' );
    is defined $out ? scalar qx($^X $g 2>&1) : 'GAP ' . $d->gap, scalar qx($^X $f 2>&1), '... perl\'s answer through the deparser';
}
done_testing;
