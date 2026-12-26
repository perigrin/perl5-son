# ABOUTME: Tests for SoN::MOP::Type type lattice.
# ABOUTME: Verifies subtyping, meet/join operations per the formal Perl type paper.

use v5.42.0;
use Test2::V0;

use SoN::MOP::Type;

subtest 'All lattice types representable' => sub {
    for my $type (qw(Unknown Scalar Str Num Int Boolean Undef Ref
                      ScalarRef ArrayRef HashRef CodeRef Object DualVar None)) {
        my $stamp = SoN::MOP::Type->named($type);
        is($stamp->name, $type, "$type stamp created");
    }
};

subtest 'Subtyping: Int < Num < Str < Scalar' => sub {
    my $int    = SoN::MOP::Type->named('Int');
    my $num    = SoN::MOP::Type->named('Num');
    my $str    = SoN::MOP::Type->named('Str');
    my $scalar = SoN::MOP::Type->named('Scalar');

    ok($int->is_subtype($num),    'Int < Num');
    ok($int->is_subtype($str),    'Int < Str');
    ok($int->is_subtype($scalar), 'Int < Scalar');
    ok($num->is_subtype($str),    'Num < Str');
    ok($num->is_subtype($scalar), 'Num < Scalar');
    ok($str->is_subtype($scalar), 'Str < Scalar');

    ok(!$num->is_subtype($int),    'Num is not < Int');
    ok(!$scalar->is_subtype($str), 'Scalar is not < Str');
};

subtest 'DualVar is in Scalar but NOT in Str or Num' => sub {
    my $dualvar = SoN::MOP::Type->named('DualVar');
    my $scalar  = SoN::MOP::Type->named('Scalar');
    my $str     = SoN::MOP::Type->named('Str');
    my $num     = SoN::MOP::Type->named('Num');

    ok($dualvar->is_subtype($scalar), 'DualVar < Scalar');
    ok(!$dualvar->is_subtype($str),   'DualVar is not < Str');
    ok(!$dualvar->is_subtype($num),   'DualVar is not < Num');
};

subtest 'Unknown is top, None is bottom' => sub {
    my $unknown = SoN::MOP::Type->named('Unknown');
    my $none    = SoN::MOP::Type->named('None');
    my $int     = SoN::MOP::Type->named('Int');

    ok($int->is_subtype($unknown),  'Int < Unknown');
    ok($none->is_subtype($int),     'None < Int');
    ok($none->is_subtype($unknown), 'None < Unknown');
    ok(!$unknown->is_subtype($int), 'Unknown is not < Int');
};

subtest 'Meet (greatest lower bound)' => sub {
    my $int = SoN::MOP::Type->named('Int');
    my $num = SoN::MOP::Type->named('Num');
    my $str = SoN::MOP::Type->named('Str');

    is($int->meet($num)->name, 'Int',  'meet(Int, Num) = Int');
    is($num->meet($str)->name, 'Num',  'meet(Num, Str) = Num');
    is($int->meet($str)->name, 'Int',  'meet(Int, Str) = Int');

    my $dualvar = SoN::MOP::Type->named('DualVar');
    is($dualvar->meet($num)->name, 'None',
        'meet(DualVar, Num) = None (no common subtype)');
};

subtest 'Join (least upper bound)' => sub {
    my $int = SoN::MOP::Type->named('Int');
    my $num = SoN::MOP::Type->named('Num');
    my $str = SoN::MOP::Type->named('Str');

    is($int->join($num)->name, 'Num',    'join(Int, Num) = Num');
    is($num->join($str)->name, 'Str',    'join(Num, Str) = Str');
    is($int->join($str)->name, 'Str',    'join(Int, Str) = Str');

    my $dualvar = SoN::MOP::Type->named('DualVar');
    is($dualvar->join($num)->name, 'Scalar',
        'join(DualVar, Num) = Scalar');
};

subtest 'New types: Void, List, Regex, Glob are representable' => sub {
    for my $type (qw(Void List Regex Glob)) {
        my $stamp = SoN::MOP::Type->named($type);
        is($stamp->name, $type, "$type stamp created");
    }
};

subtest 'Void and List are siblings of Scalar under Unknown' => sub {
    my $void    = SoN::MOP::Type->named('Void');
    my $list    = SoN::MOP::Type->named('List');
    my $unknown = SoN::MOP::Type->named('Unknown');
    my $scalar  = SoN::MOP::Type->named('Scalar');

    ok($void->is_subtype($unknown),   'Void < Unknown');
    ok($list->is_subtype($unknown),   'List < Unknown');
    ok(!$void->is_subtype($scalar),   'Void is not < Scalar (sibling)');
    ok(!$list->is_subtype($scalar),   'List is not < Scalar (sibling)');
    ok(!$scalar->is_subtype($void),   'Scalar is not < Void');
};

subtest 'Regex is under BlessedRef; Glob is NOT a reference' => sub {
    my $regex   = SoN::MOP::Type->named('Regex');
    my $object  = SoN::MOP::Type->named('BlessedRef');
    my $glob    = SoN::MOP::Type->named('Glob');
    my $globref = SoN::MOP::Type->named('GlobRef');
    my $ref     = SoN::MOP::Type->named('Ref');

    # A compiled pattern is blessed into Regexp (reftype REGEXP): a BlessedRef,
    # not an Object, which is the class feature's instance (2026-11-09).
    ok($regex->is_subtype($object), 'Regex < BlessedRef');
    ok($regex->is_subtype($ref),    'Regex < Ref (transitively)');

    # A glob (*STDOUT, a symbol-table entry) is not a reference; a GlobRef is.
    # The two were previously conflated under Ref.
    ok(!$glob->is_subtype($ref),    'Glob is NOT < Ref');
    ok($globref->is_subtype($ref),  'GlobRef < Ref');
};

subtest 'None is subtype of new types' => sub {
    my $none  = SoN::MOP::Type->named('None');
    my $regex = SoN::MOP::Type->named('Regex');
    my $glob  = SoN::MOP::Type->named('Glob');

    ok($none->is_subtype($regex), 'None < Regex');
    ok($none->is_subtype($glob),  'None < Glob');
};

subtest 'Meet with new types' => sub {
    my $regex   = SoN::MOP::Type->named('Regex');
    my $coderef = SoN::MOP::Type->named('CodeRef');
    my $void    = SoN::MOP::Type->named('Void');
    my $scalar  = SoN::MOP::Type->named('Scalar');

    is($regex->meet($coderef)->name, 'None',
        'meet(Regex, CodeRef) = None (siblings under Ref)');
    is($void->meet($scalar)->name, 'None',
        'meet(Void, Scalar) = None (no common subtype)');
};

subtest 'Join with new types' => sub {
    my $regex   = SoN::MOP::Type->named('Regex');
    my $coderef = SoN::MOP::Type->named('CodeRef');
    my $void    = SoN::MOP::Type->named('Void');
    my $scalar  = SoN::MOP::Type->named('Scalar');

    is($regex->join($coderef)->name, 'Ref',
        'join(Regex, CodeRef) = Ref');

    # Void and Scalar are arity classes UNDER List -- {0} and {1} are both
    # subsets of {0,1,2,...} -- so their join is List, not the top. This is
    # strictly more precise than the Unknown this asserted when the two were
    # unrelated siblings of the root.
    is($void->join($scalar)->name, 'List',
        'join(Void, Scalar) = List (both are arities under List)');
};

subtest 'None is a DERIVED bottom, below every type' => sub {
    my $none = SoN::MOP::Type->named('None');

    # None used to be enumerated with 11 hand-picked parents, which left it
    # NOT below Void, List, Scalar, Num, Str or Ref -- so meet returned it as
    # a "lower bound" of pairs it was not actually below.
    for my $t (qw(Void List Scalar Num Str Ref Unknown Array Hash IO Format)) {
        ok($none->is_subtype(SoN::MOP::Type->named($t)), "None < $t");
    }

    # And it is join's identity, which is what lets a recursive function type
    # from its base case.
    my $int = SoN::MOP::Type->named('Int');
    is($int->join($none)->name, 'Int', 'join(Int, None) = Int');
    is($none->join($int)->name, 'Int', 'join(None, Int) = Int');
};

done_testing;
