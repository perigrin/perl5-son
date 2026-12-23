# ABOUTME: Each producer sub ported to C answers as the Perl sub it stands in for, over every
# ABOUTME: op and every builtin name of real code: the Perl producer is the port's answer key.
use v5.42.0;
use Test::More;
use B ();
use B::SoN ();
use B::SoN::EffectTable ();
use lib 't/lib';
use InPerl ();

# The subs of $pkg ported, and the Perl sub each replaced.
sub ported ($pkg) { return { map { s/\A\Q$pkg\E:://r => $SoN::XS::PERL{$_} } grep { /\A\Q$pkg\E::\w+\z/ } keys %SoN::XS::PERL } }

# Every op of every sub loaded here (the producer's own: about 100,000).
my ( @OPS, @ROOTS, %SEEN );
sub ops_under ($o) {
    my @q = ($o);
    push @ROOTS, $o;
    while ( my $k = shift @q ) {
        push @OPS, $k;
        if ( $k->flags & B::OPf_KIDS ) { for ( my $c = $k->first; $$c; $c = $c->sibling ) { push @q, $c } }
    }
    return;
}
sub subs_of ($stash) {
    return if $SEEN{$stash}++;
    no strict 'refs';
    for my $name ( sort keys %{$stash} ) {
        if ( $name =~ /\A\w+::\z/ && $name ne 'main::' ) { subs_of( $stash . $name ); next }
        my $code = ref( \${$stash}{$name} ) eq 'GLOB' ? *{ ${$stash}{$name} }{CODE} : undef;
        my $root = $code && !$SEEN{$code}++ ? B::svref_2object($code)->ROOT : undef;
        ops_under($root) if $root && $$root;
    }
    return;
}
subs_of($_) for qw(B:: SoN:: Test::);
cmp_ok( scalar @OPS, '>', 50_000, 'enough ops to ask about' );

# An answer as text: a B object by its class and address.
sub text ($v) {
    return !defined $v ? 'undef' : ref($v) =~ /\AB::/ ? ref($v) . ' ' . $$v
         : ref $v eq 'HASH'  ? '{' . join( ',', map { "$_=" . text( $v->{$_} ) } sort keys %$v ) . '}'
         : ref $v eq 'ARRAY' ? '[' . join( ',', map { text($_) } @$v ) . ']' : "'$v'";
}
# (in both contexts: a Perl sub returning an array counts it where one value is wanted)
sub answer ( $f, @a ) { my @r = eval { $f->(@a) }; return "dies: $@" if $@; return join ' ', map { text($_) } scalar $f->(@a), @r }

sub same_over ( $pkg, $name, $asks, $spell ) {
    my $perl = ported($pkg)->{$name};
    unless ($perl) { fail("$pkg\::$name is ported"); return {} }
    my $xs = $pkg->can($name);
    isnt( $xs, $perl, "$pkg\::$name runs in C" );
    # (a Perl sub that calls itself asks itself, not the C)
    no strict 'refs'; no warnings 'redefine';
    local *{"${pkg}::$name"} = $perl;
    my ( @wrong, %answers );
    for my $ask (@$asks) {
        my ( $want, $got ) = ( answer( $perl, @$ask ), answer( $xs, @$ask ) );
        # (ops found by their address: in no order)
        $_ = join ' ', sort split / (?=B::)/ for $name eq '_find_loop_cycle' ? ( $want, $got ) : ();
        $answers{ $want =~ s/\d{6,}//r }++;
        push @wrong, $spell->(@$ask) . ": perl $want, C $got" if $want ne $got;
    }
    is( "@wrong[ 0 .. ( $#wrong > 4 ? 4 : $#wrong ) ]", '', "$name answers alike over " . @$asks );
    return \%answers;
}

subtest EffectTable => sub {
    my $T = 'B::SoN::EffectTable';
    my @names = map { [$_] } undef, '', 'no_such_op', 'overload_binop', 'reftype_of_ref', 'sub_defined', 'substr_left',
        map { B::ppname($_) =~ s/\App_//r } 0 .. B::opnumber('custom');
    my $name = sub ( $n, @rest ) { ( $n // 'undef' ) . " @rest" };
    same_over( $T, $_, \@names, $name )
        for qw(known faults effect writes reads_state on_chain reads_at_version is_version stores_operands reads_its_operands);
    same_over( $T, 'on_chain', [ map { [ @$_, lvalue => 1 ] } @names ], $name );
    is( join( ' ', $T->can('names')->() ), join( ' ', ported($T)->{names}->() ), 'names' );    # (`return sort` as one value is undefined)
    same_over( $T, 'format_stores', [ map { [$_] } '%n', '%%n', '%d', 'a%ln', '%2$n', '%-5hhn', '%%%n', '%', '', '%zn', '%vd%n', "%\n%n", '%lln', '%xn' ], sub ($f) { $f } );

    # (each op the module's own rules tell apart, spelled in code)
    no warnings qw(void once uninitialized);
    my $spelled = sub ( $s, $h, @a ) {
        $s =~ s/a/b/; ( my $r = $s ) =~ s/a/b/r; my $q = $s =~ s/a/b/r; $_ = 'x'; my $u = s/a/b/r; s/x/y/;
        $s =~ tr/a/b/; $s =~ tr/a//; my $v = $s =~ tr/a/b/r; tr/a/b/; $h->{k} =~ tr/a/z/; $h->{k} =~ s/a/b/;
        substr( $s, 0, 1, 'Q' ); substr( $s, 0, 1 ) = 'R'; my $w = substr $s, 1; vec( $s, 0, 1 ) = 1; pos($s) = 0;
        my $b = bless {}, 'K'; $b = bless $h, 'K'; my @l = (1) x 3; my $x = 'a' x 3; keys(%$h) = 8; my @k = keys %$h;
        for ( scalar @a, scalar(%$h), undef, exists $h->{a}, -e $s, wantarray, "a$s", $s . $x ) { my $z = $_ }
        $s .= "a$x"; $#a = 1; for ( substr $s, 1 ) { $_ = 1 } undef $s; return reverse @a;
    };
    ops_under( B::svref_2object($spelled)->ROOT );
    my $asks = [ map { [$_] } @OPS ];
    my $op = sub ($o) { $o->name . sprintf ' (flags %d, private %d)', $o->flags, $o->private };
    for my $f (qw(replaces_first bound_target subst_r_target pushes_new_value may_push_readonly)) {
        my $answers = same_over( $T, $f, $asks, $op );
        cmp_ok( scalar keys %{ $answers // {} }, '>', 1, "$f was asked what it says yes and no to" );
    }
};

# (in the main program, a `my` that runs once at most)
@OPS and my $told = 1;
$told = 2;
@OPS ? ( my $yes = 1 ) : ( my $no = 2 );
( $yes, $no ) = ( 3, 4 );

subtest FromOptree => sub {
    my $T = 'SoN::FromOptree';
    no warnings qw(void once uninitialized exiting);
    my $spelled = sub (@a) {
        OUTER: for my $x (@a) {
            for my $y (@a) { next OUTER if $x; last OUTER if $y; next if $y > 1; last if $y > 2; redo if $y > 3; redo OUTER if $y > 4 }
            INNER: while ( my $z = shift @a ) { next INNER if $z; { last INNER if $z > 1; next OUTER } die if $z; return 1 if $z > 2 }
            my $l = 'OUTER'; next $l if $x; do { last if $x } while $x; my @m = map { next if $_; $_ } grep { $_ } @a;
        }
        if ( $a[0] ) { my $c = 1; $c = 2; $c++ if $a[1]; my @l = 1; push @l, 2; @l = (); my %h; keys %h; $h{1} = 1 }
        my $p; $p = 5 if $a[2]; $p = 6; my $q; ( $q = 1 ) && ( $q = 2 ); ( my $q2 = $a[0] ) && $p; $q2 = 1 if $q2; $a[4] and my $q4 = 1; if ( $a[1] && ( my $q3 = $a[2] ) ) { $q3 .= "!" } $a[1] and my $r = 3; $r = 1; $a[1] ? ( my $s = 1 ) : ( my $t = 2 ); $s = 3; $t = 4;
        while ( $a[3] ) { $a[4] || ( my ( $u, @v ) = @a ); ( $u, @v ) = 1; my @w = split /,/, $a[1] if $a[0]; @w = split /,/, $a[1] }
        ( my $q5 = $a[0] ) || ( $p = 1 ); $p ? $p++ : $p--; $a[5] // ( $p = 2 );
        return;
    };
    ops_under( B::svref_2object($spelled)->ROOT );
    my $op = sub ($o, @rest) { $o->name . ' ' . join ' ', map { ref $_ ? $_->name : $_ } @rest };

    # (every 500th op of the producer, and all of the code above: as if a loop's body began there)
    my @own = map { my $r = $_; my @o; my @q = $r; while ( my $k = shift @q ) { push @o, $k; if ( $k->flags & B::OPf_KIDS ) { for ( my $c = $k->first; $$c; $c = $c->sibling ) { push @q, $c } } } @o } $ROOTS[-1];
    my @starts = ( @own, grep { state $n = 0; $n++ % 500 == 0 } @OPS );
    my $answers = same_over( $T, '_find_loop_cycle', [ map { ( [ $_, 0 ], [ $_, 1 ] ) } @starts ], $op );
    cmp_ok( scalar keys %$answers, '>', 100, 'cycles of many kinds' );

    $answers = same_over( $T, '_runs_only_after', [ ( map { my $a = $_; map { [ $a, $_ ] } @own } grep { state $n = 0; $n++ % 4 == 0 } @own ) ], $op );
    is( join( ' ', sort keys %$answers ), "'0' '0' '1' '1'", 'some run only after, some do not' );

    my @asks;
    for my $r ( B::main_root(), @ROOTS ) {
        my %t; my @q = $r;
        while ( my $k = shift @q ) { $t{ $k->targ } = 1 if $k->name =~ /\Apad/ && $k->targ; if ( $k->flags & B::OPf_KIDS ) { for ( my $c = $k->first; $$c; $c = $c->sibling ) { push @q, $c } } }
        push @asks, map { ( [ $r, $_, 0 ], [ $r, $_, 1 ] ) } grep { $$r == ${ $ROOTS[-1] } || $$r == ${ B::main_root() } || $_ % 41 == 0 } sort { $a <=> $b } keys %t;
    }
    $answers = same_over( $T, '_conditional_intros', \@asks, $op );
    note "they say: ", join " | ", sort keys %$answers;
    cmp_ok( scalar keys %$answers, '>', 3, '_conditional_intros has more than one thing to say' );

    # WHERE AN OP STANDS: its consumer, its siblings, the operands under it
    sub lvalue_elem : lvalue { $_[0]{a} } sub lvalue_list : lvalue { my @l = @_; @l }
    my $places = sub ( $s, $h, @a ) {
        for my $x ( $s, @a, ( $s ? $a[0] : $a[1] ), values %$h ) { $x = $x ? 1 : 2 }
        my @m = map { $_ + 1 } grep { $_ } @a, ( $s, 1 ); my @n = map { ; $_ => 1 } reverse sort @a;
        f0( $s, ( $a[0] || $a[1] ), ( $h->{x}, @a ), scalar(@a), "$s", $s ? $a[0] : 1 ); $s->m( $s, @a ); &f0( $s // 1 ); &f0; f0(); $s->();
        for my $e ( @{ $s->{list} }, @$s ) { push @$e, 1 } for ( @{ $s || [] } ) { $_ = 1 } for ( keys %{ $h->{x} }, values %{ $s ? $h : $s } ) { f0($_) }
        printf "%s %s", $a[0], ( $s and $a[1] ); my $v = $s + $a[0]; $v = $s . $a[0]; $v = length $s; $v = -$s; $v = sprintf '%s', $s ? $a[0] : $a[1];
        f0( $s += 1, $s .= 'x', ++$a[0], $s = 2, $h->{x} -= 1, index( $s, 'a' ) >= 0, rindex( $s, 'a' ) == -1, ( $s =~ /x/g ), my $new = 3 );
        for ( $s + 1 .. $a[0] + 1 ) { f0($_) } { local $_ = 1; local $h->{x} = 2; our ( @G, %G ); local ( $G[0], @G ) = 1; local $G{a} .= 'x'; for our $p ( $s + 1 ) { f0($p) } }
        f0( scalar( $s + 1 ), !$s, defined $s, undef, "a$s", exists $h->{x}, [], @{ $s->{l} }, @{ ; do { $s } }, \@{ $h->{x} }, keys @{ $h->{x} }, $s->@{ 0, 1 } ); my @sp = split /,/, $s; ( $a[1] ) = split /,/, $s;
        print( ( ( $s, $a[1] ), $a[2] ) ); return ( join( ',', $s, @a ), ( splice @a, 0, 1 ), \( $s, @a ), \$s );
    };
    ops_under( B::svref_2object($_)->ROOT ) for \&lvalue_elem, \&lvalue_list, $places;
    @own = SoN::FromOptree::_subtree_ops( $ROOTS[-1] );
    my @asked = ( ( map { SoN::FromOptree::_subtree_ops($_) } @ROOTS[ -3 .. -1 ] ), grep { state $n = 0; $n++ % 4 == 0 } @OPS );
    for my $f (qw(_strip_null _strip_null_up _aliasing_consumer _operand_consumer _later_siblings _is_call_argument_op _stores_its_targ _vivifies_a_foreach_list _entersub_args
                  _step_cases _is_a_local _op_whole_deref_may_die _op_reads_through_ref _readonly_off_the_wire _readonly_unmarked
                  _handed_on_leaves _copied_leaves _top_leaves _reread_by_consumer _assign_target _arg_place_target _scalar_gv_op _assigns_one_array _operand_kids_of_list)) {
        $answers = same_over( $T, $f, [ map { [$_] } @asked ], $op );
        cmp_ok( scalar keys %{ $answers // {} }, '>', 1, "$f has more than one thing to say" );
    }
    same_over( $T, '_flag_on', [ map { my $o = $_; map { [ $o, $_ ] } qw(OPpDEREF OPpLVAL_DEFER OPpMAYBE_LVSUB OPpLVAL_INTRO OPpSPLIT_LEX OPpTRUEBOOL OPpINDEX_BOOLNEG OPpTARGET_MY) } @asked ], $op );
    my $of = sub ($re) { [ map { [$_] } grep { ( $_->flags & B::OPf_KIDS ) && $_->name =~ $re } @asked, @OPS ] };
    same_over( $T, '_operands_read', [ map { [$_] } grep { $_->flags & B::OPf_KIDS } @asked ], $op );
    same_over( $T, '_operand_kids', [ map { [$_] } grep { $_->flags & B::OPf_KIDS } @asked ], $op );
    same_over( $T, '_alias_list_item_ops',       $of->(qr/\A(?:enteriter|mapstart|grepstart)\z/), $op );
    same_over( $T, '_entersub_args_and_invocant', $of->(qr/\Aentersub\z/),                        $op );
    same_over( $T, '_strip_null', [ [undef], [ $own[0]->sibling ] ], sub (@) { 'no op' } );
    my $lists = sub ($o) { $o->name eq 'list' || $o->name eq 'null' };
    same_over( $T, '_walk_subtree', [ [ $own[0]->sibling ], map { ( [$_], [ $_, $lists ] ) } @ROOTS[ -40 .. -1 ] ], $op );

    # WHAT A LOOP'S BODY MAY WRITE, a sub's array it takes elements from, and the cycles of the exec order
    my $writes = sub ( $s, $t, $u, @a ) {
        our ( $G, $H, @GA, %GH ); my ( %h, @b, $r, $x, $y );
        for my $i (@a) { chomp $i; $s = $i; $t .= $i; $u = $s + $t; my ( $p, $q, $w ) = @b; ( $x, $y ) = ( 1, 2 ); $r = \$x; push @b, $i; @b = (); $h{$i} = 1; $G = $i; $GA[0] = 1; @GA = ( 1, 2 ); %GH = () }
        for my $i (@a) { $i =~ s/a/b/; $i =~ tr/a/b/; $s =~ s/a/b/r; $t =~ s/x/y/ if $u; $u and $t =~ tr/x/y/; $x = $s =~ s/a/b/r; ( $y // 1 ) || s/q/r/ }
        for (@a) { s/a/b/; tr/a/b/; $_ = 1; $_ .= 'x'; $_ += 1; $_++; --$_; f0($_); $s = $_ . $t; f0( \$_ ) }
        for my $i (@a) { for my $j ( $i, $s ) { $j = 1 } for my $k ( $t, $u ) { f0($k) } for ( $x, $y ) { $_++ } map { $_++ } $G, $r; my @g = grep { $_ } $H; for our $z ( $G ) { $z = 2 } for $H ( $s ) { $H .= 'y' } }
        while ( my $l = shift @a ) { $l++; $$r = 1; $GA[0] = $G =~ tr/a/b/; $s .= "a$l$t"; $t = "a$s$l"; $u x= 2; $u **= 2; $u ||= 1; $u //= 2; $u &&= 3; $x = -$s; $y = $s . $t; $x = $y; chop( $x, $y ); chomp $u; $x = chomp( my $m = $s ); undef $s; ( $s ? $t : $u ) = 4 }
        while ( my ( $k, $v ) = each %h ) { delete $h{$k}; for ( @$r, @{ $s->{x} } ) { $_ = $v } for my $e (@$t) { f0($e) } map { f0($_) } @$u; ++$h{$v}; my $j = join $s, $t, $k; $j = sprintf $s, $t; last if exists $h{$j} }
        for my $n ( 1 .. 10 ) { next if $n % 2; $s = $n; local $_ = $n; local $G = 3; local @GA = 1; read STDIN, $t, 3; $GH{$n}{x} = $a[$n]; $x = $GA[$n]; ( $x, $GH{a}, @b ) = f0($n); $n = 3 if $x; if ($s) { $y = 1; return } elsif ( $s =~ s/a// ) { $y-- } }
        for ( my $c = 0; $c < 3; $c++ ) { $s = $c; my $st = sub { $s }; ( $s, $t ) = ( $t, $s ); \my $al; bless $r, $s; $r->{$s} = $c; $r->[$c]++; @$r = 1; vec( $s, 1, 1 ) = 1; substr( $t, 1, 1 ) = 'x'; pos($u) = 1; keys(%h) = 5; $G =~ s/a/b/; $H++; $main::X{a} .= 'b' }
        do { $s = 1 } while $t--; $_ = 2 for $x, $y; $s++ for @a; { $t = 3; redo if $s } ( $s, my @z ) = splice @a, 1; f0( undef $s ); 1 while 1; sort { $a <=> $b } @b; return;
    };
    my $takes = do { no feature "signatures"; sub {
        my $f = shift; my @l = @_; my @k = (1); our @O = 2; my $v = $_[1]; shift @k; $v = $_[0]; shift @k; f0( $k[0], @_ ); $v .= $_[2] if @_; pop @O; splice @l, 1, 1; shift @O; $v = @_; @k = (); undef @l; undef $f; ( $v, @k ) = 1; ( $v, $f ) = @_; shift @{$f}; shift; f0(@$f); $v = $_[0];
        if ($v) { shift @l } else { $v = $_[3] } while ( shift @O ) { $v = $_[1]; my @fresh = ( 1, 2 ); f0(@fresh) } return @_;
    } };
    my @frees = do {
        no feature "signatures";
        sub { my @k; shift @k; my $v = $_[0]; shift @k; $v = $_[1]; shift @k; $v = $_[2] },
        sub { my @k; shift @k; shift @k; my $v = $_[1] },
        sub { our @O; shift @O; my $v = $_[0]; f0(1); $v = $_[1] },
        sub { my $v = $_[0]; f0(1); $v .= $_[1] },
        sub { shift @_; my $v = $_[0]; splice @_, 1, 1; @_ = (); pop @_; undef @_; $v = $_[1] },
        sub { my @k; pop @k if @k; return @_ },
    };
    my $aggs = sub ( $s, @a ) {
        my ( @p, %q, @r, %t, @u, %v, @w, @x, @y, %z, @i, @j );
        push @p, 1; $q{a} = 1; $r[0][1] = 2; my $ref = \%t; $ref = \@u if $s; $ref = \$w[0]; $#x = 3; f0( \( @y, %z ) ); for my $e (@i) { f0($e) } for my $e (@j) { f0(1) } my $k = ref \$s; f0( $w[1], $v{a} ); delete $v{b};
        return $ref, \@p, sub { \@a };
    };
    my %CV_OF = map { ${ $_->ROOT } => $_ } my @cvs = map { B::svref_2object($_) } $writes, $takes, $aggs, @frees, $places, $spelled, \&subs_of, grep { ref $_ eq 'CODE' } map { $T->can($_) } sort grep { /\A_/ && defined &{"${T}::$_"} } do { no strict 'refs'; keys %{"${T}::"} };
    @cvs = grep { ${ $_->ROOT } } @cvs;
    cmp_ok( scalar @cvs, '>', 500, 'subs to ask about' );
    my %said;
    for my $cv ( B::main_cv(), @cvs ) {
        state $nth = 0;
        my $mine  = $nth++ < 13;
        my $root  = $$cv == ${ B::main_cv() } ? B::main_root() : $cv->ROOT;
        my @under = SoN::FromOptree::_subtree_ops($root);
        next if !$mine && @under > 6000;
        local $SoN::FromOptree::OPS_CV = $cv;
        my ( @keyed, %body, %targ );
        for my $o (@under) {
            my $gv = $o->name =~ /\A(?:gvsv|gv)\z/ ? SoN::FromOptree::_gvsv_key($o) : undef;
            $targ{ $o->targ } = 1 if $o->name =~ /\Apadsv/ && $o->targ;
            my $sv = $o->name eq 'rv2sv' && ( $o->flags & B::OPf_KIDS ) && $o->first->name eq 'gv' ? SoN::FromOptree::_gvsv_key( $o->first ) : undef;
            push @keyed, map { [ $o, $_ ] } grep { $_ } $o->targ, '$main::_', '$main::nope', $gv, $sv;
            $body{$$_} = $_ for grep { $$_ } $o->name eq 'enteriter' ? map { $_->name eq 'and' ? $_->other : () } $o->next->next : $o->name =~ /\A(?:grepwhile|mapwhile|and|or|cond_expr)\z/ ? $o->other : ();
        }
        my @starts = map { $body{$_} } sort { $a <=> $b } keys %body;
        # (the operands of each op that takes a list, as the lists rules are asked of them)
        my @lists = map { [ SoN::FromOptree::_operand_kids($_) ] } grep { ( $_->flags & B::OPf_KIDS ) && $_->name =~ /\A(?:list|null|print|say|join|sprintf|push|anonlist|anonhash|reverse|sort|return|aassign)\z/ } @under;
        @starts = @starts[ 0 .. 5 ] if !$mine && @starts > 6;
        my @keys = ( '$main::_', $mine ? ( '$SoN::FromOptree::G', '$main::G', '$main::H', '$main::z' ) : (), ( sort { $a <=> $b } keys %targ )[ 0 .. ( $mine ? 40 : 3 ) ] );
        @keys = grep { defined } @keys;
        for my $taken ( undef, { map { $_ => 1 } grep { $_ % 2 } keys %targ } ) {
            local $SoN::FromOptree::ADDR_TAKEN = $taken;
            my @asks = (
                _op_writes_key => \@keyed,
                _body_writes => [ map { my $b = $_; map { my $k = $_; ( [ $b, $k ], [ $b, $k, 0 ], [ $b, $k, 1, 1 ], [ $b, $k, 1, 0, 1 ] ) } @keys } @starts ],
                _may_write_targs => [ map { [$_] } @starts ],
                $taken ? () : (
                    _demoted_rebinds => [ map { ( [$_], [ $_, 1 ] ) } @under ],
                    _enteriter_key   => [ map { [$_] } grep { $_->name eq 'enteriter' } @under ],
                    _gvsv_key        => [ map { [$_] } @under ],
                    _is_args_array   => [ map { [ $cv, $_ ] } @under ],
                    _array_key       => [ map { [ $cv, $_ ] } @under ],
                    _removes_array_elements   => [ map { [ $cv, $_ ] } @under ],
                    _mutated_aggregate_slots  => [ [$cv], map { [ $cv, $_ ] } $root, @starts ],
                    _kind_only_ref   => [ map { [$_] } @under ],
                    _in_straight_line => [ map { [$_] } @under ],
                    _exec_cycle      => [ map { [$_] } @under ],
                    _capture_var     => [ map { [ $cv, $_ ] } @under ],
                    _call_may_return_alias     => [ map { [ $cv, $_ ] } grep { $_->name eq 'entersub' } @under ],
                    _later_may_store_sv        => [ map { [ $cv, $_, [ SoN::FromOptree::_later_siblings($_) ] ] } @under ],
                    _refuse_list_stored_later  => [ map { my $l = $_; ( [ $cv, $l ], @$l ? [ $cv, $l, { ${ SoN::FromOptree::_strip_null( $l->[0] ) } => 1 } ] : () ) } @lists ],
                    _refuse_moved_handed_on    => [ map { my $l = $_; map { [ $cv, $l, @$_ ] } [], [ arrays => 1 ], [ arrays => 1, report => 1 ], [ arrays => 1, snap => 1, hash_cells => 1 ] } @lists ],
                    _refuse_hash_values_stored => [ map { [ $cv, $_ ] } @lists ],
                    _refuse_args_handed_on     => [ map { [ $cv, $_ ] } grep { $_->name eq 'entersub' } @under ],
                    _ops_named       => [ [ $root, 'padsv' ], [ $root, qw(entersub const nextstate) ], [ $root, qw(const nextstate no_such_op) ] ],
                    _args_read_after_removal => [ map { my $calls = $_; [ $cv, 0, undef, $calls ], map { my $k = $_; map { [ $cv, $k, $_, $calls ] } 'my:@k', 'our:SoN::FromOptree::O', 'our:main::O' } 1, 2 } 0, 1 ],
                ),
            );
            while ( my ( $f, $asks ) = splice @asks, 0, 2 ) {
                my $perl = ported($T)->{$f} or $said{$f} = 0, next;
                my $xs = $T->can($f);
                for my $ask (@$asks) {
                    my ( $want, $got ) = ( $f =~ /_refuse_|_may_/ ? InPerl::in_perl( sub { answer( $perl, @$ask ) } ) : answer( $perl, @$ask ), answer( $xs, @$ask ) );
                    $said{$f}{$want}++;
                    push $said{"$f wrong"}->@*, join( ' ', map { ref $_ ? eval { $_->name } // ref $_ : $_ // 'undef' } @$ask ) . ": perl $want, C $got" if $want ne $got;
                }
            }
            local $SoN::FromOptree::NO_LOOP_VIV = 1;
            if ( $mine && ported($T)->{_op_writes_key} ) { $_->[0]->name eq 'padsv' and answer( ported($T)->{_op_writes_key}, @$_ ) ne answer( $T->can('_op_writes_key'), @$_ ) and push $said{'_op_writes_key wrong'}->@*, 'NO_LOOP_VIV' for @keyed }
        }
    }
    for my $f (qw(_op_writes_key _body_writes _may_write_targs _demoted_rebinds _enteriter_key _gvsv_key _is_args_array _array_key _removes_array_elements
                  _mutated_aggregate_slots _kind_only_ref _in_straight_line _exec_cycle _ops_named _args_read_after_removal
                  _capture_var _call_may_return_alias _later_may_store_sv _refuse_list_stored_later _refuse_moved_handed_on _refuse_hash_values_stored _refuse_args_handed_on)) {
        my @wrong = ( $said{"$f wrong"} // [] )->@*;
        is( join( "\n", @wrong[ 0 .. ( $#wrong > 4 ? 4 : $#wrong ) ] ), '', "$f answers alike" );
        cmp_ok( scalar keys %{ $said{$f} || {} }, '>', 1, "$f is ported, and has more than one thing to say" );
    }
};

# SON_PP=1 runs the Perl producer whole.
is( `SON_PP=1 $^X @{[ map { "-I$_" } @INC ]} -MB::SoN -e 'print scalar keys %SoN::XS::PERL'`, '0', 'SON_PP=1 replaces nothing' );

done_testing;
