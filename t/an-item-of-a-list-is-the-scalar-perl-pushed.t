# ABOUTME: An item of a list -- a call's argument, one of [...], {...}, a join or a map -- is the scalar perl pushed:
# ABOUTME: beside a later item that runs unknown code the wire holds that scalar, where it once refused the sub.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub run_perl ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $out = qx(/usr/bin/timeout 10 $^X $f 2>/dev/null); unlink $f; return $out;
}

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

graph_of(<<'EOP');
my %h = (a => 1, b => 2); my %f = (go => sub { $h{a} = 5; 7 }); my $f = $f{go}; my $r = [ $h{a}, $f->() ]; print "@$r\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a hash element beside a call that stores it: built};
graph_of(<<'EOP');
my %h = (a => 1); my %f = (go => sub { $h{zz} = 5; 7 }); my $f = $f{go}; my $r = [ $h{zz}, $f->() ]; print defined $r->[0] ? "def" : "undef", " $r->[1]\n"; my $q = [ $h{yy}, $f->() ]; print join(',', sort keys %h), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{one that is not there: undef, and not made: built};
graph_of(<<'EOP');
my %h = (a => 1, b => 2); my %f = (go => sub { $h{a} = 5; 7 }); my $f = $f{go}; my $r = { k => $h{a}, v => $f->() }; print "$r->{k} $r->{v}\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a hash constructor's item: built};
graph_of(<<'EOP');
my @a = (10, 20, 30); my %f = (go => sub { shift @a; 7 }); my $f = $f{go}; my $r = [ $a[1], $f->() ]; print "@$r @a\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{an array element a later item moves: built};
graph_of(<<'EOP');
my @a = (10, 20, 30); my %f = (go => sub { shift @a; 7 }); my $f = $f{go}; sub g { "<@_>" } print g($a[1], $f->()), " @a\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a call's argument, moved: built};
graph_of(<<'EOP');
my @a = (10, 20, 30); my %f = (go => sub { shift @a; 7 }); my $f = $f{go}; print join(',', map { $f->(); $_ } $a[1], 7), " @a\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a map's item its block moves: built};
graph_of(<<'EOP');
my %h = (a => 1); my $k = 3; my %f = (go => sub { $h{a} = 5; 7 }); my $f = $f{go}; sub g { "<@_>" } print g($h{a} // $k, $f->()), "\n"; print g($h{q} // $k, $f->()), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{X // Y as a call's argument: built};
graph_of(<<'EOP');
use feature 'class'; no warnings; class P { field $l :param = undef; field $f :param = 'F'; method bump { $f = 'G'; $l++; ('z') } method h { return join('|', 'P', ( defined $l ? ( 'site', $f, $l ) : () ), $self->bump()) } } print P->new(l => 3)->h, "\n", P->new->h, "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a field in an arm that is a list: built};
graph_of(<<'EOP');
use v5.42; no strict; my %s = (q => 4); sub _c ($s) { $s =~ s/([^a-z])/sprintf('%02X', ord $1)/ge; $s } my @l; for my $s (sort keys %s) { push @l, sprintf('%s%d [%d] "%s"', '@s', $s{$s}, length($s) + 1, _c("$s-")) } print "@l\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a sprintf beside a sub that stores none of its arguments: built};
graph_of(<<'EOP');
my %h = (a => { n => 1 }, b => 2); my $keep = $h{a}; my %f = (go => sub { $h{a} = { n => 6 }; 7 }); my $f = $f{go}; my $r = [ $h{a}{n}, $f->() ]; print "@$r\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{an element of an element: built};
graph_of(<<'EOP');
my @a = (1, 2, 3); my @o; my %f = (go => sub { $_++ for @a; 7 }); my $f = $f{go}; for my $i (0 .. 3) { push @o, [ $a[$i], $f->() ] } print join('|', map { defined $_->[0] ? $_->[0] : 'u' } @o), " @a\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{in a loop: built};
graph_of(<<'EOP');
package O { sub new { bless {n => 0}, shift } sub m { my ($s, $x, $y) = @_; "<$x $y>" } } my %h = (a => 1); my $o = O->new; my %f = (go => sub { $h{a} .= "b"; 7 }); my $f = $f{go}; print $o->m($h{a}, $f->()), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a method's argument: built};
graph_of(<<'EOP');
my @a = (3, 4); my %f = (go => sub { $a[0] = 'z'; 7 }); my $f = $f{go}; my $s = join('-', 'p', ($a[1] ? ('q', $a[0]) : ()), $f->()); print "$s\n"; my $e = join('-', 'p', ($a[9] ? ('q', $a[0]) : ()), $f->()); print "$e\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a join's, in an arm that is a list: built};
graph_of(<<'EOP');
my %h = (a => 1); sub g { $_[0] = 5; $_[1] } my %f = (go => sub { $h{b} = 2; 7 }); my $f = $f{go}; g($h{zz}, scalar $f->()); print join(',', map { "$_=$h{$_}" } sort keys %h), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{an argument that is not there, stored by the callee: built};
graph_of(<<'EOP');
my %h = (a => 1); sub g { "@_" } my %f = (go => sub { $h{zz} = 2; 7 }); my $f = $f{go}; { no warnings; print g($h{zz}, scalar $f->()), "\n"; }
EOP
unlike producer_stderr(), qr/GAP:/, q{one that is not there, made by a later argument: built};
graph_of(<<'EOP');
my %h = (a => 1, b => 2); my %f = (go => sub { $h{a} = 6; 7 }); my $f = $f{go}; my @r = map { $f->(); $_ * 2 } $h{a}, $h{b}; print "@r\n"; my @g = grep { $f->(); $_ > 2 } $h{a}, $h{b}; print "@g\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{a map's and a grep's, stored by the block: built};
graph_of(<<'EOP');
my %h = (a => 1); my %f = (go => sub { local $h{a} = 5; 7 }); my $f = $f{go}; my $l = [ $h{a}, $f->() ]; print "@$l\n"; my %g = (go => sub { ($h{a}, $h{b}) = (3, 4); 7 }); my $g = $g{go}; my $m = [ $h{a}, $g->() ]; print "@$m\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{stored by a local and by a list assignment: built};
graph_of(<<'EOP');
my ($x, $y) = (1, undef); my %f = (go => sub { $x = 5; $y = 6; 7 }); my $f = $f{go}; sub g { join ':', map { $_ // 'u' } @_ } print g($y // $x, scalar $f->()), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{X // Y of two variables: built};
graph_of(<<'EOP');
my ($x, $y) = (1, undef); my %f = (go => sub { $x = 5; $y = 6; 7 }); my $f = $f{go}; sub g { join ':', map { $_ // 'u' } @_ } print g($x || $y, scalar $f->()), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{X || Y of two variables: built};
graph_of(<<'EOP');
my ($x, $y) = (1, undef); my %f = (go => sub { $x = 5; $y = 6; 7 }); my $f = $f{go}; my $l = [ $x // 1, $f->() ]; print "@$l\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{X // a constant: built};
graph_of(<<'EOP');
my $o = { r => undef, f => { r => 3 } }; my %f = (go => sub { $o->{f}{r} = 8; 7 }); my $f = $f{go}; sub g { "@_" } print g($o->{r} // $o->{f}{r}, $f->()), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{X // an element read through a reference: built};
graph_of(<<'EOP');
my %f = (go => sub { 7 }); my $f = $f{go}; my %h = (b => 1, a => 2); my %s = (a => 1, b => 1); my @p; push @p, [ $_, $f->() ] for grep { $s{$_} } sort keys %h; print join(',', map { "@$_" } @p), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{$_ over a grep: built};
graph_of(<<'EOP');
my %f = (go => sub { 7 }); my $f = $f{go}; my @a = (3, 4); my @p; push @p, [ $_, $f->() ] for @a; print join(',', map { "@$_" } @p), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{$_ over an array: built};
graph_of(<<'EOP');
my $b = { fn => { ret => 3 } }; my %f = (go => sub { $b->{fn}{ret} = 9; 7 }); my $f = $f{go}; sub w { "@_" } my $c = 1; if ( $c and my $why = w( $b->{root} // $b->{fn}{ret}, $f->() ) ) { print "$why\n" }
EOP
unlike producer_stderr(), qr/GAP:/, q{X // Y inside a condition: built};
graph_of(<<'EOP');
package O { sub new { bless {n => 0}, shift } sub func { my ($s, $x) = @_; $s->{n}++; $s->{cb}->($x) if $s->{cb}; return { name => "f$x" } } } my $b = O->new; my %sub = (b => 1, a => 2); my @fns; push @fns, [ $_, $b->func( $sub{$_} )->{name} ] for grep { $sub{$_} } sort keys %sub; print join(',', map { "@$_" } @fns), "\n";
EOP
unlike producer_stderr(), qr/GAP:/, q{$_ beside a method call: built};

# (a sprintf's argument a later one does store is refused still)
graph_of(<<'EOP');
my %h = (a => 1); sub st { $h{a} = 8; 'x' } print sprintf('%s %s', $h{a}, st()), "\n";
EOP
like producer_stderr(), qr/GAP: a sprintf argument a later argument/, q{a sprintf's argument stored by a later one: refused by name};

done_testing;
