# ABOUTME: Builds random graphs of every kind of node and prints what the wire says of each node and
# ABOUTME: graph: run with SON_PP=1 and without, the two agree line by line.
use v5.42.0;
use utf8;
no warnings;
$SIG{__WARN__} = sub { };
use Scalar::Util qw(blessed refaddr);
use SoN::IR::Graph ();
use SoN::FromOptree ();
use SoN::Serialize::Sereal ();
srand( $ENV{SON_SEED} // 11 );
require( __FILE__ =~ s{[^/]+\z}{AnyNode.pl}r );
our ( @all, @ops, @VALUES, @MADE );

# a value as one line of text: a number, a string and a boolean are three things
sub spell ($d) {
    return "type " . $d->name if $d isa SoN::MOP::Type;
    return '[' . join( ',', map { spell($_) } @$d ) . ']' if ref $d eq 'ARRAY';
    return '{' . join( ',', map { spell($_) . ':' . spell( $d->{$_} ) } sort keys %$d ) . '}' if ref $d eq 'HASH';
    return !defined $d ? 'undef' : builtin::is_bool($d) ? ( $d ? 'true' : 'false' ) : builtin::created_as_number($d) ? $d
        : '"' . $d =~ s/([^ !#-\[\]-~])/sprintf '\\x{%x}', ord $1/ger . '"';
}
sub told ( $what, $code ) {
    my $r = eval { spell( $code->() ) };
    say "$what: ", $r // 'dies ' . $@ =~ s/ at \S+ line \d+.*//sr;
    return;
}
%SoN::Serialize::Sereal::STASH_KEYS = ( abc => 1, b => undef, INC => undef );

my %SET = (
    set_control_in => sub { pick(@MADE) }, set_mem_in  => sub { pick(@MADE) }, set_mem_out => sub { 1 }, set_v2_only => sub { () },
    set_site       => sub { ( 'g.pl', 3, 'P' ) }, set_eval_id => sub { 4 }, set_rebinds => sub { 2 }, set_file => sub { pick( 0, 1 ) },
    set_rethrow    => sub { 1 }, set_leave => sub { ( 'last', pick( undef, 'L' ) ) }, set_catch => sub { 5 }, set_eval_may_die => sub { 1 },
    set_eval_want  => sub { 'list' }, set_eval_entry => sub { pick(@MADE) }, set_head => sub { pick(@MADE) }, set_want => sub { 'list' },
    set_forward    => sub { pick( grep { $_->operation ne 'Phi' } @MADE ) },
);
for my $round ( 1 .. 150 ) {
    my $f = SoN::IR::NodeFactory->new;
    @MADE = ( $f->make('Start'), $f->make_cfg('Region'), $f->make_cfg('Region') );
    push @MADE, $f->make_cfg( 'Loop', inputs => [ $MADE[1], $MADE[2] ] );
    push @MADE, map { $f->make( 'Constant', value => $_, const_type => pick(qw(integer string)) ) } 0, 7, pick(@VALUES), pick(@VALUES);
    local %SoN::FromOptree::ARG_READ_AT;
    for my $i ( 1 .. 45 ) {
        my $op   = $round <= 9 ? $ops[ ( 45 * ( $round - 1 ) + $i ) % @ops ] : pick( @ops, qw(Call Call Phi Phi Region EntryDef Subscript LexicalAccess Unwind) );
        my %args = args_for( $f, $op );
        # (what is on a graph is whole: no input is undef)
        $args{inputs} = [ map { ref $_ eq 'ARRAY' ? [ grep { defined } @$_ ] : $_ // $MADE[4] } ( $args{inputs} // [] )->@* ];
        push $args{inputs}->@*, $MADE[1] until $op !~ /\A(?:If|Loop|Proj|Return)\z/ || $args{inputs}->@* > 1;
        $args{inputs}[0] = $MADE[1] if $op =~ /\A(?:If|Loop)\z/;
        $args{values} = delete $args{inputs}, $args{region} //= $MADE[1] if $op eq 'Phi';
        delete $args{predecessors};
        $args{predecessors} = [ map { rand() < 0.03 ? undef : pick(@MADE) } 0 .. rand 3 ] if $op eq 'Phi' && rand() < 0.5;
        $args{stamp} //= SoN::MOP::Type->named( pick(@all) ) if rand() < 0.7;
        delete @args{qw(nonsense compat_class)};
        my $how = $op =~ /\A(?:If|Proj|Region|Loop|PackageMark|Exc|Leave)\z/ ? 'make_cfg' : pick(qw(make make make_unique));
        my $n = eval { $f->$how( $op, %args ) } // next;
        push @MADE, $n;
        $SoN::FromOptree::ARG_READ_AT{ refaddr $n } = [ pick(@MADE), undef, pick(@MADE) ] if $op eq 'Call' && rand() < 0.3;
        for my $m ( grep { rand() < 0.25 } sort keys %SET ) {
            next unless $n->can($m) && !( $m eq 'set_control_in' && $op =~ /\A(?:If|Loop)\z/ );
            my @a = $SET{$m}->();
            $n->$m( $op eq 'Unwind' && $m eq 'set_site' ? @a[ 0, 1 ] : @a ) if !( $m eq 'set_mem_in' && $n->mem_operand );
        }
    }
    # (variables a loop carries: each reads what its last pass made of it)
    for ( 0 .. rand 3 ) {
        my $phi  = $f->make( 'Phi', region => $MADE[3], values => [ pick( @MADE[ 4 .. 7 ] ) ], stamp => pick( map { SoN::MOP::Type->named($_) } qw(Int Str) ) );
        my $next = $f->make( 'Add', left => $phi, right => pick( @MADE[ 4 .. 7 ] ) );
        $phi->set_backedge($next);
        push @MADE, rand() < 0.5 ? ( $phi, $next ) : ( $next, $phi );
    }
    # (a special variable's key, asked of %main::)
    my $stash = $f->make( 'EntryDef', package => 'main', symbol => 'main::', sigil => '%' );
    push @MADE, map { $f->make( pick(qw(Exists Subscript)), inputs => [ $stash, $f->make( 'Constant', value => $_, const_type => 'string' ) ] ) }
        qw(abc b INC other a::b 9x), '', "a\n", "\x{e9}t\x{e9}", "\x{e9}t\x{263a}", "a\x{e9}", "a\x{263b}";

    my $at = 0;
    my %place = map { ( $_->id => $at++ ) } grep { rand() < 0.9 } @MADE;
    told( "$round " . $_->id, sub { SoN::Serialize::Sereal::_extract_fields( $_, \%place ) } ) for my @n = @MADE;
    my @ends = grep { rand() < 0.1 } @MADE;
    my $g = SoN::IR::Graph->new( start => $MADE[0], returns => \@ends );
    told( "$round graph", sub { SoN::Serialize::Sereal::_serialize_graph($g) } );
}

