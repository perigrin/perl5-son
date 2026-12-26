# ABOUTME: `if (A) { 1 } elsif (B) { 2 } else { die }` has the value of the arm taken: the die is one way of the inner
# ABOUTME: choice, so the outer one still has two that yield a value. An arm holding a die is not an arm that died.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;

# file($src) -> a file holding it
sub file ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $fh, '>', $f or die $!; print $fh "use v5.42;\nuse experimental 'class';\n$src"; close $fh;
    return $f;
}
sub runs ($src) { my $f = file($src); return scalar qx(/usr/bin/timeout 10 $^X $f 2>&1) }

# round_trip($src) -> what the program B::SoN's graph of $src deparses to prints, or why there is none
sub round_trip ($src) {
    my $f    = file($src);
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $w = eval { Sereal::Decoder->new->decode($wire) } or return do { open my $e, '<', "$dir/err"; join '', <$e> };
    my $d = SoN::Deparse->new;
    return runs( $d->render($w) // return $d->gap );
}

my $g = 'sub g ($x) { print "g$x "; $x } ';
for my $c (
    [ 'constants',         'sub f ($t) { if ($t == 1) { "a" } elsif ($t == 2) { "b" } else { die "no\n" } } print f(1), f(2);', 'ab' ],
    [ 'calls, each made on its own way', $g . 'sub f ($t) { if ($t == 1) { g(1) } elsif ($t == 2) { g(2) } else { die "no\n" } } print f(1), f(2);', 'g1 g2 12' ],
    [ 'four arms',         $g . 'sub f ($t) { if ($t == 1) { "a" } elsif ($t == 2) { my $z = g(6); $z } elsif ($t == 3) { "c" } else { die "no\n" } } print f(1), f(2), f(3);', 'g6 a6c' ],
    [ 'the die still dies', 'sub f ($t) { if ($t == 1) { "a" } elsif ($t == 2) { "b" } else { die "no\n" } } eval { f(3) }; print $@;', "no\n" ],
    [ 'the die in the first arm', $g . 'sub f ($t) { if ($t == 1) { if ($t > 5) { die "x\n" } else { g(7) } } else { g(3) } } print f(1), f(3);', 'g7 g3 73' ],
    [ 'a die under a modifier', $g . 'sub f ($t) { if ($t == 1) { g(1); die "in\n" if $t > 4; g(4) } else { g(3) } } print f(1), f(3);', 'g1 g4 g3 43' ],
    [ 'a chain of ?:',     $g . 'sub f ($t) { my $v = $t == 1 ? g(1) : $t == 2 ? g(2) : die "no\n"; "v$v" } print f(1), f(2);', 'g1 g2 v1v2' ],
    [ 'one arm, one die',  $g . 'sub f ($t) { if ($t == 1) { g(1) } else { die "no\n" } } print f(1);', 'g1 1' ],
) {
    my ( $name, $src, $want ) = @$c;
    is runs($src), $want, "$name: perl";
    is round_trip($src), $want, $name;
}

# (lists, and a store that is the arm's value: perl's answer, or refused by name)
for my $c (
    [ 'a chain of ?: of lists', $g . 'sub f ($t) { my @v = $t == 1 ? g(1) : $t == 2 ? ( g(2), 9 ) : die "no\n"; "v@v" } print f(1), f(2);', 'g1 g2 v1v2 9' ],
    [ 'a list in one arm', $g . 'sub f ($t) { if ($t == 1) { g(1) } elsif ($t == 2) { ( g(2), 8 ) } else { die "no\n" } } print f(2);', 'g2 28' ],
    [ 'element stores', 'my %h; sub f ($t) { if ($t == 1) { $h{a} = 4 } elsif ($t == 2) { $h{b} = 5 } else { die "no\n" } } print f(1), f(2);', '45' ],
    [ 'field stores', 'class C { field $n = 0; method f ($t) { if ($t == 1) { $n = 4 } elsif ($t == 2) { $n = 5 } else { die "no\n" } } } my $o = C->new; print $o->f(1), $o->f(2);', '45' ],
    [ 'a field store taken as a value', 'class C { field $n = 0; method f ($t) { my $v = $t == 1 ? ($n = 4) : $t == 2 ? ($n = 5) : die "no\n"; "v$v" } } my $o = C->new; print $o->f(1), $o->f(2);', 'v4v5' ],
) {
    my ( $name, $src, $want ) = @$c;
    is runs($src), $want, "$name: perl";
    like round_trip($src), qr/\A(?:\Q$want\E\z|.*GAP: )/s, "$name: perl's answer, or refused";
}

done_testing;
