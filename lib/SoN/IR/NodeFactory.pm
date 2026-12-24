# ABOUTME: Factory for Chalk IR nodes with hash consing for data nodes.
# ABOUTME: make() deduplicates data nodes by content hash; make_cfg() creates unique CFG nodes.
use 5.42.0;
use utf8;
use experimental 'class';
use SoN ();
no warnings 'experimental::class';

use Scalar::Util qw(blessed);
use SoN::IR::Stamp;
use B::SoN::TypeLibrary;
use SoN::IR::Node::Constant;
use SoN::IR::Node::Phi;
use SoN::IR::Node::Add;
use SoN::IR::Node::Subtract;
use SoN::IR::Node::Multiply;
use SoN::IR::Node::Divide;
use SoN::IR::Node::Modulo;
use SoN::IR::Node::Power;
use SoN::IR::Node::Concat;
use SoN::IR::Node::NumEq;
use SoN::IR::Node::NumNe;
use SoN::IR::Node::NumLt;
use SoN::IR::Node::NumGt;
use SoN::IR::Node::NumLe;
use SoN::IR::Node::NumGe;
use SoN::IR::Node::NumCmp;
use SoN::IR::Node::StrEq;
use SoN::IR::Node::StrNe;
use SoN::IR::Node::StrLt;
use SoN::IR::Node::StrGt;
use SoN::IR::Node::StrLe;
use SoN::IR::Node::StrGe;
use SoN::IR::Node::StrCmp;
use SoN::IR::Node::And;
use SoN::IR::Node::Or;
use SoN::IR::Node::BitAnd;
use SoN::IR::Node::BitOr;
use SoN::IR::Node::BitXor;
use SoN::IR::Node::LeftShift;
use SoN::IR::Node::RightShift;
use SoN::IR::Node::Assign;
use SoN::IR::Node::Repeat;
use SoN::IR::Node::Match;
use SoN::IR::Node::NotMatch;
use SoN::IR::Node::DefinedOr;
use SoN::IR::Node::Xor;
use SoN::IR::Node::Range;
use SoN::IR::Node::Yada;
use SoN::IR::Node::IsaOp;
use SoN::IR::Node::Not;
use SoN::IR::Node::Negate;
use SoN::IR::Node::Complement;
use SoN::IR::Node::Defined;
use SoN::IR::Node::UnaryPlus;
use SoN::IR::Node::Increment;
use SoN::IR::Node::Ref;
use SoN::IR::Node::RefType;
use SoN::IR::Node::Length;
use SoN::IR::Node::Count;
use SoN::IR::Node::Slice;
use SoN::IR::Node::LexicalAccess;
use SoN::IR::Node::FieldAccess;
use SoN::IR::Node::EntryDef;
use SoN::IR::Node::ArgsSource;
use SoN::IR::Node::Wantarray;
use SoN::IR::Node::Delete;
use SoN::IR::Node::ElemRestore;
use SoN::IR::Node::LocalAlias;
use SoN::IR::Node::Exists;
use SoN::IR::Node::MakeCell;
use SoN::IR::Node::CellRead;
use SoN::IR::Node::CellWrite;
use SoN::IR::Node::CellParam;
use SoN::IR::Node::Parameter;
use SoN::IR::Node::Subscript;
use SoN::IR::Node::Lvalue;
use SoN::IR::Node::Call;
use SoN::IR::Node::HashLiteral;
use SoN::IR::Node::ListAppend;
use SoN::IR::Node::ArrayLiteral;
use SoN::IR::Node::Interpolate;
use SoN::IR::Node::AnonSub;
use SoN::IR::Node::RegexMatch;
use SoN::IR::Node::EntryWrite;
use SoN::IR::Node::RegexSubst;
use SoN::IR::Node::RegexSubstCount;
use SoN::IR::Node::Chomp;
use SoN::IR::Node::Transliterate;
use SoN::IR::Node::TransliterateCount;
use SoN::IR::Node::ChompValue;
use SoN::IR::Node::Copy;
use SoN::IR::Node::AliasList;
use SoN::IR::Node::ReadOnly;
use SoN::IR::Node::RegexCapture;
use SoN::IR::Node::Print;
use SoN::IR::Node::EnvRead;
use SoN::IR::Node::NewObject;
use SoN::IR::Node::FieldInit;
use SoN::IR::Node::SubDefined;
use SoN::IR::Node::TryCatch;
use SoN::IR::Node::PostfixDeref;
use SoN::IR::Node::CompoundAssign;
use SoN::IR::Node::BacktickExpr;
use SoN::IR::Node::VarDecl;
use SoN::IR::Node::ListAssign;
use SoN::IR::Node::TernaryExpr;
use SoN::IR::Node::StructRef;
use SoN::IR::Node::StructFieldAccess;
use SoN::IR::Node::Start;
use SoN::IR::Node::MemStart;
use SoN::IR::Node::Return;
use SoN::IR::Node::Unwind;
use SoN::IR::Node::Exc;
use SoN::IR::Node::PackageMark;
use SoN::IR::Node::Leave;
use SoN::IR::Node::If;
use SoN::IR::Node::Proj;
use SoN::IR::Node::Region;
use SoN::IR::Node::Loop;
use SoN::IR::Node::ExpressionList;
use SoN::IR::Node::Coerce;

my %DATA_CLASSES = map { $_ => "SoN::IR::Node::$_" } qw(
    Constant Phi
    Add Subtract Multiply Divide Modulo Power Concat
    NumEq NumNe NumLt NumGt NumLe NumGe NumCmp
    StrEq StrNe StrLt StrGt StrLe StrGe StrCmp
    And Or BitAnd BitOr BitXor LeftShift RightShift
    Assign Repeat Match NotMatch DefinedOr Xor Range Yada IsaOp
    Not Negate Complement Defined UnaryPlus Increment Ref RefType Length Count
    LexicalAccess FieldAccess EntryDef EntryWrite ArgsSource Wantarray Exists Delete ElemRestore LocalAlias CellRead CellParam Parameter Subscript Slice Lvalue
    Call HashLiteral ArrayLiteral ListAppend MakeCell CellWrite
    Interpolate AnonSub
    RegexMatch RegexSubst RegexSubstCount RegexCapture
    Chomp ChompValue Transliterate TransliterateCount Print EnvRead SubDefined TryCatch
    PostfixDeref CompoundAssign BacktickExpr VarDecl ListAssign
    TernaryExpr StructRef StructFieldAccess
    ExpressionList
    Start MemStart Return Unwind
    Coerce Copy ReadOnly AliasList
    NewObject FieldInit
);

# CFG ops that are NEVER hash-consed via make_cfg (each call allocates fresh).
# Start/Return/Unwind appear in %DATA_CLASSES too — they are hash-consed when
# constructed via make() (legacy Bootstrap API shape) but allocated fresh
# when constructed via make_cfg() (every call gets a unique cfg_counter id).
# Callers picking between the two pick by semantic intent: make() for shared
# entry/exit/sentinel positions, make_cfg() for per-statement control nodes.
my %CFG_CLASSES = map { $_ => "SoN::IR::Node::$_" } qw(
    Start Return Unwind If Proj Region Loop PackageMark Exc Leave
);

# Ops that have CFG semantics (per-position identity, never hash-consed
# by content) but are constructed via make() rather than make_cfg().
# Mirrors Bootstrap::IR::NodeFactory's %CFG_OPS. Start/Return/Unwind are
# NOT in this set — they go through the hash-cons path in make() to
# match Bootstrap's permissive-make-of-Start behavior.
my %ROUTED_CFG = map { $_ => 1 } qw(If Proj Region Phi Loop);

# Per-op input-keyword mapping. Mirrors Bootstrap's %INPUT_SPECS:
# Actions.pm passes named params (control => ..., condition => ...,
# value => ...) and make() translates those into inputs => [...] in the
# order listed. Applies to both ROUTED_CFG ops and hash-consed CFG-like
# ops (Return/Unwind), so callers can use either inputs => [...] or
# named-keyword shape — typed factory handles both.
my %INPUT_SPECS = (
    If     => ['control', 'condition'],
    Proj   => ['source'],
    Region => ['controls'],
    Loop   => ['entry_ctrl', 'backedge_ctrl'],
    Return => ['value'],   # though Actions uses inputs => [$ctrl, $val]
    Unwind => ['value'],
    # Phi has its own handler at make() top
);

# A ref to a flag a block eval's walk sets (FromOptree's _handle_entertry):
# made while it is set, a value that may die marks the eval -- if unused it
# is dropped from the graph, and perl would still have died making it.
$SoN::IR::NodeFactory::MAY_DIE = undef;

sub SoN::IR::NodeFactory::_negative_constant_index ($in) {
    my $e = ref $in eq 'ARRAY' ? $in->[0] : undef;
    my $i = blessed($e) && $e->isa('SoN::IR::Node::Subscript') ? $e->inputs->[1] : undef;
    $i = $i->inputs->[0] while blessed($i) && $i->isa('SoN::IR::Node::Coerce');
    return blessed($i) && $i->isa('SoN::IR::Node::Constant') && ( $i->value // 0 ) =~ /\A-\d+\z/;
}

# _index_not_before_start(\@inputs) -- a Ref's element is at an index that is
# a constant not before the start (`\$a[0]`): it cannot die.
sub SoN::IR::NodeFactory::_index_not_before_start ($in) {
    my $e = ref $in eq 'ARRAY' ? $in->[0] : undef;
    my $i = blessed($e) && $e->isa('SoN::IR::Node::Subscript') ? $e->inputs->[1] : undef;
    $i = $i->inputs->[0] while blessed($i) && $i->isa('SoN::IR::Node::Coerce');
    return blessed($i) && $i->isa('SoN::IR::Node::Constant') && ( $i->const_type // '' ) eq 'integer' && ( $i->value // '' ) =~ /\A\+?\d+\z/;
}

# $MADE_MAY_DIE: when set (a hashref), every may-die node make() returns is
# recorded (refaddr => node), so the walk can tell whether one was dropped.
$SoN::IR::NodeFactory::MADE_MAY_DIE = undef;

# $SITE: [file, line] of the statement the walk is in (FromOptree's _step),
# for a node that names where it dies.
$SoN::IR::NodeFactory::SITE = undef;
# $STRICT_REFS: whether `strict refs` holds at the statement being walked.
$SoN::IR::NodeFactory::STRICT_REFS = 0;
# $WHOLE_DEREF_DIES: the op being walked reads a whole array or hash through
# a reference where perl may die (FromOptree's _op_whole_deref_may_die).
$SoN::IR::NodeFactory::WHOLE_DEREF_DIES = 0;

# $ON_VALUE: a hook FromOptree sets per step, given each new value node.
$SoN::IR::NodeFactory::ON_VALUE = undef;

# _may_die($op, \@inputs) -- a division or modulus by what may be zero, or a
# reference to an array element (one before the start dies). A % and, under
# `use integer`, a / divide by what the constant truncates to.
sub SoN::IR::NodeFactory::_may_die ($op, $in, $integer = 0) {
    return 0 unless ref $in eq 'ARRAY';
    if ($op eq 'Divide' || $op eq 'Modulo') {
        my $d = $in->[1];
        $d = $d->inputs->[0] while blessed($d) && $d->isa('SoN::IR::Node::Coerce');
        return !( blessed($d) && $d->isa('SoN::IR::Node::Constant')
            && ($d->const_type // '') =~ /\A(?:integer|number)\z/ && ( $integer || $op eq 'Modulo' ? int( $d->value // 0 ) : $d->value // 0 ) != 0 );
    }
    if ($op eq 'Ref') {
        my $e = $in->[0];
        return 0 unless blessed($e) && $e->isa('SoN::IR::Node::Subscript');
        my $c = $e->inputs->[0];
        my $t = blessed($c) && $c->can('stamp') && $c->stamp ? $c->stamp->type : '';
        return $t !~ /\AHash/;
    }
    return 0;
}

# _reference_type(\@inputs) -> the type of a reference to the place the first
# input names: a variable's or dereference's by its sigil, an element's a
# scalar's; undef for any other operand (B::SoN::_derived_type types those).
sub SoN::IR::NodeFactory::_reference_type ($in) {
    my $x = ref $in eq 'ARRAY' ? $in->[0] : undef;
    return undef unless blessed($x) && $x->operation =~ /\A(?:LexicalAccess|EntryDef|PostfixDeref|Subscript)\z/;
    my $sigil = $x->operation eq 'Subscript' ? '$' : $x->sigil // '';
    return { '$' => 'ScalarRef', '@' => 'ArrayRef', '%' => 'HashRef' }->{$sigil};
}

class SoN::IR::NodeFactory {
    # Statement-effect ops: ops whose occurrences are distinct side effects
    # (a store, a call, a substitution, a guarded block — and a MATCH: it
    # executes against its subject and writes capture state, so two
    # textually-identical matches at different program points are distinct
    # effects with their own capture records; likewise qx``). control_in is
    # excluded from the content hash, so hash-consing these would collapse
    # two textually-identical effects into one node and silently drop or
    # stale-serve the second (whole-branch review C3; 019eb6ff item 1).
    # This table is a SHARED contract: make() gives these ops per-call
    # identity, the Block control-chain fixup in Actions.pm threads exactly
    # this set via set_control_in, and the LLVM backend's chain/branch
    # collectors read it. Keep it the single source.
    our %STATEMENT_EFFECT_OPS = map { $_ => 1 } qw(
        Assign CompoundAssign RegexSubst TryCatch Call
        RegexMatch Match NotMatch BacktickExpr Print
    );

    # Allocation ops: aggregate literal constructors. Each occurrence
    # ALLOCATES (the Call(new) precedent) — `[1,2]` and `[1,2]` are two
    # distinct arrays, so hash-consing them to one node made one malloc
    # that the two "distinct" refs silently aliased (019eb6ff item 4).
    # Per-call identity like the statement effects, but NOT in
    # %STATEMENT_EFFECT_OPS: allocations are value-producing and are not
    # control-threaded by the Block fixup.
    # MakeCell and CellWrite join them for the same reason one lattice member
    # over: each OCCURRENCE is an event, not a value. Two structurally
    # identical MakeCells are two DIFFERENT cells -- hash-consing them is
    # exactly the `for my $i (1..3) { push @s, sub { $i } }` -> 3,3,3
    # miscompile, where one node with three EXECUTIONS must yield three cells.
    # Two CellWrites of the same value to the same cell are likewise two
    # distinct events on the memory chain.
    our %ALLOC_OPS = map { $_ => 1 } qw(ArrayLiteral HashLiteral MakeCell CellWrite);

    # Aggregate LITERAL CONSTRUCTORS. Not operators: `[1,2]` yields a ref to
    # the array it just built, and no TypeLibrary signature describes that —
    # result_for returns undef for both. Their type comes from the syntax that
    # built the node, not from a signature, so it is stated here.
    #
    # The OPERATORS that used to sit in this table (RefType, Defined,
    # RegexMatch, NotMatch, Not) are gone from it. What an operator yields is a
    # fact about the OPERATOR, and those live in B::SoN::TypeLibrary — asked
    # for below rather than copied here, so the two cannot drift. Do NOT add an
    # op here to silence an untyped-node failure: if TypeLibrary cannot say,
    # that is an open question, and a literal here makes it a wrong answer.
    # The LITERAL CONSTRUCTORS that used to sit here (ArrayLiteral, HashLiteral) are
    # gone from it too, but for the opposite reason: TypeLibrary cannot say
    # what they yield, because there is no operator and no operand to ask
    # about. That makes their type a fact about the CLASS, and each now
    # declares it via default_stamp_type (see SoN::IR::Node::ArrayLiteral).
    #
    # Nothing is left to tabulate. The table is retired rather than kept empty:
    # an empty one is an invitation to refill it, which is what this comment
    # exists to refuse.

    field %cache;
    field $cfg_counter = 0;

    # Every SoN::IR::Value carries a stamp — undef is not a state a value
    # node may be in (see SoN::IR::Value). Rather than require all ~80
    # construction sites to remember, the guarantee is established once here,
    # at the single chokepoint every data node passes through.
    #
    # `Unknown` is the fallback because it is an ANSWER, not an absence: a
    # real lattice member with defined join/meet, so downstream inference can
    # compute with it. A caller that KNOWS the type still passes it and wins —
    # this only fills the gap where nothing was said.
    # A stamp is a SoN::IR::Stamp OBJECT, not a type name -- the serializer
    # reads $node->stamp->type and Stamp::join operates on the objects. A
    # plain string here would satisfy `defined` and then die at serialization.
    method _default_stamp($op_name, %args) {
        return %args if defined $args{stamp};
        my $class = $DATA_CLASSES{$op_name} // $CFG_CLASSES{$op_name};
        return %args unless $class && $class->isa('SoN::IR::Value');
        # ASK, DO NOT COPY. result_for with NO OPERANDS answers for exactly the
        # ops whose result is fixed by the operation itself (`!$x` is Boolean
        # however wide $x is, `ref($x)` is Str). Those five used to be copied
        # into a table here; the copy is gone, because what an operator yields
        # is a fact about the OPERATOR and B::SoN::TypeLibrary already states
        # it. A join op (Add) reached with no operands returns undef, as does
        # an op the table does not describe.
        #
        # A node kind that knows its OWN type is not stamped here: it declares
        # default_stamp_type, and SoN::IR::Value's ADJUST consults that.
        # Leaving the stamp unset is what lets the class answer -- anything set
        # here arrives as an EXPLICIT stamp and would outrank the class's own
        # fact, stamping `[]` as Unknown. Test the VALUE, not just `can`: every
        # Value inherits the base sub, which returns undef for the vast
        # majority that have no such fact.
        return %args if $class->default_stamp_type;

        # A REFERENCE IS TYPED BY THE PLACE IT IS TO, whatever that holds.
        if ( $op_name eq 'Ref' && !$args{each}
                && ( my $type = SoN::IR::NodeFactory::_reference_type( $args{inputs} ) ) ) {
            $args{stamp} = SoN::IR::Stamp->new( type => $type );
            return %args;
        }

        # Unknown otherwise. It is an ANSWER, not an absence: a real lattice
        # member with defined join/meet, so downstream inference can compute
        # with it, and it is what a Subscript or a Call honestly is at
        # construction time.
        $args{stamp} = SoN::IR::Stamp->new(
            type => B::SoN::TypeLibrary::result_for($op_name) // 'Unknown'
        );
        return %args;
    }

    method _register_consumers($node, %args) {
        # A memory operand (`mem`) is a use like the inputs, registered after
        # them: where wire v1 had it, as the last input.
        my $inputs = [ ( $args{inputs} // [] )->@*, ( defined $args{mem} ? $args{mem} : () ) ];
        for my $input ($inputs->@*) {
            next unless defined $input;
            if ( ref($input) eq 'ARRAY' ) {
                for my $elem ($input->@*) {
                    next unless defined $elem;
                    $elem->add_consumer($node);
                }
            }
            else {
                $input->add_consumer($node);
            }
        }
    }

    # Permissive node construction. Accepts both data ops (hash-consed by
    # content) and CFG-routed ops (If/Proj/Region/Phi/Loop — allocated
    # fresh per call with a counter-suffixed id, mirroring Bootstrap's
    # %CFG_OPS shape). This matches Bootstrap::IR::NodeFactory::make()'s
    # behavior so Actions.pm can route every call through the typed
    # factory without distinguishing between make() and make_cfg() shapes.
    method make($op_name, %args) {
        # A DEMOTED FOREACH ITERATOR IS ITS ELEMENT while its body is walked
        # (SoN::FromOptree::%ITER_ELEMENT, aliases-as-places): its slot read
        # is the element read at that version, its slot as a target the element.
        if ( $op_name eq 'LexicalAccess' && %SoN::FromOptree::ITER_ELEMENT && defined $args{targ}
                && ( $args{sigil} // '' ) eq '$' && ( my $el = $SoN::FromOptree::ITER_ELEMENT{ $args{targ} } ) ) {
            return $self->make('Subscript', kind => 'array', inputs => [ $el->@* ],
                map { exists $args{$_} ? ( $_ => $args{$_} ) : () } qw(mem stamp place));
        }
        # A reference to an element counts only with an index before the start
        # (`\$a[-5]`): the walk makes alias references (`\$a[$i]` for a
        # foreach) it may not use, and those cannot die.
        my $may_die = SoN::IR::NodeFactory::_may_die($op_name, $args{inputs}, $args{integer})
            && ( $op_name ne 'Ref' || SoN::IR::NodeFactory::_negative_constant_index($args{inputs}) );
        my $node = $self->_make($op_name, %args);
        # Remembered as made, so a walk that never reaches it can refuse the
        # graph rather than drop a die perl would run.
        $SoN::IR::NodeFactory::MADE_MAY_DIE->{ Scalar::Util::refaddr($node) } = $node
            if $may_die && $SoN::IR::NodeFactory::MADE_MAY_DIE && blessed($node);
        return $node;
    }

    method _make($op_name, %args) {
        %args = $self->_default_stamp($op_name, %args);
        # A DIVISION THAT MAY DIE names its eval and its site (Divide's).
        if (( $op_name eq 'Divide' || $op_name eq 'Modulo' )
                && SoN::IR::NodeFactory::_may_die($op_name, $args{inputs}, $args{integer})) {
            $args{eval_id} //= $SoN::FromOptree::EVAL_ID
                if $SoN::FromOptree::IN_EVAL_BODY && defined $SoN::FromOptree::EVAL_ID;
            @args{qw(file line)} = $SoN::IR::NodeFactory::SITE->@*
                if $SoN::IR::NodeFactory::SITE && !defined $args{line};
        }
        # A REFERENCE TO AN ELEMENT THAT MAY DIE (an array's, at an index
        # that may be before the start), taken where it stands, names its
        # site (Ref's).
        if ($op_name eq 'Ref' && ref $args{inputs} eq 'ARRAY' && $args{inputs}->@* == 1 && defined $args{mem}
                && SoN::IR::NodeFactory::_may_die($op_name, $args{inputs}, $args{integer})
                && !SoN::IR::NodeFactory::_index_not_before_start($args{inputs})) {
            @args{qw(file line)} = $SoN::IR::NodeFactory::SITE->@[0, 1]
                if $SoN::IR::NodeFactory::SITE && !defined $args{line};
        }
        # A SCALAR DEREF names them too, and strict refs (PostfixDeref's). So
        # does a WHOLE ARRAY OR HASH read through a reference where perl may
        # die -- `@$a > 0`, `my %c = %$h` of an undef under strict refs:
        # "Can't use an undefined value as an ARRAY reference at FILE line N."
        # (in an lvalue context -- foreach, keys, a call's argument -- perl
        # makes the array instead, and dies of nothing).
        if ($op_name eq 'PostfixDeref' && ( ( $args{sigil} // '' ) eq '$'
                || $SoN::IR::NodeFactory::WHOLE_DEREF_DIES && ( $args{sigil} // '' ) =~ /\A[\@%]\z/ )) {
            $args{eval_id} //= $SoN::FromOptree::EVAL_ID
                if $SoN::FromOptree::IN_EVAL_BODY && defined $SoN::FromOptree::EVAL_ID;
            @args{qw(file line)} = $SoN::IR::NodeFactory::SITE->@*
                if $SoN::IR::NodeFactory::SITE && !defined $args{line};
            $args{strict} //= $SoN::IR::NodeFactory::STRICT_REFS ? 1 : 0;
            $args{package} //= $SoN::FromOptree::CURRENT_PACKAGE // 'main';
        }
        # A division names its own eval (below), which catches its die there:
        # only what does not (an element reference no site names) marks the
        # eval. One that names its site stands on the body's chain, where it
        # dies, and the eval catches it there.
        $$SoN::IR::NodeFactory::MAY_DIE = 1
            if $SoN::IR::NodeFactory::MAY_DIE && SoN::IR::NodeFactory::_may_die($op_name, $args{inputs}, $args{integer})
            && $op_name ne 'Divide' && $op_name ne 'Modulo'
            && !( $op_name eq 'Ref' && defined $args{line} );

        # Phi has historical CFG-style identity in Bootstrap (never
        # deduplicated) but SoN::IR::Node::Phi takes `region` as a
        # named :param and the values arrayref as `inputs`. Bootstrap's
        # legacy call shape passes `region => ..., values => ...` — keep
        # that shape working here.
        if ($op_name eq 'Phi') {
            my $class = $DATA_CLASSES{Phi};
            my $region = delete $args{region};
            my $values = delete $args{values};
            $cfg_counter++;
            my $id = "Phi#${cfg_counter}";
            my $node = $class->new(
                id     => $id,
                region => $region,
                inputs => (defined $values ? $values : []),
                %args,
            );
            # Register consumers from the values arrayref AND the region.
            # The region is a use-def input even though it's tracked as a
            # named field rather than via inputs() — Bootstrap's
            # %INPUT_SPECS treats it the same way.
            if (defined $region) {
                $region->add_consumer($node);
            }
            if (defined $values) {
                for my $el ($values->@*) {
                    next unless defined $el;
                    $el->add_consumer($node);
                }
            }
            # The JSON loader (Serialize::JSON::_deserialize_graph) builds a
            # deserialized Phi's inputs via `inputs => [...]`, not `values`,
            # so $values is undef on that path and the loop above never
            # runs. Register consumers from the plain `inputs` key too, via
            # the same generic helper make_cfg() uses, so a round-tripped
            # Phi's init input gets back-registered. Mutually exclusive with
            # the $values branch above (a caller passes one key or the
            # other, never both) and safe against the loader's deferred
            # loop-Phi backedge patch: the forward-referenced backedge is
            # excluded from `inputs` at construction time and wired later
            # via Phi::set_backedge, which does its own add_consumer.
            elsif (defined $args{inputs}) {
                $self->_register_consumers($node, inputs => $args{inputs});
            }
            $cache{$id} = $node;
            return $node;
        }

        # Routed-CFG ops: allocated fresh, never hash-consed. They have
        # CFG semantics (distinct positions in control flow) but used to
        # be constructed via Bootstrap::make() rather than make_cfg.
        # Treat them like make_cfg() for identity, like make() for caller
        # convenience.
        # Translate Bootstrap's named-input keywords into inputs => [...]
        # in declared order. Applies to any op with an INPUT_SPECS entry;
        # callers using inputs => [...] directly pass through unchanged.
        # Mirrors Bootstrap::IR::NodeFactory::make's behavior.
        if (exists $INPUT_SPECS{$op_name} && !exists $args{inputs}) {
            my @inputs;
            for my $name ($INPUT_SPECS{$op_name}->@*) {
                push @inputs, delete $args{$name};
            }
            $args{inputs} = \@inputs;
        }

        if (exists $ROUTED_CFG{$op_name}) {
            my $class = $CFG_CLASSES{$op_name}
                or die "Unknown CFG node operation: $op_name";
            $cfg_counter++;
            my $id = "${op_name}#${cfg_counter}";
            my $node = $class->new( id => $id, %args );
            $self->_register_consumers($node, %args);
            $cache{$id} = $node;
            return $node;
        }

        # VarDecl is a statement-position side-effect node with per-position
        # (counter) identity, like Return/Unwind: two textually-identical
        # declarations in different control positions are distinct nodes,
        # each carrying its own control_in decoration. Allocate a fresh id
        # per call; never hash-cons by content.
        if ($op_name eq 'VarDecl') {
            my $class = $DATA_CLASSES{VarDecl};
            $cfg_counter++;
            my $id = "VarDecl#${cfg_counter}";
            my $node = $class->new( id => $id, %args );
            $self->_register_consumers($node, %args);
            $cache{$id} = $node;
            return $node;
        }

        # ListAssign has the same per-position identity semantics as VarDecl:
        # each list declaration occupies a distinct control position.
        if ($op_name eq 'ListAssign') {
            my $class = $DATA_CLASSES{ListAssign};
            $cfg_counter++;
            my $id = "ListAssign#${cfg_counter}";
            my $node = $class->new( id => $id, %args );
            $self->_register_consumers($node, %args);
            $cache{$id} = $node;
            return $node;
        }

        # Statement-effect ops (see %STATEMENT_EFFECT_OPS above) get per-call
        # identity: every Assign (scalar rebind, element store, field store),
        # CompoundAssign, RegexSubst, TryCatch, and Call — any dispatch kind —
        # is a distinct side effect at its own control position. This subsumes
        # the earlier narrower carve-outs (Assign-over-lvalue, Call-method) and
        # the deleted ArrayWrite/HashWrite/FieldWrite per-call semantics.
        if (exists $STATEMENT_EFFECT_OPS{$op_name} || exists $ALLOC_OPS{$op_name}) {
            my $class = $DATA_CLASSES{$op_name}
                or die "Unknown node operation: $op_name";
            $cfg_counter++;
            my $id = "${op_name}#${cfg_counter}";
            my $node = $class->new( id => $id, %args );
            $self->_register_consumers($node, %args);
            # A SUB CALLED IN AN EVAL'S BODY: its die is in its own graph and
            # names no eval, so the call names the one it is caught by.
            $node->set_eval_id($SoN::FromOptree::EVAL_ID)
                if $op_name eq 'Call' && defined $SoN::FromOptree::EVAL_ID
                && ( $args{dispatch_kind} // '' ) ne 'builtin';
            # A CALL TO A SUB says where it is: what `caller` in the callee
            # answers, and (a method call) what perl's message names.
            $node->set_site($SoN::IR::NodeFactory::SITE->@*)
                if $op_name eq 'Call' && ( $args{dispatch_kind} // '' ) =~ /\A(?:method|dynamic_method|direct|indirect)\z/
                && $SoN::IR::NodeFactory::SITE;
            $cache{$id} = $node;
            return $node;
        }

        my $class = $DATA_CLASSES{$op_name}
            or die "Unknown data node operation: $op_name";

        # Create a temp node to compute content_hash
        my $tmp = $class->new( id => '_tmp', %args );
        my $hash = $tmp->content_hash();

        # Return cached node if one exists with this hash
        # ...UNLESS IT IS ANOTHER PAD SLOT. LexicalAccess identity leaves the pad
        # index out (one variable is at two indices in two subs), but one
        # factory builds one sub, where two indices are two variables: an
        # inner `my $s` shadowing an outer one hash-consed to the outer's
        # node, and `{ my $s = 50; $s += 1 } $s += 1` rebound the OUTER slot
        # (perl 1, emitted 2).
        if (exists $cache{$hash}) {
            my $hit = $cache{$hash};
            # A READ PINNED WHERE IT STANDS ELSEWHERE -- one through a
            # reference, in the other arm of an if, at the same memory -- is
            # not this one: made there, it is not made here (`$$r` read in
            # two arms spelled the second as the first's, out of its scope).
            if ( $SoN::IR::NodeFactory::ON_VALUE && defined $hit->control_in
                 && $SoN::FromOptree::PINNED_MAY_DIE{ Scalar::Util::refaddr($hit) } ) {
                my $node = $self->make_unique($op_name, %args);
                $SoN::IR::NodeFactory::ON_VALUE->($node);
                return $node;
            }
            return $hit unless $op_name eq 'LexicalAccess'
                && defined $args{targ} && ($hit->targ // '') ne $args{targ};
            return $self->make_unique($op_name, %args);
        }

        # On miss: re-create with content hash as id
        my $node = $class->new( id => $hash, %args );
        $self->_register_consumers($node, %args);
        $cache{$hash} = $node;
        # (a read of a tied aggregate is ordered as a call: FromOptree's hook)
        $SoN::IR::NodeFactory::ON_VALUE->($node) if $SoN::IR::NodeFactory::ON_VALUE;
        return $node;
    }

    # Construct a data node WITHOUT hash-consing, even when its op would
    # normally dedupe by content_hash. B::SoN's FromOptree scout walk (a
    # throwaway pre-pass detecting loop-carried slot mutation) builds
    # placeholder Constants that must stay independently identifiable by
    # object identity even when their content (e.g. value => 'scout') is
    # identical across placeholders — hash-consing them to one node would
    # silently break the mutation check ($after != $ph). Mirrors
    # SoN::IR::NodeFactory::make_unique.
    method make_unique($op_name, %args) {
        %args = $self->_default_stamp($op_name, %args);

        my $class = $DATA_CLASSES{$op_name}
            or die "Unknown data node operation: $op_name";
        $cfg_counter++;
        my $id = "${op_name}#unique${cfg_counter}";
        my $node = $class->new( id => $id, %args );
        $self->_register_consumers($node, %args);
        # (a Phi is a use of its region, as make's Phis are: a loop's Phis
        # are found from its Loop)
        $args{region}->add_consumer($node) if $op_name eq 'Phi' && defined $args{region};
        $cache{$id} = $node;
        return $node;
    }

    method make_cfg($op_name, %args) {
        my $class = $CFG_CLASSES{$op_name}
            or die "Unknown CFG node operation: $op_name";

        $cfg_counter++;
        my $id = "${op_name}#${cfg_counter}";
        my $node = $class->new( id => $id, %args );
        $self->_register_consumers($node, %args);
        return $node;
    }

    # Cache inspection / mutation API used by passes that walk the
    # full set of constructed data nodes (e.g. DCE). Mirrors the
    # Bootstrap factory's interface so passes can operate on either.
    # Cache keys are content_hash strings (same as each node's id()).
    method all_node_ids() {
        return [keys %cache];
    }

    method get_node($id) {
        return $cache{$id};
    }

    method remove_node($id) {
        my $node = delete $cache{$id};
        return defined $node ? 1 : 0;
    }

    method node_count() {
        return scalar keys %cache;
    }
}

# is_statement_node($op) -> bool
# True for ops the backend collectors treat as statement-position body
# members: VarDecl plus every statement-effect op (the shared
# %STATEMENT_EFFECT_OPS table). NOT control flow (If/Loop) — callers that
# also collect control add those explicitly. One predicate so adding an op
# to the table is a single-site change, not a sweep across the collectors.
sub SoN::IR::NodeFactory::is_statement_node {
    my ($op) = @_;
    return 0 unless defined $op;
    return 1 if $op eq 'VarDecl';
    return exists $SoN::IR::NodeFactory::STATEMENT_EFFECT_OPS{$op} ? 1 : 0;
}

SoN::XS::overlay('SoN::IR::NodeFactory');
