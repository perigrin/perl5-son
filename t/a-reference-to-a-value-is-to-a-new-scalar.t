# ABOUTME: `\"a$x"`, `\($x + 1)`, `${\ $o->m}`: a reference to a value an op or a call just made is to a new scalar, another
# ABOUTME: one each time it runs, writable -- never to one scalar two such share. `\($x = 5)` and `\(++$x)` are to $x.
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
for my $c (
    [ 'a string',              'sub f ($x) { my $r = \"a$x"; $r->$* .= "!"; $r->$* . $x } print f(1), f(2);', 'a1!1a2!2' ],
    [ 'two alike are two',     'sub f ($x) { my $r = \"a$x"; my $s = \"a$x"; $r->$* = 7; $s->$* } print f(1);', 'a1' ],
    [ 'one in a loop is each pass\'s', 'my @k; for my $i (1 .. 3) { push @k, \($i * 2) } $k[0]->$* = 9; print join ",", map { $_->$* } @k;', '9,4,6' ],
    [ 'one that owes the loop nothing too', 'sub f ($x) { my @k; for my $i (1 .. 3) { push @k, \($x . "a") } $k[0]->$* = 9; join ",", map { $_->$* } @k } print f(5);', '9,5a,5a' ],
    [ 'a call in a string',    'sub g ($x) { $x . "!" } sub f ($x) { "v(${\ g($x)})" } print f(1), f(2);', 'v(1!)v(2!)' ],
    [ 'a call\'s last value',  'sub g { return (4, 5) } my $r = \g(); $r->$*++; print $r->$*;', '6' ],
    [ 'a call of no value',    'sub g { return } my $r = \g(); print defined $r->$* ? "d" : "u";', 'u' ],
    [ 'a method\'s',           'class P { field $n :param; method op { $n } } my $p = P->new(n => 3); print "<${\ $p->op}>"; my $r = \ $p->op; $r->$* = 8; print $p->op;', '<3>3' ],
    [ 'made in one arm',       'sub f ($x) { my $r = $x ? \"a$x" : \"b"; $r->$* } print f(0), f(3);', 'ba3' ],
    [ 'the last error',        'sub f ($x) { my $is; $is = \"$@" unless eval { die "no\n" if $x > 1; $is = $x; 1 }; ref $is ? $is->$* : $is } print f(1), f(2);', "1no\n" ],
    [ 'two in a list',         'sub f ($x) { my @r = \( $x + 1, "s$x" ); $r[0]->$* = 0; join ",", map { $_->$* } @r } print f(4);', '0,s4' ],
    [ 'a store is a reference to its variable', 'my $x = 1; my $r = \($x = 5); $r->$* = 7; print $x;', '7' ],
    [ 'so is ++ before it',    'my $x = 1; my $r = \(++$x); $r->$* += 5; print $x;', '7' ],
    [ 'and +=',                'my $x = 1; my $r = \($x += 2); $r->$* += 5; print $x;', '8' ],
    [ 'a comparison\'s is read-only', 'my $x = 1; my $r = \($x == 1); print eval { $r->$* = 5; 1 } ? "stored" : "died";', 'died' ],
) {
    my ( $name, $src, $want ) = @$c;
    is runs($src), $want, "$name: perl";
    is round_trip($src), $want, $name;
}

done_testing;
