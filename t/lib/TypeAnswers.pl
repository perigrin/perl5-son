# ABOUTME: Runs B::SoN's typing passes over random graphs that share nodes and prints every stamp after
# ABOUTME: each: run with SON_PP=1 and without, the two agree line by line.
use v5.42.0;
use utf8;
no warnings;
$SIG{__WARN__} = sub { };
use Scalar::Util qw(refaddr);
use SoN::IR::Graph ();
use SoN::FromOptree ();
use B::SoN ();
srand( $ENV{SON_SEED} // 23 );
require( __FILE__ =~ s{[^/]+\z}{AnyNode.pl}r );
our ( @all, @ops, @MADE );

my ( $foo, $bar ) = map { SoN::MOP::Type->object( $_, 'Base' ) } qw(Foo Bar);
my @OBJECT = ( $foo, $foo, $bar, $foo->maybe, $foo->join($bar), SoN::MOP::Type->object('Base') );
sub type_of ($n) { my $s = $n->stamp; return $s ? $s->name : '-' }
sub told ( $what, $code ) {
    my @r = eval { $code->() };
    say "$what: ", $@ ? 'dies ' . $@ =~ s/ at \S+ line \d+.*//sr : join ' ', map { $_ isa SoN::MOP::Type ? $_->name : $_ // 'undef' } @r;
    return;
}
my $UNKNOWN = SoN::MOP::Type->named('Unknown');
my @TYPED  = qw(Add Subtract Multiply Negate And Or DefinedOr Phi Ref Assign CompoundAssign Constant Concat Repeat Coerce Print Count);
my @OPEN   = qw(LexicalAccess LexicalAccess FieldAccess Parameter Subscript ArgsSource);
my @SEES   = qw(Defined Return ArrayLiteral HashLiteral VarDecl Call);
my %A_LIST = map { $_ => 1 } qw(Return VarDecl);
my @CALLS  = qw(abs join int shift index length nonesuch lc keys binmode);
for my $round ( 1 .. 60 ) {
    my $f = SoN::IR::NodeFactory->new;
    @MADE = ( $f->make('Start'), $f->make_cfg('Region') );
    push @MADE, map { $f->make( 'Constant', value => $_->[0], const_type => $_->[1] ) } [ 0, 'integer' ], [ 'a', 'string' ], [ 'x', 'regex' ], [ undef, 'undef' ];
    local %SoN::FromOptree::ARGS_COPY;
    for ( 1 .. 80 ) {
        my $op   = pick( @ops, (@TYPED) x 4, (@OPEN) x 4, (@SEES) x 3 );
        my %args = args_for( $f, $op );
        # (an operand is a node or none; a list may stand only where no type is asked of it)
        $args{inputs} = [ map { ref $_ eq 'ARRAY' && !$A_LIST{$op} ? pick(@MADE) : $_ } ( $args{inputs} // [] )->@* ];
        push $args{inputs}->@*, pick(@MADE) while $op =~ /\A(?:Assign|CompoundAssign|Add|Concat|Coerce)\z/ && $args{inputs}->@* < 2;
        $args{values}  = delete $args{inputs}, $args{region} //= $MADE[1] if $op eq 'Phi';
        $args{symbol}  = pick(qw($a $b @c %d)), $args{sigil} = substr $args{symbol}, 0, 1 if $op eq 'LexicalAccess';
        $args{place}   = pick( 0, 1 ) if $op eq 'LexicalAccess';
        $args{targets} = pick( undef, 0, 1, 2 ) if $op eq 'Assign';
        $args{const_type} = pick(qw(regex integer string)) if $op eq 'Constant';
        if ( $op eq 'Call' ) { $args{dispatch_kind} = pick(qw(builtin builtin direct method)); $args{name} = pick(@CALLS) }
        # (mostly what a program has: operands that are there, of the everyday types)
        my @typed = grep { type_of($_) =~ /\A(?:Int|Num|Str|Array|HashRef|Code|Undef|Maybe\[Int\])\z/ } @MADE;
        $args{inputs} = [ map { pick(@typed) } 1 .. ( $op =~ /\A(?:Ref|Negate)\z/ ? 1 : 2 ) ]
            if @typed && $op =~ /\A(?:Add|Subtract|Multiply|Negate|And|Or|DefinedOr|Phi|Ref|Assign|Call)\z/ && rand() < 0.6;
        delete @args{qw(left right operand)};
        $args{values} = delete $args{inputs} if $op eq "Phi" && $args{inputs};
        delete @args{qw(nonsense compat_class predecessors stamp)};
        $args{stamp} = SoN::MOP::Type->named( rand() < 0.6 ? 'Unknown' : pick( @all, (qw(Int Num Str)) x 8 ) ) if $op ne 'Phi' || rand() < 0.9;
        $args{stamp} = pick(@OBJECT) if $args{stamp} && $op ne 'Phi' && rand() < 0.15;
        my $how = $op =~ /\A(?:If|Proj|Region|Loop|PackageMark|Exc|Leave)\z/ ? 'make_cfg' : pick(qw(make make_unique));
        my $n = eval { $f->$how( $op, %args ) } // next;
        $n->set_mem_in( pick(@MADE) ) if rand() < 0.1 && !$n->mem_operand;
        $SoN::FromOptree::ARGS_COPY{ refaddr $n } = $n if $op eq 'Subscript' && rand() < 0.5;
        push @MADE, $n;
    }
    # (subs as they are written: arguments put in variables, then used, one graph each)
    my %program;
    for my $p ( 1 .. 12 ) {
        my @v    = map { "\$v$p$_" } 0, 1;
        my $var  = sub ( $s, %a ) { $f->make( 'LexicalAccess', targ => $p, sigil => '$', symbol => $s, stamp => $UNKNOWN, %a ) };
        my $int  = $f->make( 'Constant', value => 100 + $p, const_type => 'integer', stamp => SoN::MOP::Type->named('Int') );
        my $args = $f->make( 'ArgsSource', stamp => $UNKNOWN );
        my $elem = $f->make( 'Subscript', inputs => [ $args, $int ], stamp => $UNKNOWN );
        $SoN::FromOptree::ARGS_COPY{ refaddr $elem } = $elem if rand() < 0.5;
        my $of = pick( $args, $elem, $MADE[2], map { $f->make( 'Call', dispatch_kind => 'builtin', name => $_, inputs => [ pick( $args, $MADE[2] ) ], stamp => $UNKNOWN ) } qw(shift shift pop) );
        my @reads = ( $elem, ( map { $var->($_), $var->( $_, place => 1 ) } @v ), $f->make( 'Parameter', index => $p, stamp => $UNKNOWN ), $f->make( 'FieldAccess', field_index => $p, field_stash => 'C', stamp => $UNKNOWN ) );
        my @body = ( $of, $f->make( 'Assign', inputs => [ ( map { $var->($_) } @v[ 0 .. rand 2 ] ), $of ], targets => pick( undef, 1, 2 ), stamp => $UNKNOWN ) );
        for ( 1 .. 1 + rand 5 ) {
            my $r  = pick(@reads);
            my $op = pick(qw(Add Concat Repeat CellRead Count MakeCell Return Defined ArrayLiteral Assign Assign Not));
            $r = $f->make( 'Coerce', from_repr => 'Str', to_repr => 'Num', inputs => [$r], stamp => $UNKNOWN ) if rand() < 0.2;
            push @body, $f->make( $op, inputs => [ ( pick( $r, $MADE[2] ) ) x ( $op =~ /\A(?:Add|Concat|Repeat)\z/ ), $op eq 'Assign' ? pick(@reads) : (), $r ],
                $op eq 'Return' ? () : ( stamp => pick( $UNKNOWN, SoN::MOP::Type->named('Int') ) ), rand() < 0.2 ? ( mem => $of ) : () );
        }
        push @body, $f->make( 'Print', inputs => [ ( $f->make( 'Constant', value => 1, const_type => 'boolean', stamp => SoN::MOP::Type->named('Boolean') ) ) x 2 ], has_filehandle => pick( 0, 1 ) );
        push @MADE, @reads, @body;
        $program{"p$p"} = SoN::IR::Graph->new( start => $MADE[0], returns => \@body );
        next if $p % 4;
        # (a loop's variable, whose next value is a merge listed after it)
        my $loop = $f->make_cfg( 'Loop', inputs => [ $MADE[1], $MADE[1] ] );
        my $phi  = $f->make( 'Phi', region => $loop, values => [ $int ], stamp => $UNKNOWN );
        my $next = $f->make( 'Or', inputs => [ $int, $int ], stamp => $UNKNOWN );
        $phi->set_backedge($next);
        push @MADE, $phi, $next;
        $program{"p$p"} = SoN::IR::Graph->new( start => $MADE[0], returns => [$phi] );
    }
    my %graphs = ( none => undef, %program );
    for my $name (qw(b a c)) {
        $graphs{$name} = SoN::IR::Graph->new( start => $MADE[0], returns => [ grep { rand() < 0.2 } @MADE ] );
    }
    my %known = map { ( refaddr $_ => $_ ) } @MADE;
    my $stamps = sub ($after) { say "$round $after: ", join ' ', map { type_of($_) } @MADE };
    $stamps->('made');
    B::SoN::_forget_types();
    for my $n (@MADE) {
        next if grep { ref $_ eq 'ARRAY' } ( $n->inputs // [] )->@*;
        told( "$round derived " . $n->operation, sub { B::SoN::_derived_type($n) } );
    }
    my $count = sub { told( "$round unknown", sub { B::SoN::_count_unknown_stamps( \%graphs ) } ) };
    my $sites = sub {
        told( "$round $_ sites", sub { map { ( $_->[0]->id, @$_[ 1 .. 3 ] ) } B::SoN::_coercion_sites( $graphs{$_} ) } ) for qw(a b c);
    };
    # (each by itself, its nodes' types still open)
    for my $name (qw(backward merges)) {
        my $pass = $name eq 'merges' ? \&B::SoN::_stamp_merges : \&B::SoN::_infer_backward;
        B::SoN::_forget_types();
        $pass->( { $_ => $program{$_} } ), say "$round $name $_: ", join ' ', map { $_->id . '=' . type_of($_) } $program{$_}->nodes->@* for sort keys %program;
        $stamps->($name);
    }
    my %pass = (
        untyped => sub {
            for my $g (qw(a b c)) {
                told( "$round $g untyped " . ( $_ // 'all' ), sub { map { $_->id } B::SoN::_untyped( $graphs{$g}, $_ ) } ) for undef, qw(Call Subscript FieldAccess);
            }
        },
        settled => sub { told( "$round settled $_", sub { B::SoN::_settled( 'here', $graphs{$_} ) } ) for qw(a b a) },
        set     => sub { my ( $n, $t ) = ( pick(@MADE), pick( @all, 'Int', @OBJECT ) ); B::SoN::_set_type( $graphs{ pick(qw(a b c)) }, $n, $t ) if $n->isa('SoN::IR::Value') },
        merges  => sub { B::SoN::_stamp_merges( \%graphs ) },
        derived => sub { B::SoN::_stamp_derived( \%graphs ) },
        backward => sub { B::SoN::_infer_backward( \%graphs ) },
        sites   => $sites,
        forget  => sub { B::SoN::_forget_types() },
    );
    for my $name ( ( map { pick( sort keys %pass ) } 1 .. 10 ), qw(backward merges derived merges sites) ) {
        $pass{$name}->();
        $stamps->($name);
        $count->();
    }
    told( "$round coerced", sub { B::SoN::_insert_type_coercions( \%graphs, {} ) } );
    $stamps->('coerced');
    say "$round inputs: ", join ' ', map { join ',', map { ref $_ && ref $_ ne 'ARRAY' ? $_->id : ref $_ } ( $_->inputs // [] )->@* } @MADE;
    $count->();
    $sites->();
    told( "$round bad type", sub { B::SoN::_set_type( $graphs{a}, $MADE[2], 'Nonesuch' ) } );
}
