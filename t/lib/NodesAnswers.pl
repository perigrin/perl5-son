# ABOUTME: Builds nodes, stamps and graphs of every kind through the factory, changes them, and
# ABOUTME: prints all they answer: run with SON_PP=1 and without, the two agree line by line.
use v5.42.0;
use utf8;
no warnings;
$SIG{__WARN__} = sub { };    # (the Perl classes warn of the undefs they are handed)
use Scalar::Util qw(blessed refaddr);
use SoN::IR::NodeFactory ();
use SoN::IR::Graph ();
use SoN::FromOptree ();

binmode STDOUT, ':utf8';
srand 7;
my $LIB = $INC{'SoN/IR/Node.pm'} =~ s{/Node\.pm\z}{}r;

# WHAT EACH CLASS HAS, read from its source: a field added there is asked about here.
my ( %fields, %parent, %methods );
for my $file ( "$LIB/Node.pm", "$LIB/Value.pm", glob "$LIB/Node/*.pm" ) {
    open my $fh, '<:utf8', $file or die "$file: $!";
    my $class;
    while (<$fh>) {
        if (/^class (SoN::\S+)(?:\s+:isa\((\S+)\))?/) { $class = $1; $parent{$class} = $2; next }
        next unless $class;
        push $fields{$class}->@*, { name => $1, param => $2 && ( $4 // $1 ), reader => $5, required => $2 && !$6 }
            if /^\s*field \$(\w+)\s*(:param(\((\w+)\))?)?\s*(:reader)?\s*(=)?/;
        push $methods{$class}->@*, $1 if /^\s*method (\w+)/;
    }
}
my %IN_BASE = map { $_ => 1 } qw(SoN::IR::Node);
sub chain ($c) { my @c; while ($c) { unshift @c, $c; $c = $parent{$c} } return @c }
sub fields_of ($c) { return map { ( $fields{$_} // [] )->@* } grep { !$IN_BASE{$_} } chain($c) }

sub text ($v) {
    return 'undef' unless defined $v;
    return '[' . join( ',', map { text($_) } @$v ) . ']' if ref $v eq 'ARRAY';
    return 'stamp ' . $v->type if blessed($v) && $v->isa('SoN::IR::Stamp');
    return '<' . $v->id . '>' if blessed($v) && $v->isa('SoN::IR::Node');
    return ref $v if ref $v;
    return "'$v'";
}
sub asked ( $what, $code ) {
    my @r = eval { $code->() };
    say "$what: ", $@ ? 'dies ' . $@ =~ s/ at \S+ line \d+.*//sr : join ' ', map { text($_) } @r;
    return @r;
}
sub tell_node ($n) {
    my $c = ref $n;
    say $c, ' ', join ' ', map { my $m = $_; "$m=" . ( eval { text( scalar $n->$m ) } // 'dies ' . $@ =~ s/ at \S+ line \d+.*//sr ) }
        qw(id operation class inputs consumers stamp compat_class control_in mem_in mem_operand mem_out v2_only representation schedule_data resolved v1_inputs touches_memory content_hash),
        ( map { $_->{name} } grep { $_->{reader} } fields_of($c) ),
        grep { $n->can($_) } qw(op_str value scalar_value name names init control items metaclass);
    say '  isa ', join ' ', grep { $n->isa($_) } chain($c), qw(SoN::IR::Value SoN::IR::Node::Access SoN::IR::Node::BinOp SoN::IR::Node::Phi UNIVERSAL);
    say '  can ', join ' ', grep { $n->can($_) } qw(sigil stamp kind set_stamp region set_region set_head targ symbol nothing);
    say '  same ', refaddr($n) == refaddr($n->resolved) ? 1 : 0, $n == $n->inputs->[0] ? 1 : 0;
    return;
}

# --- stamps: every pair ---
my @types = ( sort keys SoN::IR::Stamp::lattice_parents()->%* );
my @all = map { my $t = $_; ( $t, eval { SoN::IR::Stamp->new( type => "Maybe[$t]" ); 1 } ? "Maybe[$t]" : () ) } @types;
say "stamps: @all";
asked( "a stamp of $_", sub { SoN::IR::Stamp->new( type => $_ ) } ) for 'Nope', 'Maybe[None]', 'Maybe[Scalar]', 'Maybe[Nope]', 'Maybe[Maybe[Int]]', '';
asked( 'a stamp of nothing', sub { SoN::IR::Stamp->new } );
for my $l (@all) {
    for my $r (@all) {
        my ( $x, $y ) = map { SoN::IR::Stamp->new( type => $_ ) } $l, $r;
        say "$l $r ", join ' ', SoN::IR::Stamp::join( $x, $y )->type, SoN::IR::Stamp::meet( $x, $y )->type, $x->is_subtype_of($y) ? 1 : 0;
    }
}

# --- nodes ---
my @ops = map { s/.*:://r } grep { /::Node::/ } sort keys %parent;
my @VALUES = ( undef, 0, 1, '', 'abc', "\x{e9}t\x{e9}", "\x{263a}", -3, 2.5, '007', 'a|b' );
my %ARRAY = map { $_ => 1 } qw(code_bodies unless param_names captures predecessors);
my @MADE;
sub pick (@from) { return $from[ rand @from ] }
sub args_for ( $f, $op ) {
    my %a;
    my $n = int rand 4;
    $a{inputs} = [ map { rand() < 0.06 ? undef : rand() < 0.08 ? [ map { pick(@MADE) } 0 .. rand 3 ] : pick(@MADE) } 1 .. $n ] if rand() < 0.93;
    for my $fd ( fields_of("SoN::IR::Node::$op") ) {
        my $p = $fd->{param} or next;
        next unless $fd->{required} ? rand() < 0.98 : rand() < 0.4;
        $a{$p} = $p eq 'region' ? pick( grep { $_->operation =~ /\A(?:Region|Loop)\z/ } @MADE )
            : $ARRAY{$p}        ? [ map { pick(qw(x y z)) } 0 .. rand 3 ]
            : $p eq 'sigil'     ? pick(qw($ @ %))
            : $p eq 'left' || $p eq 'right' || $p eq 'operand' ? pick(@MADE)
            : $p eq 'symbol' || $p eq 'package' ? pick(qw(a b main ENV $ !))
            : $p eq 'targ'      ? int rand 9
            :                     pick( $fd->{required} ? @VALUES[ 1 .. $#VALUES ] : @VALUES );
    }
    $a{stamp}        = SoN::IR::Stamp->new( type => pick(@all) ) if rand() < 0.4;
    $a{mem}          = pick(@MADE) if rand() < 0.15 && @MADE;
    $a{compat_class} = 'Old' if rand() < 0.03;
    $a{nonsense}     = 1     if rand() < 0.01;
    return %a;
}
my @pinned;
for my $round ( 1 .. 6 ) {
    my $f = SoN::IR::NodeFactory->new;
    @MADE = ();
    my $may_die = 0;
    local $SoN::IR::NodeFactory::MADE_MAY_DIE    = $round % 2 ? {} : undef;
    local $SoN::IR::NodeFactory::MAY_DIE         = $round % 3 ? \$may_die : undef;
    local $SoN::IR::NodeFactory::SITE            = $round > 2 ? [ 'f.pl', 10 * $round, 'main' ] : undef;
    local $SoN::IR::NodeFactory::STRICT_REFS     = $round % 2;
    local $SoN::IR::NodeFactory::WHOLE_DEREF_DIES = $round > 4;
    local $SoN::IR::NodeFactory::ON_VALUE        = $round > 3 ? sub ($n) { push @pinned, $n } : undef;
    local $SoN::FromOptree::EVAL_ID              = $round == 5 ? 3 : undef;
    local $SoN::FromOptree::IN_EVAL_BODY         = $round == 5;
    local $SoN::FromOptree::CURRENT_PACKAGE      = 'Pack';
    local $SoN::FromOptree::SHARED_SLOTS         = $round > 2 ? { 3 => 1, 4 => 1 } : undef;
    local %SoN::FromOptree::PAD_SYMBOL           = $round > 1 ? ( 5 => 'five' ) : ();
    local %SoN::FromOptree::SHARED_SYMBOL        = ( 4 => 'four' );
    local %SoN::FromOptree::ITER_ELEMENT;
    local %SoN::FromOptree::PINNED_MAY_DIE;
    push @MADE, $f->make('Start'), $f->make_cfg('Region'), $f->make_cfg( 'Loop', inputs => [] );
    push @MADE, map { $f->make( 'Constant', value => $_, const_type => 'integer' ) } -2, 0, 7, '+4';
    push @MADE, map { $f->make( 'Constant', value => $_, const_type => 'string', stamp => SoN::IR::Stamp->new( type => 'Str' ) ) } @VALUES;
    $SoN::FromOptree::ITER_ELEMENT{7} = [ $MADE[3], $MADE[4] ];

    for my $i ( 1 .. 900 ) {
        my $op   = $i <= 2 * @ops ? $ops[ ( $i - 1 ) % @ops ] : pick( @ops, qw(Subscript Subscript Divide Ref Ref PostfixDeref LexicalAccess LexicalAccess Constant Phi Add) );
        my %args = args_for( $f, $op );
        delete $args{inputs} if $op =~ /\A(?:If|Proj|Return)\z/ && rand() < 0.3;
        @args{qw(control condition)} = @MADE[ 1, 2 ] if $op eq 'If' && !$args{inputs};
        $args{values} = [ pick(@MADE), undef, pick(@MADE) ] if $op eq 'Phi' && rand() < 0.5;
        my $how = pick(qw(make make make make make_unique make_cfg));
        my ($n) = asked( "$round.$i $how $op", sub { $f->$how( $op, %args ) } );
        # (the same again: one node, or another)
        if ( rand() < 0.3 ) { my ($m) = asked( '  again', sub { $f->$how( $op, %args ) } ); say '  one node ', blessed($n) && blessed($m) && $n == $m ? 1 : 0; push @MADE, $m if blessed $m }
        next unless blessed $n;
        push @MADE, $n;
        $SoN::FromOptree::PINNED_MAY_DIE{ refaddr $n } = 1 if rand() < 0.3;
        tell_node($n) if $i % 3 == 0;
        change($_) for rand() < 0.4 ? pick(@MADE) : ();
        asked( '  removed', sub { $f->remove_node( pick(@MADE)->id ) } ) if rand() < 0.01;
    }
    say 'may die ', $may_die, ' ', join ' ', sort map { $_->id } values %{ $SoN::IR::NodeFactory::MADE_MAY_DIE // {} };
    say 'pinned ', join ' ', map { $_->id } @pinned;
    @pinned = ();
    tell_node($_) for @MADE;
    graphs($round);
}

# one change to a node, and what it then answers
sub change ($n) {
    my $o = pick(@MADE);
    my %how = (
        set_stamp           => [ SoN::IR::Stamp->new( type => pick(@all) ) ], set_representation => ['Int'], set_schedule_data => ['sd'],
        set_control_in      => [ pick( $o, $o, $o, undef ) ], set_mem_in => [$o], set_mem_out => [ pick( 0, 1 ) ], set_v2_only => [],
        add_consumer        => [$o], remove_consumer => [$o], set_want => ['list'], set_site => [ 'g.pl', 3, 'P' ], set_eval_id => [4],
        set_rebinds         => [2], set_file => [ pick( 0, 1, undef ) ], set_rethrow => [ pick( 0, 'y' ) ], set_leave => [ 'last', 'L' ],
        set_catch           => [ pick( 0, 5 ) ], set_eval_may_die => [1], set_eval_want => ['scalar'], set_eval_entry => [$o], set_head => [$o],
        set_target          => ['t'], set_resolved_graph => ['g'], set_region => [ pick( grep { $_->operation eq 'Region' } @MADE ) ],
        set_backedge        => [$o], set_backedge_ctrl => [$o], set_forward => [ $o->operation eq 'Phi' ? undef : $o ],
    );
    my $m = pick( grep { $n->can($_) } sort keys %how );
    my @a = $m eq 'set_site' && $n->operation eq 'Unwind' ? $how{$m}->@[ 0, 1 ] : $how{$m}->@*;
    say "  $m on ", $n->id, ' ', eval { $n->$m(@a); 1 } ? 'done' : 'dies ' . $@ =~ s/ at \S+ line \d+.*//sr;
    $_->operation eq 'Phi' || 1 and tell_node($_) for $n;
    return;
}

# --- graphs of them ---
sub graphs ($round) {
    my $g = SoN::IR::Graph->new;
    for my $n ( grep { rand() < 0.2 } @MADE ) { my ($m) = asked( 'merge', sub { $g->merge($n) } ); say $m == $n ? '  itself' : '  another' }
    asked( 'nodes', sub { $g->nodes } );
    asked( 'members', sub { [ sort map { $_->id } $g->members->@* ] } );
    asked( 'returns', sub { $g->returns } );
    asked( 'start', sub { $g->start } );
    asked( 'merge nothing', sub { $g->merge(undef) } );
    my ($end) = ( grep { $_->operation eq 'Return' } @MADE, $MADE[-1] )[0];
    my $h = SoN::IR::Graph->new( start => $MADE[0], returns => [ $end, undef ], schedule => { a => 1 } );
    asked( 'given', sub { $h->start, $h->returns, $h->schedule->{a}, $h->nodes } );
    {
        local $SoN::IR::Graph::KEPT = {};
        my $kept = $h->nodes;
        say 'kept ', $kept == $h->nodes ? 1 : 0, scalar keys $SoN::IR::Graph::KEPT->%*;
        push $MADE[3]->consumers->@*, $MADE[-1];
        $h->edges_changed;
        say 'dropped ', $kept == $h->nodes ? 1 : 0;
        $h->merge( $MADE[5] );
        asked( 'after', sub { $h->nodes } );
    }
    asked( 'a graph of what', sub { SoN::IR::Graph->new( what => 1 ) } );
    return;
}

# --- made by hand, as a test does; and what is no node ---
asked( 'by hand', sub { my $n = SoN::IR::Node::Constant->new( id => 'x', value => 1, stamp => SoN::IR::Stamp->new( type => 'Int' ) ); tell_node($n); $n } );
asked( 'no stamp', sub { SoN::IR::Node::Constant->new( id => 'x', value => 1 ) } );
asked( 'no id', sub { SoN::IR::Node::Start->new } );
asked( 'odd', sub { SoN::IR::Node::Start->new('id') } );
asked( "abstract $_", sub { "SoN::IR::Node::$_"->new( id => 'a', stamp => SoN::IR::Stamp->new( type => 'Int' ) )->operation } ) for qw(BinOp UnaryOp Aggregate Access Regex);
asked( 'unknown op', sub { SoN::IR::NodeFactory->new->$_('Nope') } ) for qw(make make_unique make_cfg);

# Where these run in C, no method of theirs is left behind: a `method` cannot read a C node.
if ( !$ENV{SON_PP} ) {
    my %DEAD = map { $_ => 1 } qw(SoN::IR::Graph::unmerge SoN::IR::Graph::next_cfg_id SoN::IR::NodeFactory::all_node_ids SoN::IR::NodeFactory::get_node SoN::IR::NodeFactory::node_count);
    for my $c ( 'Graph', 'NodeFactory', 'Stamp' ) {
        open my $fh, '<', "$LIB/$c.pm" or die;
        while (<$fh>) { push $methods{"SoN::IR::$c"}->@*, $1 if /^\s*method (\w+)/ }
    }
    for my $c ( sort keys %methods ) {
        for my $m ( $methods{$c}->@* ) { say STDERR "left in Perl: ${c}::$m" if !$SoN::XS::PERL{"${c}::$m"} && !$DEAD{"${c}::$m"} && $m !~ /\A_/ }
    }
}
