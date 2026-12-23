# ABOUTME: A program for the step's parity test: each shape of the ops the C handles whole, and each it
# ABOUTME: must hand to Perl (tied, captured, in memory, a field, a store).
use v5.42.0;
use feature 'class';
no warnings;
our ( $g, @l, %h ) = (3);
my $file = 7;
sub reads_file { return $file + 1 }
sub plain ( $x, $y ) { my $z = $x + $y; $z = $z . $x; return "$z$y" }
sub constants { return ( 1, -5, 18446744073709551615, 'a', "\x{263a}", "\xe9", 1.5, 1e300 * 1e300, 1 < 2, 1 > 2, undef, '10', 9 + 1, v1.2, \2 ) }
sub list_const { my @q = ( 1 .. 4 ); return scalar @q }
sub vivifies { my $r; $r->{a}[1] = 2; my $s; push @$s, 1; return ( $r, $s ) }
sub stored ($t) { $t = 2; $t .= 'x'; $t++; ( my $u = $t ) =~ s/x/y/; chomp $u; return $u }
sub in_memory { my $m = 1; my $r = \$m; $$r = 2; return $m }
sub captured { my $c = 1; my $f = sub { $c++; $c }; $f->(); return $c }
sub printed ( $p, %o ) { printf "%s %s\n", $p, $o{$p}; return sprintf '%d', $p }
sub declared { my $d; my ( $e, $f ); state $n = 0; $n++; return defined $d ? $e : $n }
sub loops ($n) { my $t = 0; OUTER: for my $i ( 1 .. $n ) { for my $e (@l) { next OUTER if $e > $i; $t += $e } } while ( $n-- ) { $t++ } return $t }
sub arms ($a) { my $r = $a ? $a : 'no'; if ( $a > 1 ) { $r = $a } elsif ($r) { $r = 2 } return $r || $a }
sub aliased ($v) { reads_file($v); for my $e ( $v, $g ) { $e++ } return map { $_ . $v } $v, 'k' }
sub args { my $f = shift; return $_[0] . $f . $ENV{HOME} . $main::g . $Other::v }
{ no strict 'refs'; sub loose ($n) { return $$n } }
sub shadowed { my $x = 1; my $r = \$x; { my $x = 2; my $s = \$x; $$s++; $x++; print $x } plain( $x, my $y = 2 ); return $x . $y }
sub compared ($p) { if (0) { } elsif ( $p != $g ) { $p = 1 } while ( $p < 3 ) { $p++ } return $p == 1 ? $p : -$p }
sub element_copy ($m) { my $ns = $m->{nodes}; for my $n ( $ns->@* ) { print $n } my $o = $m->{o}; return map { $_ } @$o }
sub either_copy ($m) { my $ns = $m->{nodes}; for my $n ( $m->{z} ? $ns->@* : $m->{y}->@* ) { print $n } return 1 }
sub values_copy ($m) { my $ns = $m->{nodes}; for my $n ( values $ns->%* ) { print $n } return 1 }
sub element_lists (@l) { for my $e (@l) { my @x = map { $_ } @$e; print @x } return 1 }
sub unset { my $u; for ( @$u ) { } my ( $v, $w ); $v->{k} = $w->[0]; return blessed_or( $v, $w ) }
sub blessed_or { return builtin::blessed( $_[0] ) // $_[1] }
sub topic { my $t = 'aba'; $t =~ tr/a/b/; $t =~ s/b/c/g; for ($t) { s/c/d/; $_ .= $t } return length $t }
package Other { our $v = 1; sub inside ($x) { $x } package Deeper; sub in ($y) { my $z = $y; $z } }
class Point { field $x :param = 1; field @p; method x { return $x } method move ($d) { my $old = $x; $x += $d; push @p, $old; return $old . $x } }
package T { sub TIESCALAR { bless [] } sub FETCH { 5 } }
tie my $tied, 'T';
my $sum = $tied + $g;
{ my $file = 2; $sum += $file }
print plain( 1, 2 ), $sum, "\n";
