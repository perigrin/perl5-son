# ABOUTME: The rules on a list's items, which perl hands on as SVs, answer in C as their Perl subs do,
# ABOUTME: over a program that spells each shape they tell apart: the Perl is the port's answer key.
use v5.42.0;
use Test::More;
use B ();
# (compiled before B::SoN, which keeps perl's peephole pass from what comes after it: a multideref, a gvsv)
our ( $G, @GA, %GH );
sub signed_reads_deep ( $x, @r ) { no warnings; $G = 2; $GH{a} = 1; return $_[0][1] }
sub reads_a_global ( $x, @r ) { my $y = sprintf( '%d %d', $G, $x ); substr( $x, 0, 1 ) = $G; substr( $x, 0, 1, $G ); return join( $y, $G, $x ) }
use B::SoN ();
use lib 't/lib';
use InPerl ();
use SoN::IR::NodeFactory ();
use SoN::IR::Stamp ();

no warnings qw(void once uninitialized redefine experimental::args_array_with_signatures experimental::class);
use feature 'class';
class Made { field $a :param = 1; }

sub lv : lvalue { $G }
sub plain { return $_[0] . $_[1] }
sub known { return 1 }
sub stores_g { $G = 5; return $_[0] }
sub stores_arg { $_[0] = 1; return }
sub matches { "a" =~ /(a)/; return $_[0] }
sub signed ( $x, @r ) { return $x }
sub signed_stores ( $x, @r ) { $GH{a} = 1; $G = 2; return $x }
sub signed_reads ( $x, @r ) { $G = 2; $GH{a} = 1; return $_[0] }
sub signed_shifts ( $x, @r ) { $G = 2; $GH{a} = 1; return shift }
sub signed_then_stores ( $x, @r ) { $_[0] = 1; return $x }

my %program = (
    'an :lvalue sub or method' => sub ( $s, $h ) { plain( lv(), $G = 1 ); plain( known(), $G = 1 ); plain( $s->lv, $G = 1 ); plain( $s->known, $G = 1 ); plain( $s->(), $G = 1 ) },
    'values'                   => sub ( $s, $h ) { plain( ( values %$h ), $s = 1 ); plain( ( values %$h ), $h->{a} = 1 ); my %m; plain( ( values %m ), $s = 1 ); plain( ( values %m ), $m{a} = 1 ) },
    'a ?: beside a push'       => sub ( $s, @a ) { my @l; plain( ( $s ? @a : @l ), push( @a, 1 ) ); plain( ( $s ? @a : @l ), $a[0] = 1 ); plain( ( $s ? $a[0] : @l ), push( @a, 1 ) ) },
    'a ?: of a call'           => sub ( $s, @a ) { plain( ( $s ? known(1) : $a[0] ), $a[0] = 1 ); plain( ( $s ? lv() : $a[0] ), $a[0] = 1 ) },
    'a match in a block'       => sub ($s) { plain( $1, do { my $x = 1; $s =~ /a/; $x } ); plain( $1, $s =~ /a/ ); plain( "$1", $s =~ /a/ ) },
    'taken out, no reference'  => sub ( $s, @a ) { plain( shift(@a), $s->() ); plain( pop(@a), $s = 1 ) },
    'taken out, a reference'   => sub ( $s, @a ) { my $r = \$s; plain( shift(@a), $s->() ); plain( pop(@a), $s = 1 ) },
    'an index and a push'      => sub ( $s, @a ) { plain( $a[0], push( @a, 1 ) ); plain( $a[-1], push( @a, 1 ) ); plain( $a[$s], push( @a, 1 ) ); plain( $a[0], shift @a ); plain( @a, push( @a, 1 ) ) },
    'its own arguments'        => do { no feature 'signatures'; sub { my $s = 1; plain( @_, $s->() ); plain( @_, shift(@_) ); plain( @GA, $s->() ) } },
    'a folded range'           => sub ($s) { plain( ( 1 .. 3 ), $s->() ); plain( ( 1 .. $s ), $s->() ) },
    'a hash to a sub'          => sub ( $s, %h ) { $_->( %GH ), plain(%GH), signed(%GH), signed_stores(%GH), signed_reads(%GH), signed_shifts(%GH), signed_reads_deep(%GH), stores_g(%GH) for $s; plain( %GH, $GH{a} = 1 ); plain( %h, $h{a} = 1 ) },
    'a hash assigned to'       => sub ($s) { my $x; ( %GH, $GH{a} ) = ( 1, 2 ); ( $GH{b}, %GH ) = ( 1, 2 ); return ( %GH, $GH{a} = 1 ) },
    'a list assignment'        => sub ( $x, $y, @a ) { stores_arg( ( $x, $y ) = ( 1, 2 ) ); known( ( $x, $y ) = ( 1, 2 ) ); known( $x, ( ( $x, $y ) = ( $y, $x ) ) ); known( $x, ( ( $x, $y ) = ( 3, 4 ) ) ); known( $x, @a = ( $x, $y ) ); $x->( ( $x, $y ) = ( 1, 2 ) ) },
    'through a reference'      => sub ( $r, $s ) { stores_arg($$r); known($$r); stores_g($$r); signed($$r); signed_stores($$r); signed_reads($$r); signed_then_stores($$r); $s->($$r); known( $$r, $G = 1 ); signed( $$r, $G = 1 ) },
    'a match in the callee'    => sub ( $r, $s ) { matches($1); known($1); signed($1); signed( $1, $s =~ /a/ ); $s->($1); known( $1, $s =~ /a/ ); matches( $s ? $1 : 1 ) },
    'a read-only value'        => sub ( $r, $s ) { stores_arg( !$s ); known( !$s ); $s->( defined $r ); stores_arg( $s ? !$r : 1 ) },
    'a class made'             => sub ( $r, $s, %h ) { Made->new( a => $$r ); Made->new( a => $$r, b => ( $$r = 1 ) ); Made->new(%GH); Made->new( %GH, $GH{a} = 1 ) },
    'a ?: of places'           => sub ( $r, $s ) { my ( $x, $y ); $s->( $r ? $x : $y ); stores_g( $r ? $x : $y ); stores_g( $r ? $G : $y ); known( $r ? $G : $y ); stores_g( $r ? $G : \$y ); my $c = sub { $x }; $s->( $r ? $x : 1 ) },
    'no capture'               => sub ( $r, $s ) { known( $0, $s =~ /a/ ); known( $10, $s =~ /a/ ); known( $&, $s =~ /a/ ); known( $+, $s =~ /a/ ); matches($0) },
    'operands and targets'     => sub ( $x, $y, @a ) { substr( $x, 0, 1, 'a' ); substr( $x, 0, 1 ) = $y; $y = substr( $x, $y, 1 ); $y = substr( $x, 1 ); $x += $a[0]; $a[0] .= "$x$y"; $G = $x; $a[0] = $y; $y = sprintf( '%s%s', $x, $G ) . join( $x, $y, $G, $a[0] ); printf( '%s', $x, $a[1] ); $y = sprintf( '%d %d %d', $x, $G, $a[0] ); print( $x, $a[1], $G ); push( @a, $x, $y ); $x = $x + $y; $x = $y . $G . $x },
    'a global read'            => \&reads_a_global,
    'alternatives'             => sub ( $r, $s ) { known( $s ? $G : ( $G = 1 ) ); known( ( $s || $r ), $s = 1 ); known( ( $G // 1 ), $G = 2 ); known( $s && ( $G, $G = 3 ) ); known( ( ( $r ? ++$G : 1 ), 2 ), $G = 3 ) },
    'a list in a do'           => sub ( $r, $s ) { known( do { $r = 1; ( $G, $G = 2 ) } ); known( do { ( $s, $s = 2 ) }, 3 ); known( ( do { my $q = 1; $G } ), $G = 2 ); known( ( do { my $q = 1; $G } ), do { $G = 2; 3 } ); known( $G, do { $G = 2; 3 } ); known( ( $G // 1 ), do { $G = 2; 3 } ); known( scalar( $r, $G ), $G = 2 ) },
    'grep, and s///r'          => sub ( $r, $s, @a ) { known( ( grep { $_ } @a ), $a[0] = 1 ); known( ( grep { $_ } $s ), $s = 1 ); known( ( grep { $_ } $s ), $r = 1 ); known( $s =~ s/a/b/r, $s = 1 ); known( ( $s //= 1 ), $s = 2 ) },
);

my $T    = 'SoN::FromOptree';
my @subs = qw(_operands_read _capture_var _call_may_return_alias _later_may_store_sv _refuse_list_stored_later _refuse_moved_handed_on _refuse_hash_values_stored _refuse_args_handed_on);
my %perl = map { $_ => $SoN::XS::PERL{"${T}::$_"} } @subs;
ok( $perl{$_}, "$_ is ported" ) for @subs;

sub answer ( $f, @a ) { my @r = eval { $f->(@a) }; return "dies: $@" if $@; return join ' ', scalar( $f->(@a) ) // 'undef', @r }

# A simulated stack that holds $h, bound to a literal of the key `held`.
my $factory = SoN::IR::NodeFactory->new;
my $string  = sub ($v) { $factory->make( 'Constant', value => $v, const_type => 'string', stamp => SoN::IR::Stamp->new( type => 'Str' ) ) };
sub sim_with ( $name, @in ) {
    my $sim = SoN::FromOptree::StackSim->new( control => $factory->make('Start') );
    $sim->define( $name, $factory->make( 'HashLiteral', inputs => \@in, stamp => SoN::IR::Stamp->new( type => 'Hash' ) ) );
    return $sim;
}

my %said;
sub alike ( $f, $what, @a ) {
    my $want = InPerl::in_perl( sub { answer( $perl{$f}, @a ) } );
    my $got  = answer( $T->can($f), @a );
    $said{$f}{$want}++;
    is( $got, $want, "$f: $what" ) if $got ne $want;
    return;
}
my @unknown = { loc => 'U', key => '*', reshape => 0 };
my @moving  = { loc => 'R:array', key => '*', reshape => 1 };
for my $what ( sort keys %program ) {
    my $cv = B::svref_2object( $program{$what} );
    for my $o ( SoN::FromOptree::_subtree_ops( $cv->ROOT ) ) {
        alike( _operands_read      => $what, $o ) if $o->flags & B::OPf_KIDS;
        alike( _capture_var        => $what, $cv, $o );
        alike( _later_may_store_sv => $what, $cv, $o, [ SoN::FromOptree::_later_siblings($o) ] );
        next unless $o->flags & B::OPf_KIDS;
        my @k = SoN::FromOptree::_operand_kids($o);
        alike( _later_may_store_sv => $what, $cv, SoN::FromOptree::_strip_null( $k[$_] ), [ @k[ $_ + 1 .. $#k ] ] ) for 0 .. $#k;
        alike( _refuse_list_stored_later => $what, $cv, \@k, @$_ ) for [], [ { map { ( ${ SoN::FromOptree::_strip_null($_) } => 1 ) } @k } ];
        alike( _refuse_moved_handed_on   => $what, $cv, \@k, @$_ )
            for [], [ arrays => 1 ], [ arrays => 1, report => 1 ], map { ( [ arrays => 1, snap => 1, after => $_ ], [ arrays => 1, hash_cells => 1, after => $_ ] ) } \@unknown, \@moving;
        alike( _refuse_moved_handed_on => $what, $cv, [$_], arrays => 1, snap => 1, after => \@moving ) for @k;
        alike( _refuse_hash_values_stored => $what, $cv, \@k, @$_ ) for [], [ \@unknown ],
            [ [ { loc => 'N:%main::GH', key => 'held', reshape => 0 } ], sim_with( '%main::GH', $string->('held'), $string->('x') ) ],
            [ [ { loc => 'N:%main::GH', key => 'new',  reshape => 0 } ], sim_with( '%main::GH', $string->('held'), $string->('x') ) ],
            [ [ { loc => 'N:%main::GH', key => 'new',  reshape => 0 } ], sim_with('%main::GH') ];
        next unless $o->name eq 'entersub';
        alike( _call_may_return_alias => $what, $cv, $o );
        alike( _refuse_args_handed_on => $what, $cv, $o );
    }
}
cmp_ok( scalar keys $said{$_}->%*, '>', 1, "$_ has more than one thing to say" ) for @subs;
note "$_ says ", join ' | ', map { s/\n//r } sort keys $said{$_}->%* for @subs;
done_testing;
