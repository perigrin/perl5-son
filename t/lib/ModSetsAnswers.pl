# ABOUTME: Asks SoN::FromOptree::ModSets everything the walker asks it, of every op of real and
# ABOUTME: spelled-out code, and prints the answers: run with SON_PP=1 and without, they agree.
use v5.42.0;
no warnings;
use B ();
use B::SoN ();
use SoN::FromOptree::ModSets ();

# (CHALK'S OWN MODULES, where there is a checkout: what the producer is for, and none of it the producer's)
my @CHALK = qw(Chalk::Bootstrap::Earley Chalk::Bootstrap::Semiring::Precedence Chalk::Regex::Graph Chalk::IR::Graph Chalk::Target::LLVM::Builder::Variables Chalk::MOP);
@CHALK = () unless $ENV{SON_CHALK} && -d "$ENV{SON_CHALK}/lib";
for my $m (@CHALK) { local @INC = ( "$ENV{SON_CHALK}/lib", @INC ); require( $m =~ s{::}{/}gr . '.pm' ) }
our ( $G, @G, %G, $R, @ISA );
my ( $fs, @fa, %fh ) = (1);
sub spell_stores ( $s, $h, @a ) {
    my ( $x, @l, %m ); $x = 1; $G = 2; @l = @a; @G = (1); %G = ( a => 1 ); $l[0] = 1; $l[-1] = 2; $l[$x] = 3; $G[1] = 1; $G[-2] = $s;
    $h->{k} = 1; $h->{$s} = 1; $h->{a}{b}[2] = 1; $G{a} = 1; $G{$s}{z} = 1; $R->[1] = 1; $$h = 1; @$h[ 1, 2 ] = (); @$h{qw(a b)} = (); @m{qw(a b)} = @a;
    $_ = 1; chomp; chomp $x; chomp @l; chop %m; $x++; --$h->{n}; $x .= 'a'; $x += $s; $x .= "$s-$x"; $l[0] .= 'z'; $x = $s . 'q'; my $n = $x + 1; $n = $x * 2;
    $s =~ s/a/b/; ( my $r = $s ) =~ s/a/b/r; $_ = $s =~ s/a/b/r; s/x/y/; $s =~ tr/a/b/; tr/a/b/; $h->{k} =~ tr/a/z/; $h->{k} =~ s/a/b/; $G =~ tr/a//;
    substr( $s, 0, 1, 'Q' ); substr( $s, 0, 1 ) = 'R'; vec( $s, 0, 1 ) = 1; pos($s) = 0; $#l = 1; $#G = 0; $#{$h} = 2;
    push @l, 1; unshift @$h, 1; pop @G; shift; shift @l; splice @l, 0, 1; splice @{ $h->{q} }, 1; delete $m{a}; delete $h->{x}{y}; delete @G{qw(a b)}; delete local $G{a};
    undef $s; undef @l; undef %$h; undef $h->{u}; @l = sort @l; @l = reverse @l; @l = split /,/, $s; @G = split /,/, $s; my @new = split ' ', $s;
    read STDIN, $x, 1; open my $fh, '<', $s; ( $x ? $s : $G ) = 1; ( $x, $l[0], $G ) = @a; local $_ = 1; local $G = 1; local $G{a} = 1; local @G = @a;
    ${ \$x } = 1; my $ref = \$n; $$ref = 2; my $p = \@l; push @$p, 2; ( $h->{k} //= 1 ); $x ||= $h; $l[1] &&= 2; $s x= 2; ${^WARNING_BITS} .= '';
    return $x;
}
sub spell_loops ( $h, @a ) {
    my ( @l, %m, $i ); for my $x (@a) { $x = 1 } for my $x ( @l, $G, @$h ) { $x .= 1 } for $G (@l) { $G++ } for (@l) { s/a/b/ } for (@$h) { print } for my $x ( values %m ) { $x = 1 }
    my @o = map { $_ => 1 } @a; @o = map { s/a//; $_ } @l; @o = grep { $_++ } @$h; for my $x ( spell_copy(1) ) { $x = 2 } for my ( $k, $v ) (%m) { $v = 1 } for my $x (@l) { spell_args($x) } return @o;
}
sub spell_args { $_[0] = 1; $_[1]{a} = 2; my $x = $_[2]; shift; $_[0]++; return $x }
sub spell_copy ($x) { return $x }
sub spell_share { &spell_args; goto &spell_copy if $_[0]; &spell_args( 1, 2 ); return }
sub spell_file { $fs = 1; push @fa, 1; $fh{a} = $fa[0]; return sub { $fs++; $fa[1] = 2; spell_file() } }
sub spell_calls ( $o, $c, @a ) {
    my $f = \&spell_args; my $x = 1; my %h; $f->($x); $c->($x); $o->run($x); $o->can('x'); $o->$c(1); spell_args( $x, $h{a}, $a[0], $o->{q}, @a, %h ); my $w; $w = sub { $w->(1) if $x-- }; $w->();
    my $z = 'spell_args'; no strict 'refs'; &$z(1); K->run($x); eval 'x()'; tie my @t, 'K'; my sub inner ($q) { $G[0] = $q } inner(2); spell_calls( $o, $c ) if $x; return spell_share( $x, 1 );
}
sub spell_places ( $h, $i, @a ) {
    my ( @l, %m, $y ); my $r = \@l; my $s = sub { $m{a} };
    return $l[0], $l[$i], $l[-1], $m{a}, $m{$i}, $h->{a}{b}, $h->[1][$i], $$h{x}, $h->{a}[0]{$i}, $G[0], $G{a}, $G{a}[1], $_[0], $_[1]{a}, $R->{x}, $$R[0]{y}, $a[0], ${ $h->{a} }{b}, $fa[0], $fh{x}, $o::p{q}, $y->[0], &{ $h->{c} }(1)->[2], "$h->{a}$l[1]";
}
sub loc_elem { local $G{a} = 1; return } sub loc_all { local %G; local $R; return } sub loc_ref { local $G{a} = 1; my $r = \$_[0]; return $r } sub loc_deep { loc_ref( $_[0] ); return loc_all() }
sub loc_calls { my $o = shift; loc_elem( $G{a} ); loc_all( $G{a}, $R ); loc_ref( $G{a} ); loc_deep( $G{a} ); loc_elem($R); loc_all($o); $o->( $G{a} ); return }
package K { sub run ( $self, $v ) { $self->{v} = $v; $self->more; $_[0] = 1; return } sub more ($self) { $main::G{more} = 1; $self->{l}[1] = 2 } sub TIEARRAY { bless [] } }
use experimental 'class';
class KC { field $n = 0; field @l; method bump ($by) { $n += $by; push @l, $by; $self->note($n); return $n } method note ($v) { $l[0] = $v; $main::R = $v } }

my $M = 'SoN::FromOptree::ModSets';
my ( %cv_name, %op_name, @cvs );
sub named ( $code, $name ) { my $cv = B::svref_2object($code); return if $cv_name{$$cv}; $cv_name{$$cv} = $name; push @cvs, $cv if ${ $cv->ROOT }; return }
{   no strict 'refs';
    for my $p ( qw(main K KC), @CHALK ) {
        # (`\&`, not the glob: perl keeps a sub in the stash as a bare code ref too)
        named( \&{"${p}::$_"}, "${p}::$_" ) for grep { !/::\z/ && defined &{"${p}::$_"} } sort keys %{"${p}::"};
    }
}

# An answer as text: an op or sub by what it was named above, an address in a location too.
sub text ($v) {
    return 'undef' if !defined $v;
    return $v =~ s/\AL:(.):(\d+):/"L:$1:" . ( $cv_name{$2} \/\/ 'a sub' ) . ':'/er if !ref $v;
    return $cv_name{$$v} // 'a sub' if ref $v eq 'B::CV';
    return $op_name{$$v} // 'op ' . $v->name if $v isa B::OP;
    return ref($v) if ref($v) =~ /\AB::/;
    return '{' . join( ',', map { "$_=" . text( $v->{$_} ) } sort keys %$v ) . '}' if ref $v eq 'HASH';
    return '[' . join( ',', map { text($_) } @$v ) . ']';
}
sub ask ( $about, $name, @a ) {
    my @r = eval { $M->can($name)->(@a) };
    # (a summary is in the order of its spelling, a sub's address in it: another order each run)
    my @said = map { text($_) } $name eq 'summary' && !$@ ? $r[0]->@* : @r;
    @said = sort @said if $name =~ /\A(?:summary|(?:op|subtree|callee)_effects)\z/;
    say "$about $name: ", $@ ? 'dies ' . $@ =~ s/ at .*//sr : join ' ', @said;
    # (where one value is wanted: an array returned is its count. A list of effects is asked only whether it has any)
    return @r if $@ || $name eq 'summary';
    my $one = $M->can($name)->(@a);
    say "  as one: ", $name =~ /_effects\z|\A_stores\z/ ? ( $one ? 'some' : 'none' ) : text($one);
    return @r;
}
my @named_loc = ( { loc => 'U', key => '*', reshape => 0 }, { loc => 'R:hash', key => 'a', reshape => 0 }, { loc => 'R:array', key => '*', reshape => 1 }, { loc => 'P', key => 0, reshape => 0 },
    { loc => 'R:scalar', key => '*', reshape => 0 }, { loc => 'N:$main::_', key => '*', reshape => 0 }, { loc => 'N:@main::G', key => -2, reshape => 0 }, { loc => 'F:@l', key => 0, reshape => 0 } );
for my $cv (@cvs) {
    my $who = $cv_name{$$cv};
    my ( @ops, @q ) = ();
    @q = ( $cv->ROOT );
    while ( my $o = shift @q ) { push @ops, $o; $op_name{$$o} = "$who#$#ops " . $o->name; if ( $o->flags & 4 ) { for ( my $k = $o->first; $$k; $k = $k->sibling ) { push @q, $k } } }
    my ( @places, @effects );
    for my $keep ( 0, 1 ) {
        local $SoN::FromOptree::ModSets::KEEP_OWN = $keep;
        for my $o (@ops) {
            my $at = $op_name{$$o} . ( $keep ? ' keep' : '' );
            push @effects, ask( $at, '_stores', $cv, $o );
            my $n = $o->name;
            if ( $n =~ /\A(?:pad[sah]v|rv2[sah]v|gvsv|[ah]elem|aelemfast(?:_lex)?|multideref|substr|cond_expr|list|null|[ah]slice)\z/ ) {
                ask( $at, '_target_effects', $cv, $o, $_ ) for qw(whole elems);
                ask( $at, 'stores_var', $cv, $o, 'p' . $o->targ );
            }
            if ( $n =~ /\A(?:[ah]elem|aelemfast(?:_lex)?|multideref)\z/ ) { push @places, grep { defined } ask( $at, 'place', $cv, $o ) }
            if ( $n =~ /\A(?:pad[ah]v|rv2[ah]v)\z/ ) { ask( $at, '_container', $cv, $o ); push @places, grep { defined } ask( $at, 'aggregate_place', $cv, $o ) }
            if ( $n eq 'const' ) { ask( $at, '_const_key', $cv, $o ) }
            if ( $n =~ /\Apad/ ) { ask( $at, '_lex', $cv, $o->targ ); ask( $at, 'array_place', $cv, $o->targ ) }
            if ( $n =~ /\A(?:entersub|goto|entereval|require|tie)\z/ ) {
                ask( $at, $_, $cv, $o ) for qw(_site callee_effects call_stores_through_args stores_invocant arg_stored_by_call _returns_copies);
                ask( $at, 'arg_localized_by_call', $cv, $o, @$_ )
                    for [1], [0], [ 1, 1 ], [ 1, 0, 'N:$main::_' ], [ 1, 0, qr/\AN:\$/ ], [ 0, 1, qr/\AL:/ ];
            }
            ask( $at, $_, $o ) for qw(_is_call _is_local);
            if ( $n =~ /\A(?:lineseq|entersub|leaveloop|enteriter|sassign|mapwhile)\z/ ) { push @effects, ask( $at, $_, $cv, $o ) for qw(op_effects subtree_effects own_effects) }
            if ( $n =~ /\A(?:lineseq|enteriter|entersub)\z/ ) { ask( $at, 'stores_loc', $cv, $o, $_ ) for 'N:$main::_', 'U', map { $_->{loc} } ( SoN::FromOptree::ModSets::_stores( $cv, $o ), grep { ref eq q{HASH} } @effects > 3 ? @effects[ -3 .. -1 ] : () ) }
        }
        push @effects, ( ask( $who, 'summary', $cv ) )[0]->@*;
    }
    # what each place says to each effect alone, and to all
    my %one; @effects = sort { text($a) cmp text($b) } grep { !$one{ text($_) }++ } @effects, @named_loc;
    @places = grep { !$one{ text($_) }++ } @places;
    $#places = 60 if @places > 60; $#effects = 120 if @effects > 120;
    for my $p (@places) { ask( text($p) . ' <- ' . text($_), 'conflict', $p, [$_] ) for @effects; ask( text($p), 'conflict', $p, \@effects ); ask( text($p), 'conflict', $p, [] ) }
}
