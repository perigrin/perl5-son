# ABOUTME: A closure's variable is one scalar from its `my` on: its cell is made before the branch or loop the closure is
# ABOUTME: made in, so a path that makes no closure reads a cell that was made; one declared inside is made inside.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

# order($body) -> the cells made and the first If or Loop of sub f, in the wire's order (a node after what it follows)
sub order ($body) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh "sub h (\$c) { \$c->() } sub f (\$k, \$n) { $body } f('a', 1);\n"; close $fh;
    my $wire = qx($^X -Ilib -Mfeature=signatures -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $w = eval { Sereal::Decoder->new->decode($wire) } or return do { open my $e, '<', "$dir/err"; join '', <$e> };
    my ( @o, $branch );
    for ( $w->{methods}{'main::f'}{nodes}->@* ) {
        push @o, $_->{fields}{cell_name} if $_->{op} eq 'MakeCell';
        push @o, 'branch' if $_->{op} =~ /\A(?:If|Loop)\z/ && !$branch++;
    }
    return "@o";
}

for my $c (
    [ 'my $p = $n + 5; if ($k eq "a") { h(sub { $p++ }); return $p } if ($k eq "b") { return $p + 1 } 0', '$p branch' ],
    [ 'my $p = $n + 5; if ($k eq "a") { h(sub { $p++ }) } return $p',                    '$p branch' ],
    [ 'my $p = $n + 5; $k eq "a" and h(sub { $p++ }); return $p',                        '$p branch' ],
    [ 'my $p = $n + 5; if ($n) { if ($k) { h(sub { $p++ }) } else { $p = 2 } } return $p', '$p branch' ],
    [ 'my $p = $n + 5; for my $i (1, 2) { $p = 7 if $i == 2; h(sub { $p++ }) } return $p', '$p branch' ],
    [ 'my $p = $n + 5; while ($n--) { h(sub { $p++ }) } return $p',                      '$p branch' ],
    [ 'if ($k eq "a") { my $p = $n; h(sub { $p++ }); return $p } return 0',              'branch $p' ],
    [ 'for my $i (1, 2) { my $p = $i; h(sub { $p++ }); $n += $p } return $n',            'branch $p' ],
    [ 'my $p = $n; h(sub { $p++ }); return $p',                                          '$p' ],
) {
    is order( $c->[0] ), $c->[1], $c->[0];
}

done_testing;
