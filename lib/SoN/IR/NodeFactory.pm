# ABOUTME: Factory for Chalk IR nodes with hash consing for data nodes.
# ABOUTME: make() deduplicates data nodes by content hash; make_cfg() creates unique CFG nodes.
use 5.42.0;
use utf8;
use experimental 'class';
use SoN ();
no warnings 'experimental::class';

use Scalar::Util qw(blessed);
use SoN::MOP::Type;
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
use SoN::IR::Node::ScopeDrop;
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
        my $t = blessed($c) && $c->can('stamp') && $c->stamp ? $c->stamp->plain->name : '';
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
