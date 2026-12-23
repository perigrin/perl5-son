# ABOUTME: Drives stack simulators at random (pushes, marks, bindings, snapshots, merges over real
# ABOUTME: control nodes) and prints all they answer: run with SON_PP=1 and without, the two agree.
use v5.42.0;
no warnings;
use Scalar::Util qw(blessed refaddr);
use SoN::IR::NodeFactory ();
use SoN::FromOptree ();

srand 11;
my $SIM = 'SoN::FromOptree::StackSim';
my ( $f, @vals, @ctl, @sims, @mems );
sub pick (@from) { return $from[ rand @from ] }
sub text ($v) {
    return 'undef' unless defined $v;
    return '[' . join( ',', map { text($_) } @$v ) . ']' if ref $v eq 'ARRAY';
    return '{' . join( ',', map { "$_=" . text( $v->{$_} ) } sort keys %$v ) . '}' if ref $v eq 'HASH';
    return 'stamp ' . $v->type if blessed($v) && $v->isa('SoN::IR::Stamp');
    return '<' . $v->id . '>' if blessed($v) && $v->isa('SoN::IR::Node');
    return 'sim' if blessed($v) && $v->isa($SIM);
    return "'$v'";
}
sub asked ( $what, $code ) {
    my @r = eval { $code->() };
    say "$what: ", $@ ? 'dies ' . $@ =~ s/ at \S+ line \d+.*//sr : join ' ', map { text($_) } @r;
    return @r;
}
sub stamp ($t) { return SoN::IR::Stamp->new( type => $t ) }
sub tell_node ($n) { return $n->id . ' ' . text( $n->v1_inputs ) . ' ' . text( $n->stamp ) . ( $n->operation eq 'Phi' ? ' ' . join ' ', map { text( $n->$_ ) } qw(region predecessors memory) : '' ) }

# values of every kind a slot holds, and control nodes some of whose arms are a Proj, some not
sub world () {
    $f    = SoN::IR::NodeFactory->new;
    @vals = map { $f->make( 'Constant', value => $_, const_type => 'integer', stamp => stamp( pick(qw(Int Num Str Array Hash Unknown Maybe[Int])) ) ) } 1 .. 6;
    push @vals, map { $f->make( 'LexicalAccess', targ => $_, sigil => pick(qw($ @ %)), symbol => "v$_", stamp => stamp( pick(qw(Unknown Array Hash Int)) ) ) } 1 .. 5;
    my $region = $f->make_cfg( 'Region', inputs => [] );
    for ( 1 .. 5 ) {
        my $phi = $f->make( 'Phi', inputs => [ pick(@vals), pick(@vals) ], region => $region, rand() < 0.3 ? ( stamp => stamp('Unknown') ) : () );
        $phi->set_backedge($phi) if rand() < 0.2 && $phi->can('set_backedge');
        $phi->set_forward( pick(@vals) ) if rand() < 0.3;
        push @vals, $phi, $f->make( 'TernaryExpr', inputs => [ pick(@vals), pick(@vals), pick(@vals) ], stamp => stamp( pick(qw(Unknown Str)) ) );
    }
    @mems = ( undef, map { $f->make( 'Phi', inputs => [], region => $region, memory => 1 ) } 1 .. 3 );
    $mems[2]->set_forward( $mems[1] );
    @ctl  = $f->make_cfg("Start");
    for ( 1 .. 14 ) {
        my $c  = pick(@ctl);
        my $if = $f->make_cfg( 'If', inputs => [ $c, pick(@vals) ] );
        push @ctl, map { $f->make_cfg( 'Proj', inputs => [$if], index => $_ ) } 0, 1;
        my $r = $f->make_cfg( 'Region', inputs => [ map { pick(@ctl) } 1 .. pick( 1, 2, 2, 3 ) ] );
        $r->set_head( pick( $if, $if, grep { $_->operation eq 'Loop' } @ctl ) ) if rand() < 0.5;
        push @ctl, $r;
        push @ctl, my $l = $f->make_cfg( 'Loop', inputs => [ pick(@ctl), undef ] );
        push @ctl, my $m = $f->make_cfg( 'PackageMark', package => 'main' );
        $m->set_control_in( pick( @ctl, $m, undef ) );
    }
    return;
}
sub all_of ($s) {
    return $s->stack_depth, $s->has_mark, $s->mark_depth, $s->peek_node, ( map { $s->node_at($_) } -1 .. $s->stack_depth ), $s->scope_bindings,
        $s->control, $s->memory, $s->last_match, $s->capture_merge, $s->defined_total, map { $s->defined_count($_), $s->lookup($_) } 1 .. 4, '$main::x';
}

my %do = (
    push_node  => sub ($s) { $s->push_node( pick( @vals, undef ) ); () },
    pop_node   => sub ($s) { $s->pop_node },
    push_mark  => sub ($s) { $s->push_mark; () },
    pop_to_mark => sub ($s) { $s->pop_to_mark },
    restore_marks => sub ($s) { $s->restore_marks( [ map { int rand 4 } 1 .. rand 3 ] ); () },
    replace_at => sub ($s) { $s->replace_at( int( rand $s->stack_depth ), pick(@vals) ) if $s->stack_depth; () },
    peek       => sub ($s) { my $t = $s->peek_node; $t = 'changed'; $_ = 'changed' for $s->peek_node, $s->node_at(0), $s->lookup(1); $s->peek_node },
    set        => sub ($s) { my $v = pick( @vals, undef ); $s->set_last_match($v), $s->set_capture_merge( pick(@vals) ) },
    control    => sub ($s) { $s->set_control( pick(@ctl) ) },
    memory     => sub ($s) { $s->set_memory( pick(@mems) ) },
    define     => sub ($s) { $s->define( pick( 1 .. 4, '$main::x' ), pick(@vals) ); () },
    bind       => sub ($s) { $s->bind( pick( 1 .. 4, '$main::x' ), pick( @vals, undef ) ); () },
    bindings   => sub ($s) { my $h = $s->scope_bindings; $h->{1} = 'mine'; delete $h->{2}; $s->scope_bindings },
    snapshot   => sub ($s) { my $c = $s->snapshot; push @sims, $c if @sims < 6; $c->define( 1, $vals[0] ); $c->push_node( $vals[0] ); all_of($c) },
);
sub merges ($s) {
    my ($o)   = grep { $_ != $s } @sims, $s->snapshot;
    my $owner = pick( undef, grep { $_->operation eq 'If' } map { $_->v1_inputs->@* } grep { $_->operation eq 'Proj' } @ctl );
    $s->set_control( pick( grep { defined } @ctl ) ), $o->set_control( pick(@ctl) );
    my ($r) = asked( 'merge', sub { $s->merge( $o, $f, $owner ) } );
    push @ctl, $r if $r;
    say '  owner ', text( $owner && $owner->region );
    say '  left ', join ' ', map { text($_) } all_of($_) for $s, $o;
    say '  made ', tell_node($_) for grep { blessed($_) && $_->operation eq 'Phi' } values $s->scope_bindings->%*, $s->peek_node, $s->memory;
    return;
}

for my $round ( 1 .. 120 ) {
    world();
    @sims = map { $SIM->new( control => pick(@ctl), rand() < 0.5 ? ( memory => pick(@mems) ) : () ) } 1 .. 2;
    my $told = 0;
    local $SoN::FromOptree::StackSim::ON_DEFINE{2} = sub ( $sim, @a ) { say '  told ', join ' ', map { text($_) } $sim, @a; $told++ };
    # (the walk's own rule for a slot only one arm binds is another file's; here, any that sometimes has nothing to give)
    local $SoN::FromOptree::StackSim::ONE_SIDED = $round % 3 ? sub ( $fac, $targ, $n ) { say '  one-sided ', join ' ', $targ, text($n), $fac == $f ? 1 : 0; $targ eq 3 ? undef : $vals[ ord($targ) % @vals ] } : undef;
    asked( "arm " . text($_), sub { SoN::FromOptree::StackSim::arm_proj($_) } ) for @ctl, undef, 'x', $vals[0];
    for my $x (@vals) { asked( 'joined ' . text($x) . text($_), sub { SoN::FromOptree::StackSim::_joined_stamp( $x, $_ ) } ) for @vals }
    for ( 1 .. 80 ) {
        my $s = pick(@sims);
        my $k = pick( sort keys %do );
        asked( $k, sub { $do{$k}->($s) } );
        say '  ', join ' ', map { text($_) } all_of($s);
        merges($s) if rand() < 0.12;
    }
}
asked( 'joined with none', sub { SoN::FromOptree::StackSim::_joined_stamp( undef, $vals[0] ) } );
asked( 'no control', sub { $SIM->new } );
asked( 'what', sub { $SIM->new( control => 1, what => 1 ) } );
