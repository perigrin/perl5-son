# ABOUTME: Where a program can see a value go (a DESTROY), its wire has a ScopeDrop at each place
# ABOUTME: perl gives a variable's or a temporary's value up, in perl's order; elsewhere it has none.
use v5.42;
use Test::More;
use File::Temp qw(tempfile);
use lib 'lib';
use SoN::Wire;
use SoN::MOP::Type;
use Sereal::Decoder;

my $INC = join ' ', map { "-I$_" } @INC;
my $G   = 'package G { sub new ($c, $n) { return bless { n => $n }, $c } sub n ($s) { return $s->{n} } sub DESTROY ($s) { print $s->{n} } } ';

# nodes($src, $sub) -> the nodes of the graph of $sub, by id
sub nodes ( $src, $sub = 'main::__PROGRAM__' ) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; no warnings; $src\n";
    close $fh;
    my $bytes = qx($^X $INC -MO=-q,SoN,sereal $pl 2>/dev/null);
    my $w     = eval { SoN::Wire::by_name( Sereal::Decoder->new->decode($bytes) ) } or return {};
    return { map { ( $_->{id} => $_ ) } $w->{methods}{$sub}{nodes}->@* };
}

# drops($src, $sub) -> what each ScopeDrop names, as the chain has them: the
# number its object was made with, or the kind of node (^: left to the
# caller's statement; .: where what a callee left to this statement goes)
sub drops ( $src, $sub = 'main::__PROGRAM__' ) {
    my $n = nodes( $src, $sub );
    return 'no wire' unless %$n;
    my $far = sub ( $id, $seen = {} ) {    # how far down the chain
        my $x = $n->{$id} or return 0;
        return $seen->{$id} //= 0 unless !exists $seen->{$id};
        $seen->{$id} = 0;
        my @up = $x->{op} eq 'Phi' ? $x->{inputs}->@* : grep { defined } $x->{mem_in};
        my $most = 0;
        for my $u (@up) { my $d = __SUB__->( $u, $seen ); $most = $d if $d > $most }
        return $seen->{$id} = $most + 1;
    };
    my @d = sort { $a->[0] <=> $b->[0] || $a->[1]{id} <=> $b->[1]{id} } map { [ $far->( $_->{id} ), $_ ] } grep { $_->{op} eq 'ScopeDrop' } values %$n;
    return join ' ', map { sub ($d) {
        my $v = $n->{ $d->{inputs}[0] // return '.' };
        my ($made) = grep { $_->{op} eq 'Constant' && ( $_->{fields}{value} // '' ) =~ /\A\d\z/ } map { $n->{$_} // () } ( $v->{inputs} // [] )->@*;
        ( $made ? $made->{fields}{value} : $v->{op} ) . ( $d->{fields}{handed_on} ? '^' : '' );
    }->( $_->[1] ) } @d;
}

is drops( $G . '{ my $g = G->new(1); print "a" } print "b";' ), '. 1', 'a `my` at the end of its block';
is drops( $G . '{ my $g = G->new(1); my $h = G->new(2); print "a" } print "b";' ), '. . 2 1', 'two, the last made first';
is drops( $G . '{ my $n = 5; my $s = "x$n"; print $s } print "b";' ), '', 'none for a number or a string';
is drops( $G . 'my $g = G->new(1); $g = G->new(2); print "a"; $g = undef; print "b";' ), '. 1 . 2', 'the value an assignment replaces';
is drops( $G . 'print G->new(1)->n, "a"; print "b";' ), 'Call . 1', 'a temporary, as its statement ends';
is drops( $G . 'sub show ($g) { print $g->n } show( G->new(1) ); show( G->new(2) ); print "b";' ), '. 1 . 2', 'an argument, as its statement ends';
is drops( $G . 'for my $i ( 1 .. 2 ) { my $g = G->new(7); print "a" } print "b";' ), '. 7', 'a `my` of a loop body, on each pass';
is drops( $G . 'my $c = $ENV{X}; if ($c) { my $g = G->new(1); print "a" } else { my $g = G->new(2); print "c" } print "b";' ), '. . 1 2', 'a `my` of each arm';
is drops( $G . 'for my $i ( 1 .. 2 ) { my $g = G->new(7); next if $i == 1; print "a" } print "b";' ), '. 7 Phi', 'on a `next`, which leaves nothing for the end';
is drops( $G . 'sub f { my $g = G->new(1); print "f"; return 5 } f();', 'main::f' ), '. 1', 'at a return';
is drops( $G . 'sub f { my $g = G->new(1); for my $i (1) { my $h = G->new(2); return 5 } } f();', 'main::f' ), '. . 1 2 1',
    'a return out of a loop: the inner scope first (and one at the end of the sub)';
is drops( $G . 'sub f { print "f"; return G->new(1)->n } f();', 'main::f' ), '. 1^ 1^', 'a temporary of a return: the caller\'s statement ends it (and where the call dies)';

is drops( $G . 'my $x = G->new(1); $x &&= 0; print "b";' ), '. 1 0', 'what an `&&=` replaces, on the way that stores';
is drops( $G . 'for ( my $i = G->new(1)->n; $i < 3; $i++ ) { print "a" } print "b";' ) =~ s{ Phi.*}{}r, '. 1', 'a temporary of a loop\'s first part, before the loop';
is drops( $G . 'sub f { return G->new(1)->n } sub g { return f() + 1 } g();', 'main::g' ) =~ s/\s.*//r, '.', 'what a callee handed on, as this sub is left';
is drops( $G . 'my %h = ( a => G->new(1) ); delete local $h{a}; print "b";' ) =~ /\A\.? ?1/ ? 'gone' : 'kept', 'kept', 'what a `local` at the file\'s level holds back: not where it stands';

# `undef @k` stores into the array: whoever else holds it sees it empty.
is scalar( grep { $_->{op} eq 'EntryWrite' } values nodes('our @k = (3); undef @k; print "@k";')->%* ), 2, '`undef @k` of a package\'s is a store';
is scalar( grep { $_->{op} eq 'Assign' } values nodes('my @k = (3); sub f { print "@k" } undef @k; f();')->%* ), 2, '... and of a `my` a sub shares';
is_deeply nodes('our @k = (3); my $x = undef @k; print "@k";'), {}, '`my $x = undef @k`, which perl 5.44 takes for `undef $x`, is refused';

my $plain = 'package G { sub new ($c, $n) { return bless { n => $n }, $c } } { my $g = G->new(1); print "a" } my $h = G->new(2); $h = undef; print "b";';
is drops($plain), '', 'no DESTROY, no ScopeDrop';
done_testing;
