# ABOUTME: A `my` array flattened into a list beside a call that writes $_ or through a scalar reference is lowered where nothing
# ABOUTME: in its sub names an element of it: the store is into none of them. Where something may, it is refused by name.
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
    open my $fh, '>', $f or die $!; print $fh "use v5.42;\n$src"; close $fh;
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

my $p = 'sub p ($x) { $_ = 5; $x } ';
for my $c (
    [ 'a call that writes $_, which is none of them', $p . 'sub f ($c) { my @w = ($c, 2); return ( @w, p($c) ) } print join ",", f(1);',       '1,2,1' ],
    [ 'one filled on a branch',   $p . 'sub f ($c) { my @w; push @w, 3 if $c; return ( @w, $c, p($c) ) } print join ",", f(1), f(0);',        '3,1,1,0,0' ],
    [ 'one a map made',           $p . 'sub f ($c) { my @w = map { $_ + 1 } 0, $c; return ( $c, @w, p($c) ) } print join ",", f(1);',         '1,1,2,1' ],
    [ 'two arrays',               $p . 'sub f ($c) { my @n; push @n, 8 if $c; my @w = ( 1, $c ); return ( @n, $c, @w, p($c) ) } print join ",", f(1);', '8,1,1,1,1' ],
    [ 'one copied into [ ] and { }', $p . 'sub f ($c) { my @w = ($c, 2); my $r = [@w]; my $h = {@w}; return ( @w, p( $r->[0] + $h->{1} ) ) } print join ",", f(1);', '1,2,3' ],
    [ 'copied, not returned',
      $p . 'sub f ($c) { my @w = ($c, 2); my @l = ( @w, p($c) ); return "@l" } print f(1);',                       '1 2 1' ],
) {
    my ( $name, $src, $want ) = @$c;
    is runs($src), $want, "$name: perl";
    is round_trip($src), $want, $name;
}

# (AN ELEMENT OF IT THAT $_ OR A REFERENCE MAY NAME: perl's list reads what the call stored)
for my $c (
    [ '$_ in a loop over it', $p . 'sub f ($c) { my @w = ($c, 2); for (@w) { return ( @w, p($c) ) } } print join ",", f(1);', '5,2,1' ],
    [ 'its own element stored', 'sub f ($c) { my @w = ($c, 2); return ( @w, $w[0] = 7 ) } print join ",", f(1);', '7,2,7' ],
    [ 'a map over it later',  'sub f ($c) { my @w = ($c, 2); return ( @w, map { $_++ } @w ) } print join ",", f(1);', '2,3,1,2' ],
    [ 'a grep over it that calls', $p . 'sub f ($c) { my @w = ($c, 2); my @r = grep { p(1) } @w; return ( @w, p($c) ) } print join ",", f(1);', '5,5,1' ],
    [ 'an element kept by a call', 'our @s; sub t { push @s, \$_[0]; 1 } sub k ($x) { $s[0]->$* = 8; $x } sub f ($c) { my @w = ($c, 2); t($w[0]); return ( @w, k($c) ) } print join ",", f(1);', '8,2,1' ],
    [ 'the array handed to one', 'our @s; sub t { push @s, \$_[0]; 1 } sub k ($x) { $s[0]->$* = 8; $x } sub f ($c) { my @w = ($c, 2); t(@w); return ( @w, k($c) ) } print join ",", f(1);', '8,2,1' ],
    [ 'an element by reference', 'our $g; sub k ($x) { $g->$* = 8; $x } sub f ($c) { my @w = ($c, 2); $g = \$w[0]; return ( @w, k($c) ) } print join ",", f(1);', '8,2,1' ],
    [ 'an element by a run-time index', 'our $g; sub k ($x) { $g->$* = 8; $x } sub f ($c) { my @w = ($c, 2); $g = \$w[$c]; return ( @w, k($c) ) } print join ",", f(1);', '1,8,1' ],
) {
    my ( $name, $src, $want ) = @$c;
    is runs($src), $want, "$name: perl";
    like round_trip($src), qr/\A(?:\Q$want\E\z|.*GAP: )/s, "$name: perl's answer, or refused";
}

done_testing;
