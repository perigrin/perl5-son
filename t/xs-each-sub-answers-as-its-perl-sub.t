# ABOUTME: Each producer sub ported to C answers as the Perl sub it stands in for, over every
# ABOUTME: op and every builtin name of real code: the Perl producer is the port's answer key.
use v5.42.0;
use Test::More;
use B ();
use B::SoN ();
use B::SoN::EffectTable ();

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
sub answer ( $f, @a ) { my @r = eval { $f->(@a) }; return $@ ? "dies: $@" : join ' ', map { text($_) } @r }

sub same_over ( $pkg, $name, $asks, $spell ) {
    my $perl = ported($pkg)->{$name};
    unless ($perl) { fail("$pkg\::$name is ported"); return {} }
    my $xs = $pkg->can($name);
    isnt( $xs, $perl, "$pkg\::$name runs in C" );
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
    same_over( $T, 'names', [ [] ], sub { 'names' } );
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
    is( join( ' ', sort keys %$answers ), "'0' '1'", 'some run only after, some do not' );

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
                  _step_cases _is_a_local _op_whole_deref_may_die _op_reads_through_ref _readonly_off_the_wire _readonly_unmarked)) {
        $answers = same_over( $T, $f, [ map { [$_] } @asked ], $op );
        cmp_ok( scalar keys %{ $answers // {} }, '>', 1, "$f has more than one thing to say" );
    }
    same_over( $T, '_flag_on', [ map { my $o = $_; map { [ $o, $_ ] } qw(OPpDEREF OPpLVAL_DEFER OPpMAYBE_LVSUB OPpLVAL_INTRO OPpSPLIT_LEX OPpTRUEBOOL OPpINDEX_BOOLNEG OPpTARGET_MY) } @asked ], $op );
    my $of = sub ($re) { [ map { [$_] } grep { ( $_->flags & B::OPf_KIDS ) && $_->name =~ $re } @asked, @OPS ] };
    same_over( $T, '_operand_kids', [ map { [$_] } grep { $_->flags & B::OPf_KIDS } @asked ], $op );
    same_over( $T, '_alias_list_item_ops',       $of->(qr/\A(?:enteriter|mapstart|grepstart)\z/), $op );
    same_over( $T, '_entersub_args_and_invocant', $of->(qr/\Aentersub\z/),                        $op );
    same_over( $T, '_strip_null', [ [undef], [ $own[0]->sibling ] ], sub (@) { 'no op' } );
    my $lists = sub ($o) { $o->name eq 'list' || $o->name eq 'null' };
    same_over( $T, '_walk_subtree', [ [ $own[0]->sibling ], map { ( [$_], [ $_, $lists ] ) } @ROOTS[ -40 .. -1 ] ], $op );
};

# SON_PP=1 runs the Perl producer whole.
is( `SON_PP=1 $^X @{[ map { "-I$_" } @INC ]} -MB::SoN -e 'print scalar keys %SoN::XS::PERL'`, '0', 'SON_PP=1 replaces nothing' );

done_testing;
