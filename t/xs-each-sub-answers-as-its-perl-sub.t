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
my ( @OPS, %SEEN );
sub ops_under ($o) {
    my @q = ($o);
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

# SON_PP=1 runs the Perl producer whole.
is( `SON_PP=1 $^X @{[ map { "-I$_" } @INC ]} -MB::SoN -e 'print scalar keys %SoN::XS::PERL'`, '0', 'SON_PP=1 replaces nothing' );

done_testing;
