# ABOUTME: A list assign whose targets or value are a class's fields: a field array's elements go one to each scalar,
# ABOUTME: a field is given its value by place, and a read before it keeps the old one. Deparsed, each prints as perl does.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Deparse;

my @src = (
    'class N { field $a = 1; field @l = (5, 6); method m () { my ($x, $y); ($x, $a, $y) = @l; my $z = $a; return "$x$a$z" . ($y // "u") . "@l" } } print N->new->m, "\n";',
    'class N { field $a = 1; field @l = (5, 6); method m () { ($a, @l) = (@l, $a); return "$a@l" } } print N->new->m, "\n";',
    'class N { field $a = 1; method m () { ($a) = (6); my $z = $a; $a = 3; return "$a$z" } } print N->new->m, "\n";',
    'class N { field $a = 1; field $c; method m () { ($c, $a) = (5, 6); my $z = $a; ($c, $a) = (7, 8); return "$a$z" } } print N->new->m, "\n";',
    'class N { field @l = (5, 6); method m () { my ($x, $y) = @l; return "$x$y" } } print N->new->m, "\n";',
    'class N { field $a = 1; field @l = (5, 6); method m () { my $x; ($x, $a) = @l; return "$x$a" } } print N->new->m, "\n";',
    'class N { field $a = 1; method m () { my @l = (5, 6); my $x; ($x, $a) = @l; return "$x$a" } } print N->new->m, "\n";',
    'class N { field $a = 1; field $b = 2; method m () { ($a, $b) = ($b, $a); return "$a$b" } } print N->new->m, "\n";',
    'class N { field @l = (5, 6, 7); method m () { my ($x) = @l; my ($p, $q) = @l; push @l, 8; my $n = () = @l; return "$x$p$q$n" } } print N->new->m, "\n";',
    'class N { field %h = (a => 1); method m () { my ($k, $v) = %h; $h{a} = 2; return "$k$v" } } print N->new->m, "\n";',
    'class N { field @l = (5, 6); method m ($r) { my ($x, $y, $z) = (@l, @$r); return "$x$y$z" } } print N->new->m([1]), "\n";',
    'our @g = (5, 6); our $s = 1; sub m1 { my $z = $s; ($s, @g) = (@g, 3); return "$z$s@g" } print m1(), "\n";',
);
for my $src (@src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh qq{use v5.42; use experimental "class"; no warnings; $src\n};
    close $fh;
    my $wire = qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null);
    my $text = eval { SoN::Deparse->new->render( Sereal::Decoder->new->decode($wire) ) };
    ok defined $text, "on the wire, and deparses: $src" or do { diag $@; next };
    my ( $oh, $out ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $oh $text;
    close $oh;
    is scalar qx(timeout 10 $^X $out 2>&1), scalar qx($^X $pl), $src;
}
done_testing;
