# ABOUTME: A sub installed by builtin::export_lexically is the package's own under a lexical name: a call of it
# ABOUTME: names Pkg::sub, as an Exporter import's does -- from the program, a named sub and a closure alike.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir( CLEANUP => 1 );
sub spew ( $f, $s ) { open my $fh, '>', "$dir/$f" or die $!; print $fh $s; close $fh; return "$dir/$f" }
spew( 'Lx.pm', <<'PM' );
package Lx;
use v5.42.0;
no warnings;
our $N;
sub import ( $class, @names ) {
    my %sub = ( bump => \&bump, twice => \&twice );
    builtin::export_lexically( $_ => $sub{$_} ) for @names;
    return;
}
sub bump ($by) { $N = $N + $by; return $N }
sub twice :prototype(&) ($c) { return 2 * $c->() }
1;
PM

# calls($src) -> ( the names every Call on the wire makes, sorted; stderr )
sub calls ($src) {
    my $f    = spew( 'p.pl', "use v5.42.0; use Lx qw(bump twice);\n$src" );
    my $json = qx($^X -I$dir -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err  = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    return ( [], $err ) unless length $json;
    my $m = Sereal::Decoder->new->decode($json)->{methods};
    return ( [ sort grep { /bump|twice/ } map { $_->{fields}{name} // $_->{name} // () }
        map { grep { ( $_->{op} // '' ) eq 'Call' } $_->{nodes}->@* } $m->@{ grep { !/\ALx::/ } keys %$m } ], $err );
}

for my $c (
    [ 'the program',         'print bump(3), "\n";',                                    ['Lx::bump'] ],
    [ 'a named sub',         'sub f { return bump(2) } print f(), "\n";',               ['Lx::bump'] ],
    [ 'an anonymous sub',    'my $f = sub { return bump(2) }; print $f->(), "\n";',     ['Lx::bump'] ],
    [ 'a sub within one',    'my $f = sub { my $g = sub { bump(1) }; $g->() }; print $f->(), "\n";', ['Lx::bump'] ],
    [ 'a block prototype',   'print twice { bump(4) }; print "\n";',                    [ 'Lx::bump', 'Lx::twice' ] ],
    [ 'a class\'s method',   'use experimental "class"; class K { method m { return bump(5) } } print K->new->m, "\n";', ['Lx::bump'] ],
) {
    my ( $what, $src, $want ) = @$c;
    my ( $got, $err ) = calls($src);
    is $got, $want, "$what: the call names the package's sub";
    unlike $err, qr/GAP/, "$what: nothing refused" or diag $err;
}
my ( undef, $err ) = calls('my $r = \&bump; print $r->(3), "\n";');
unlike $err, qr/GAP/, 'a reference to it: nothing refused';

done_testing;
