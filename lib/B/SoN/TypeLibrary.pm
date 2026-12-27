# ABOUTME: Operator signatures for the producer: what each IR op requires and yields.
# ABOUTME: A deliberate mirror of chalk's TypeLibrary, keyed by IR op name.

use v5.42.0;
use utf8;

package B::SoN::TypeLibrary;

use SoN::MOP::Type;

# A DELIBERATE COPY, AND WHY THERE IS ONE.
#
# chalk carries this knowledge in `Chalk::Grammar::Perl::TypeLibrary` as
# `%BINARY_OP_SIGNATURES` / `%UNARY_OP_SIGNATURES`, keyed by SOURCE OPERATOR
# ('+', 'eq') with `{ left, right, result }`. The producer cannot `use` it: the
# SoN/Chalk namespace divorce means B::SoN stands alone, and a runtime
# dependency on chalk would put the producer inside the consumer.
#
# So this is a mirror, and being explicit about that is the point. It was
# previously being re-derived by accident, in pieces, in two different files:
# `%OPERAND_REQUIRES` in B/SoN.pm held the input half, `%SELF_TYPED_OPS` in
# NodeFactory held the fixed-result cases, and a third table was about to be
# added for bounded results. Three partial copies of one table, none of them
# labelled as such.
#
# KEYED BY IR OP NAME, not by source operator. chalk's `%IR_OP_SOURCE_NAME`
# translates between them for a handful of string ops; the producer only ever
# has IR op names in hand, so routing through source spellings would add a
# lookup and a partial map for nothing.
#
# WHEN CHALK'S TABLE CHANGES, THIS ONE MUST. There is no mechanism enforcing
# that -- the two repos share no code by design. What makes the divergence
# survivable is that chalk's corpus gate runs the producer's output through
# chalk's lowering: a disagreement about what an operator yields shows up as a
# behavioural mismatch rather than silently.
#
# THREE FACTS PER OPERATOR, and the earlier code conflated the last two:
#
#   operands  what the op REQUIRES of its inputs. `*` needs Num whatever
#             arrives, which is what lets a use site type an untyped operand.
#
#   result    what the op YIELDS. Either FIXED (`!$x` is Boolean however wide
#             $x is) or a CEILING (`$a * $b` is Int when both are Int, Num when
#             they are not -- never wider than Num).
#
# The distinction between fixed and ceiling is not in the table: both are just
# `result`. The CALLER decides whether to take it outright or meet the operand
# join against it, because that depends on whether the op's output varies with
# its input. `result_for` owns that decision; it is not a caller's to make.

# The operators whose result is the JOIN of their operands, capped by `result`.
# Everything else takes its `result` outright.
#
# Divide is deliberately NOT here: 4/2 is Int while 1/2 is not, so its result
# is not the join of its operands. It is still capped at Num.
# MEASURED AGAINST PERL, because this set disagreed with FromOptree's
# %RESULT_STAMP on five entries and perl settles every one of them:
#
#   5.7 & 3   is 1     bitwise TRUNCATES to Int whatever arrives, so the
#                      result does not vary with the operands -- not a join
#   "a" . 5   is "a5"  concat is ALWAYS Str, likewise not a join. Left here,
#                      join(Int,Int) capped at Str gave Int for `$a . $b`,
#                      which is wrong; it was masked only because
#                      %RESULT_STAMP stamps Concat during the walk and
#                      _stamp_derived fills Unknowns alone.
#   -5.5      is -5.5  negate PRESERVES its operand's type, so it IS a join
#                      (it was absent here and fixed at Num)
my %RESULT_IS_JOIN = map { $_ => 1 } qw(
    Add Subtract Multiply Negate
    And Or DefinedOr
);

my %SIGNATURES = (
    # Arithmetic: numeric in, numeric out, never wider than Num.
    Add        => { operands => ['Num', 'Num'], result => 'Num' },
    Subtract   => { operands => ['Num', 'Num'], result => 'Num' },
    Multiply   => { operands => ['Num', 'Num'], result => 'Num' },
    Divide     => { operands => ['Num', 'Num'], result => 'Num' },
    Modulo     => { operands => ['Num', 'Num'], result => 'Int' },
    Power      => { operands => ['Num', 'Num'], result => 'Num' },
    # NOT NUMERIC ON A STRING: -"abc" is "-abc", -"+x" "-x" (pp_negate), so
    # its operand is not coerced; a number's negation is the same kind of
    # number, anything else's a Scalar (result_for).
    Negate     => { operands => ['Scalar'],     result => 'Scalar' },

    # SHORT-CIRCUITS RETURN AN OPERAND, NOT A BOOLEAN. `0 || "hello"` is
    # "hello", `"x" && 7` is 7, `undef // 5` is 5 -- so the result is the join
    # of the two arms, the same shape as Add.
    #
    # `operands` is EMPTY on purpose: these impose no requirement on their arms
    # (any value has a truth interpretation), and a requirement here would make
    # the coercion pass insert a Coerce on every `||` in the corpus.
    #
    # The bound is the top, `Unknown`, which meets transparently: an operator
    # that hands back its operand unchanged must not narrow it. It was `List`,
    # which narrowed a Glob arm: `*STDOUT || *STDERR` is a GLOB (5.42.0), and
    # Glob is not below List. chalk's `&&`/`||`/`//` rows say Unknown too.
    And        => { operands => [], result => 'Unknown' },
    Or         => { operands => [], result => 'Unknown' },
    DefinedOr  => { operands => [], result => 'Unknown' },
    # (a new scalar of its input's value: its input's type)
    # (perl's immortal yes, no or undef where aliased: its input's type)
    ReadOnly   => { operands => [],             result => 'Unknown' },
    Copy       => { operands => [],             result => 'Unknown' },
    # (an array's element scalars, taken where it stands: a list)
    AliasList  => { operands => [],             result => 'List' },
    UnaryPlus  => { operands => ['Num'],        result => 'Num' },
    # `++` on a maybe-string: NO operand requirement, because a Num requirement
    # would have the coercion pass insert the very Coerce that destroys the
    # magic. The result is a number or a string.
    Increment  => { operands => [],             result => 'Scalar' },

    # Numeric comparison: numeric in, Boolean out. <=> yields -1/0/1.
    NumEq      => { operands => ['Num', 'Num'], result => 'Boolean' },
    NumNe      => { operands => ['Num', 'Num'], result => 'Boolean' },
    NumLt      => { operands => ['Num', 'Num'], result => 'Boolean' },
    NumGt      => { operands => ['Num', 'Num'], result => 'Boolean' },
    NumLe      => { operands => ['Num', 'Num'], result => 'Boolean' },
    NumGe      => { operands => ['Num', 'Num'], result => 'Boolean' },
    NumCmp     => { operands => ['Num', 'Num'], result => 'Int' },

    # String: string in, string out. cmp yields -1/0/1, length a count.
    Concat     => { operands => ['Str', 'Str'], result => 'Str' },
    Repeat     => { operands => ['Str', 'Int'], result => 'Str' },
    StrEq      => { operands => ['Str', 'Str'], result => 'Boolean' },
    StrNe      => { operands => ['Str', 'Str'], result => 'Boolean' },
    StrLt      => { operands => ['Str', 'Str'], result => 'Boolean' },
    StrGt      => { operands => ['Str', 'Str'], result => 'Boolean' },
    StrLe      => { operands => ['Str', 'Str'], result => 'Boolean' },
    StrGe      => { operands => ['Str', 'Str'], result => 'Boolean' },
    StrCmp     => { operands => ['Str', 'Str'], result => 'Int' },
    # (length(undef) is undef, perl 5.12 on: no Str coercion of the operand,
    # which made it "" and the length 0 -- audit 3, N12)
    Length     => { operands => [],             result => 'Maybe[Int]' },
    # A COUNT IS NOT A LENGTH. Length measures a string; Count counts an
    # aggregate's elements, so its operand is `List` -- the lattice parent
    # covering both Array and Hash. Sharing one entry made every array count
    # read as a type error against a signature written for strings.
    Count      => { operands => ['List'],       result => 'Int' },

    # Bitwise: integer in, integer out.
    BitAnd     => { operands => ['Int', 'Int'], result => 'Int' },
    BitOr      => { operands => ['Int', 'Int'], result => 'Int' },
    BitXor     => { operands => ['Int', 'Int'], result => 'Int' },
    LeftShift  => { operands => ['Int', 'Int'], result => 'Int' },
    RightShift => { operands => ['Int', 'Int'], result => 'Int' },
    Complement => { operands => ['Int'],        result => 'Int' },

    # Fixed result, operand unconstrained. `!$x` is Boolean however wide $x is.
    # `operands => []` means the op imposes NOTHING -- distinct from an op
    # absent from this table, about which nothing at all is known.
    Not        => { operands => [], result => 'Boolean' },
    Defined    => { operands => [], result => 'Boolean' },
    RefType    => { operands => [], result => 'Str' },
    RegexMatch => { operands => ['Str'], result => 'Boolean' },
    NotMatch   => { operands => ['Str'], result => 'Boolean' },

    # `xor` is the LOW-PRECEDENCE BOOLEAN operator, not a bitwise one: `5 xor 3`
    # is false (both operands are true), where `5 ^ 3` is 6. It imposes nothing
    # on its operands -- anything has a truth value -- and always yields a
    # Boolean. BitXor is the separate node for `^`.
    Xor        => { operands => [], result => 'Boolean' },

    # Smartmatch yields a Boolean whatever the operand kinds. The MATCHING
    # rules are elaborate and perl deprecated them, but the result type is not
    # in question, and leaving it undeclared was the only thing keeping this
    # node on the not-yet-declared list.
    Match      => { operands => [], result => 'Boolean' },
    IsaOp      => { operands => ['Scalar', 'Str'], result => 'Boolean' },
    SubDefined => { operands => [], result => 'Boolean' },   # `defined &NAME`

    # MEMBERSHIP ALWAYS ANSWERS. `exists` reports whether a key or index is
    # PRESENT, and measured on 5.42.0 `is_bool(exists $h{a})` is true -- so
    # Boolean, not the join(Boolean, Undef) = Scalar that `print` and `open`
    # need. Those two have a failure path yielding undef; exists has none.
    #
    # `operands => []` because it imposes nothing: any container and any key
    # are askable. The container is operand 0 and the key operand 1, but
    # neither is CONSTRAINED -- asking about a key that is not there is the
    # normal case, not an error.
    Exists     => { operands => [], result => 'Boolean' },

    # DELETE YIELDS THE VALUE IT REMOVED, so unlike Exists its result is not
    # fixed by the operation: it is the container's element type, and Undef when
    # the key was not there.
    #
    # SCALAR IS THE HONEST ANSWER, and it is a real constraint rather than a
    # shrug -- one slot of a container holds one scalar, which excludes Array,
    # Hash, Code and Glob. It is what CellRead declares for the same situation
    # (a read of contents this op cannot narrow), and it covers the missing-key
    # case: Undef is below Scalar, so `my $v = delete $h{absent}` is described.
    #
    # NOT `undef`. Every op must declare a result -- a half-filled entry would
    # let a caller narrow an operand and then have nothing to say about the
    # value produced from it, which t/typelibrary.t gates.
    #
    # `operands => []` for the same reason Exists has none: any container and
    # any key are deletable, and removing an absent key is the normal case
    # rather than an error.
    Delete     => { operands => [], result => 'Scalar' },

    # WANTARRAY IS THE CALLSITE'S CONTEXT, and its type is the join over all
    # three readings. Measured on 5.42.0:
    #
    #     my @l = f()   wantarray "1"     is_bool TRUE
    #     my $s = f()   wantarray ""      is_bool TRUE
    #     f()           wantarray undef
    #
    # join(Boolean, Undef) is Scalar. NOT Boolean alone -- the void reading is
    # genuinely undef, and Boolean does not admit it, so claiming Boolean would
    # have a consumer lower an i1 for a value that is undef at runtime. That is
    # the same trade refused for `print`, whose failure path also yields undef.
    #
    # `operands => []` because it takes none: the value rides on the call edge.
    Wantarray  => { operands => [], result => 'Scalar' },

    # THE CELL FAMILY -- a closure's captured variables.
    #
    # A capture is a SHARED MUTABLE CELL, so the cell itself is a Ref (it is
    # storage reached indirectly, exactly what Ref means here) while its
    # CONTENTS are whatever the variable held. `CellRead` therefore cannot
    # promise better than Scalar from its signature alone: what the cell holds
    # is the join over every value written to it from anywhere, which is a
    # whole-program fact rather than a per-node one. Claiming the initial
    # value's type would be wrong the moment any closure writes a different
    # one:
    #
    #     my $n = 5;                 Int, if you read only this line
    #     my $s = sub { $n = "x" };  and Str after $s->() runs
    #
    # `MakeCell` takes the initial value and yields the cell; `CellParam` takes
    # nothing (the cell arrives on the call edge, like Wantarray's context) and
    # yields the same Ref; `CellWrite` yields the value it stored, which is what
    # an assignment yields everywhere else in this library.
    # A CELL HOLDS THE CAPTURED VARIABLE -- a scalar, an array or a hash -- so
    # its operand is a List (the parent of all three), not a Scalar: with
    # Scalar, an honestly typed `my @a` was coerced to a scalar on its way in.
    MakeCell   => { operands => ['List'], result => 'Ref' },
    CellParam  => { operands => [],         result => 'Ref' },
    CellRead   => { operands => ['Ref'],    result => 'Scalar' },
    CellWrite  => { operands => ['Ref', 'Scalar'], result => 'Scalar' },

    # Range yields a list of integers.
    Range      => { operands => ['Int', 'Int'], result => 'List' },
    # A SLICE IS A PLURAL READ, NOT A TYPE OF ITS OWN. `@a[1..5]` is a List for
    # the same reason `1..5` above is: it yields as many values as it has
    # indices. Measured on 5.42.0, it behaves as a list in every context that
    # distinguishes one:
    #
    #     my @s = @a[1..3];    scalar(@s) == 3   plural in list context
    #     my $x = @a[1..3];    $x == 4           the LAST element
    #     my ($p) = @a[1..3];  $p == 2           the first, like any list
    #
    # The scalar-context rule is the proof: a scalar-typed node yields its own
    # single value, while a LIST collapses to its final element -- the comma
    # operator's behaviour exactly. Consumers already read it this way, since
    # `join($", @a[1..3])` takes the Slice node directly as its argument list.
    #
    # NOT THE ELEMENT TYPE, and this is the trap. Stamping `Str` for a slice of
    # strings types what the slice HOLDS and calls that the slice -- the same
    # error as stamping an Array with its element type. It is also not a join
    # over the operands, which are the container AND the indices: joining those
    # types a `@a[0,1]` read against the integers 0 and 1. `operands => []`
    # says the op imposes nothing, and the fixed `List` result is taken outright.
    #
    # ONE ROW, FIVE OPS. aslice/kvaslice/hslice/kvhslice/lslice all map to the
    # Slice node in OpMap, and both generic dispatch sites in FromOptree reach
    # their stamp through _result_stamp -- so this row is the single place the
    # rule is stated.
    Slice      => { operands => [], result => 'List' },
);

# THE SECOND INDEX, KEYED BY BUILTIN NAME.
#
# ~180 optree ops collapse to ONE generic `Call` node, so %SIGNATURES -- keyed
# by IR NODE NAME -- can only give one answer for all of them, and that answer
# was Unknown for every one. The key that separates them already rides on the
# node: a builtin Call carries `dispatch_kind => 'builtin'` and `name => 'join'`.
# This is the index that reads it. Same vocabulary as %SIGNATURES (operands /
# result), and the same join rule via %BUILTIN_RESULT_IS_JOIN below.
#
# PRIVATE. There is exactly ONE public question -- `result_for` -- and it routes
# a builtin Call here itself. A caller must never have to know which of the two
# tables holds its answer.
#
# EVERY ROW WAS RUN THROUGH PERL. What is NOT here matters as much as what is;
# the omissions and their reasons are recorded below the table.
#
# ONLY THE `result` HALF IS WIRED. `operand_type` is asked with a node name by
# both of its callers, and both INSERT COERCIONS from the answer -- so routing
# builtins into it would not type a builtin, it would rewrite graphs. The
# operands are stated anyway because a signature with a result and no operands
# is half a fact, and the coercion question is a separate change with its own
# fingerprint to answer for.
my %BUILTIN_SIGNATURES = (
    # `join` is Str however its separator and list are typed, and `join(",")`
    # over an empty list is "" -- still Str, never undef.
    join   => { operands => ['Str'], result => 'Str' },

    # A position or a count. Both index and rindex return -1 on a miss, which
    # is an Int like any hit.
    index  => { operands => ['Str', 'Str'], result => 'Int' },
    rindex => { operands => ['Str', 'Str'], result => 'Int' },

    # `tell` yields a byte offset, and -1 on failure -- Int either way.
    tell   => { operands => [], result => 'Int' },

    # THE FILESYSTEM FOUR, and they are NOT uniform -- one row cannot cover
    # them, the same way it cannot cover the file tests. Measured on 5.42.0:
    #
    #     close   ok=1  fail=""      defined, length 0
    #     rmdir   ok=1  fail=0       defined, numeric 0
    #     unlink  two=2 none=0       a COUNT of files removed
    #     binmode ok=1  fail=undef   UNDEF on failure
    #
    # `close` is the one this table's own note deferred -- "typed once someone
    # measures pp_close the way pp_open was measured, rather than assuming a
    # Boolean". Measured, it IS perl's canonical true/false pair, so the
    # assumption was right and now carries evidence.
    close  => { operands => [], result => 'Boolean' },
    rmdir  => { operands => ['Str'], result => 'Int' },   # 1 or 0, IVs, not bools (2026-11-09)

    # A COUNT, not a boolean that happens to be true: `unlink @files` yields 2
    # for two files removed, and typing it Boolean would discard that.
    unlink => { operands => ['Str'], result => 'Int' },

    # UNDEF ON FAILURE, so the honest answer is the JOIN and the lattice states
    # it -- join(Boolean, Undef) = Scalar, the same derivation `open` uses.
    # Boolean descends from Str here, so it is the wrong answer on its own.
    binmode => { operands => [], result => 'Maybe[Boolean]' },   # join(Boolean, Undef), 2026-11-09

    # tr/// COUNTS what it changed; tr///r RETURNS THE NEW STRING. perl gives
    # them separate op names (verified with B::Concise: `trans` vs `transr`),
    # so unlike `subst` -- where /r shares the `subst` op name and is only
    # distinguishable by PMf_NONDESTRUCT -- these are two honest fixed rows.
    trans  => { operands => ['Str'], result => 'Int' },
    transr => { operands => ['Str'], result => 'Str' },

    # `abs` is a JOIN, not a fixed row: abs(-5) is 5 (IOK) and abs(-5.5) is
    # 5.5 (NOK). Its result is its operand's type, capped at Num -- exactly
    # `Negate`'s shape. A fixed Num row here would WIDEN abs(-5) from Int,
    # which is the regression this table exists to avoid.
    abs    => { operands => ['Num'], result => 'Num' },

    # `open` returns PUSHi((I32)PL_forkprocess) on success -- an INTEGER, the
    # child pid for a pipe-open and 1 otherwise -- and RETPUSHUNDEF on failure
    # (pp_sys.c, PP_wrapped(pp_open)). is_bool() is false on BOTH paths, so it
    # is not a Boolean however boolean its use reads. join(Int, Undef) is what
    # the LATTICE gives for that pair, and the lattice is what decides it.
    # A FILEHANDLE OPERAND IS A GlobRef, and perl settles this rather than
    # leaving it to judgement. Measured on 5.42.0 after `open(my $T, ...)`:
    #
    #     ref($T)      GLOB       so the lattice type is GlobRef
    #     reftype($T)  GLOB
    #     blessed($T)  no         not an object, so NOT IO
    #
    # AND OPEN DEFINES THE HANDLE EVEN WHEN THE OPEN FAILS:
    #
    #     open($T, "<", "/nonexistent")  -> false, but $T is defined, ref GLOB
    #
    # which is what makes this unconditional rather than join(GlobRef, Undef).
    # The handle is a real value at every point after the open, whatever the
    # open's own boolean return says -- so the operand requirement carries no
    # Undef and _infer_backward can seed the pad slot from it.
    #
    # THE HANDLE IS POSITION 0 in all three, which is what lets one declaration
    # type every spelling: `open(my $T, ...)`, `<$T>` and `close($T)` all read
    # the SAME LexicalAccess node, so seeding it once types the whole chain.
    open   => { operands => [], result => 'Maybe[Int]' },   # join(Int, Undef), 2026-11-09

    # A line, or undef at EOF, or the whole file in list context. A
    # context-sensitive op is still table-eligible at the JOIN of its results:
    # sound, and vaguer than reading OPf_WANT at the construction site would
    # be, but never wrong. Scalar <: List, so that join is List.
    readline => { operands => [], result => 'List' },

    # THE FILE TESTS THAT CAN MISS. All four behave identically, measured on
    # all THREE paths -- the third is the one an earlier row missed:
    #
    #     -c /dev/null      1      is_bool   (true)
    #     -c /etc/hostname  ""     is_bool   (false)
    #     -c missing        undef  NOT a bool
    #
    # `ftchr` was typed Boolean on the strength of is_bool over the first two.
    # Boolean does not admit undef in this lattice, so that was WRONG rather
    # than narrow -- the same rule this table applies to every other
    # undef-on-failure op. The honest answer is join(Boolean,Undef) = Scalar.
    #
    # Their siblings are still NOT typed with them: -s is an Int byte count,
    # -M a Num of days. The family gets no blanket row; each member earns its
    # own or none.
    ftchr  => { operands => [], result => 'Maybe[Boolean]' },
    ftdir  => { operands => [], result => 'Maybe[Boolean]' },
    ftfile => { operands => [], result => 'Maybe[Boolean]' },
    ftlink => { operands => [], result => 'Maybe[Boolean]' },

    # chdir IS a true Boolean, and the distinction from the file tests above is
    # measured rather than assumed: is_bool on BOTH paths, 1 and "", never
    # undef. They look alike and are not.
    chdir  => { operands => ['Str'], result => 'Boolean' },

    # FIXED STRING RESULTS, no failure mode. substr slices, quotemeta escapes,
    # pack builds -- each a Str however its operands are typed.
    substr    => { operands => ['Str'], result => 'Str' },
    quotemeta => { operands => ['Str'], result => 'Str' },
    pack      => { operands => ['Str'], result => 'Str' },

    # `int` TRUNCATES TOWARD ZERO: int(3.7) is 3 and int(-3.7) is -3. An Int
    # either way, never the Num it was handed.
    int    => { operands => ['Num'], result => 'Int' },

    # shift/pop REMOVE AND RETURN ONE element, so the result is a scalar
    # whatever the array holds -- and in ANY context, unlike `splice`. This row
    # absorbs _floor_element_removals in B/SoN.pm, which said the same thing in
    # a later pass. It is a FLOOR: FromOptree stamps the array's own element
    # type when it can read it (`my @q=(1,2,3); shift @q` is Int), and that
    # narrower answer must keep precedence over this one.
    shift  => { operands => [], result => 'Scalar' },
    pop    => { operands => [], result => 'Scalar' },
);

# The builtins whose result VARIES with their operands, capped by `result` --
# the builtin-name counterpart of %RESULT_IS_JOIN.
my %BUILTIN_RESULT_IS_JOIN = map { $_ => 1 } qw(
    abs
);

# WHAT IS DELIBERATELY ABSENT, and why. An honest Unknown beats a guess; 89b0008
# reverted a guessed Scalar for exactly this reason. Every one of these appears
# as a reachable untyped builtin Call over perl's t/base, t/cmd, t/comp and
# t/opbasic, so each is a row someone will be tempted to add.
#
#   CONTEXT-SENSITIVE -- one op name, two types. A row here is still allowed
#   at the JOIN of the two results, which is sound but vaguer than reading
#   `$op->flags` at the construction site; `readline` takes that trade (List),
#   these do not, because the join reaches all the way to Unknown and says
#   nothing:
#     keys      scalar context is a count, list context is the keys
#     caller    scalar context is the package, list context is 3+ values
#
#   ONE OP NAME, TWO RESULTS, distinguishable only by a flag on the op:
#     subst     s///g returns a COUNT (Int); s///gr returns the STRING (Str).
#               Both are op name `subst`; only PMf_NONDESTRUCT separates them.
#
#   RETURNS undef ON FAILURE. `Boolean` descends from Str here, not from Undef,
#   so Boolean is a WRONG answer for these -- but that rules out one candidate,
#   NOT a row: ask the lattice for join(success, Undef) and take what it says.
#   `open` does exactly that above and lands on Scalar, and `binmode` follows
#   the same derivation. What remains absent is only what stays genuinely
#   unresolved:
#     eof               typed once someone measures pp_eof the way pp_open was
#                       measured, rather than assuming a Boolean. (`close` WAS
#                       measured -- 1 and "" -- and is typed Boolean above.)
#     the file tests    not uniform among themselves: -c is a true Boolean
#                       (typed above), -s a byte COUNT (Int), -M fractional
#                       days (Num). No single row covers the family; each
#                       member is measured on its own or left alone.
#
#   THE VALUE IS THE PROGRAM'S, NOT THE OPERATOR'S:
#     require, dofile   a module returns 1, but a do-FILE returns the file's
#                       last expression -- anything at all
#     tie               returns the tied object
#     mapstart, grepstart   a list whose size depends on the block
#     prototype         a Str, or undef when there is no prototype
#
#   NOTHING TO GAIN: `prtf` returns 1, but every reachable occurrence is in
#   void context, so the value is discarded. A row would be correct and idle.

# operand_type($ir_op, $position) -> the type this op requires of that operand,
# or undef when it imposes nothing (or the op is unknown).
# NODE-LEVEL OPERAND CONTRACTS, kept apart from %SIGNATURES on purpose.
#
# %SIGNATURES mirrors chalk's table and describes SOURCE OPERATORS: `*` needs
# Num, `eq` needs Str. This hash is for the cases where the IR NODE and the
# source builtin genuinely DISAGREE, and it has one member for the same reason
# chalk's %_NODE_OPERAND_REPR has one: the IR `Print` node lowers a single
# representation, so every argument position is Str, while perl's `print` is
# variadic over `List` because perl flattens into it. Two claims about two
# different things, and folding this into %SIGNATURES would put a node-level
# fact in the source-operator table and break the mirror.
#
# AN ENTRY THAT MERELY RESTATES A SOURCE SIGNATURE BELONGS IN %SIGNATURES. This
# is an override table for real conflicts, not a second place to write the same
# answer -- the failure mode this file's header already records ("three partial
# copies of one table, none of them labelled as such").
my %NODE_OPERAND_TYPE = (
    Print => 'Str',    # every position, however many arguments
);

# operand_type($ir_op, $position) -> what this position REQUIRES, or undef.
#
# undef is meaningful and must not become a default: a caller distinguishes
# "this position requires nothing" from "requires Str", and
# _insert_type_coercions skips a position whose requirement is undef. A default
# here would start coercing the operands of every op the tables do not describe.
sub operand_type ($ir_op, $position) {
    # A BUILTIN CALL IS KEYED BY ITS NAME, exactly as `result_for` keys it. One
    # `Call` node stands for ~180 builtins, so asking what `Call` requires has
    # ~180 answers; asking what `abs` requires has one.
    if ( ref $ir_op eq 'ARRAY' ) {
        my (undef, $builtin) = $ir_op->@*;
        my $sig = defined $builtin ? $BUILTIN_SIGNATURES{$builtin} : undef;
        return ( ( $sig // return undef )->{operands} // [] )->[$position];
    }

    # The node-level contract wins where it exists: it is a fact about the node
    # this position belongs to, not about the operator it was spelled with.
    return $NODE_OPERAND_TYPE{$ir_op} if exists $NODE_OPERAND_TYPE{$ir_op};
    my $sig = $SIGNATURES{$ir_op} or return undef;
    return ( $sig->{operands} // [] )->[$position];
}

# type_key($node) -> the key `operand_type` and `result_for` want for this node.
#
# A builtin Call answers to ['Call', $name]; everything else to its bare
# operation. Callers holding a node should ask HERE rather than reconstruct the
# shape, so the two questions cannot drift apart on how a builtin is addressed.
sub type_key ($node) {
    my $op = $node->operation;
    return $op unless $op eq 'Call' && $node->can('dispatch_kind');
    return $op unless ( $node->dispatch_kind // '' ) eq 'builtin';
    my $name = $node->can('name') ? $node->name : undef;
    return defined $name ? [ $op, $name ] : $op;
}

# _result_type($ir_op) -> what this op yields, or undef when the op is unknown.
#
# Whether that is the answer OUTRIGHT or a CEILING to meet the operand join
# against is `_result_is_join`'s question, not this one's.
#
# PRIVATE. Both halves are inputs to `result_for`'s rule, not answers on their
# own -- see result_for's header for why a caller holding the raw pair
# reimplements join-then-cap and gets to make its own mistakes about arity.
sub _result_type ($ir_op) {
    my $sig = $SIGNATURES{$ir_op} or return undef;
    return $sig->{result};
}

# _result_is_join($ir_op) -> does this op's result VARY with its operands?
#
# True for `$a + $b` (Int when both are Int, Num otherwise); false for `$a == $b`
# (Boolean whatever arrives). A true answer means join the operands and MEET
# that against _result_type; a false one means take _result_type outright.
sub _result_is_join ($ir_op) {
    return $RESULT_IS_JOIN{$ir_op} ? 1 : 0;
}

# result_for($ir_op, @operand_types) -> the type this op yields given those
# operands, or undef when the table cannot say.
#
# $ir_op is an IR OP NAME ('Add', 'Concat'), or -- for a builtin Call, whose
# node name says nothing because ~180 ops share it -- the pair
# ['Call', $builtin_name]. THE ONE PUBLIC QUESTION: which of the two indices
# holds the answer is this function's business, never a caller's.
#
# THIS IS THE QUESTION CALLERS ACTUALLY HAVE, and result_is_join was the wrong
# shape for it: a boolean about the CALLER'S ALGORITHM rather than an answer.
# Every consumer then reimplemented join-then-cap, and each got to make its own
# mistakes about arity -- _stamp_derived required exactly two operands, which
# made every UNARY entry in %RESULT_IS_JOIN dead. `Negate` agreed with
# FromOptree's %RESULT_STAMP on paper while being unable to fire.
#
# The rule, stated once, here:
#
#   a CONSTANT result   -> that type, whatever arrived  (Concat is Str,
#                          BitAnd is Int, NumEq is Boolean)
#   a JOIN result       -> the join of the operands, CAPPED at what the
#                          operator can yield. `Int + Int` stays Int; a join
#                          that escaped above the cap (Scalar) comes down to it
#
# Any arity. An unknown or absent operand type yields undef -- an honest
# "cannot say", never a guess.
# DECLARED SIGNATURES: functions whose body this producer never compiles.
#
# AN OPERATOR IS A FUNCTION WITH A WEIRD SPELLING, so there is no reason this
# table is operator-only. `result_for` already takes a two-level key -- node
# class plus NAME -- because "`Call/join` and `Call/abs` are different
# questions", which is exactly a signature lookup keyed by function name. Only
# the hash it consulted made it builtin-only.
#
# THE THIRD ROW OF THE LAYERING. %SIGNATURES and %BUILTIN_SIGNATURES are
# perl's own operators and builtins -- TypeScript's `lib.d.ts`, the language
# itself. A sub record on the wire is a DERIVED interface for code we did
# compile. This is the middle row, `@types/Foo`: a signature ASSERTED over code
# we never see, which is what CPAN mostly is.
#
# AN ASSERTION IS NOT A DERIVATION, and `is_declared` keeps them apart. A
# derived signature cannot be wrong about the body it came from; a declared one
# can, because `*f = sub { 2 }` replaces a body at runtime and no declaration
# sees it. TypeScript has the identical hole and calls the result sound with
# respect to the DECLARATIONS rather than the program -- a defensible position,
# but only for a consumer that can tell which kind of fact it holds.
my %DECLARED;

# THE REST OF PERL'S BUILTINS, from pvm's CORE.tpm (a copy: lib/B/SoN/CORE.tpm,
# from perigrin/pvm internal/parse/declarations/CORE.tpm at 03e4097b,
# 2026-11-07). Each `sub NAME (...) TYPE;` line gives a return type; a measured
# row above wins, and t/builtin-returns-from-core-tpm.t checks every row it
# can call against perl. `T|Undef` is Maybe[T]; `Any` (Unknown) and `None`
# (never returns) say nothing a stamp can use, and a type this lattice lacks
# (Inf, Optional, a wider union, List[T]) is left out.
my %CORE;
# NOT FROM CORE.tpm, though it types them (2026-11-09): caller's two contexts
# have no one type (t/wire-builtin-stamp.t's declines); bless returns its
# first argument, typed per call (a HashRef for `bless {}`), so a fixed row --
# even the right BlessedRef -- is wider, and stopped chalk narrowing it.
#
# CORE.tpm's `Object` MEANS ANY BLESSED REFERENCE -- this lattice's BlessedRef.
# Here Object is the class feature's instance (reftype OBJECT), under it; read
# as Object, bless and dbmopen gave five wrong answers and five invalid modules.
my %NOT_FROM_CORE = map { $_ => 1 } qw( caller bless );
sub core_tpm_path () {
    ( my $dir = __FILE__ ) =~ s{TypeLibrary\.pm\z}{};
    return "${dir}CORE.tpm";
}
{
    open my $fh, '<', core_tpm_path() or die "TypeLibrary: " . core_tpm_path() . ": $!\n";
    while ( my $line = <$fh> ) {
        my ( $name, $type ) = $line =~ /\Asub (\w+)\b.*\)\s*([^;()\s]+(?:\[\w+\])?)\s*;\s*\z/ or next;
        $type =~ s/\bObject\b/BlessedRef/g;
        $type = "Maybe[$1]" if $type =~ /\A(\w+)\|Undef\z/;
        next if $type =~ /\A(?:Any|None|Unknown)\z/ || $NOT_FROM_CORE{$name};
        next unless eval { SoN::MOP::Type->named($type); 1 };
        $CORE{$name} = $type;
    }
}

# list_in_list($name) -> a builtin whose value in list context is a list of
# any length (none, or several) and in scalar context one value: in a
# caller's context its count is not known from the op. Keyed by op name.
my %LIST_IN_LIST = map { $_ => 1 } qw(
    keys values each reverse sort readline caller localtime gmtime splice split
    stat lstat times unpack glob gpwnam gpwuid gpwent ggrnam ggrgid ggrent
    ghbyname ghbyaddr gpbyname gsbyname
);
sub list_in_list ($name) { return $LIST_IN_LIST{ $name // '' } ? 1 : 0 }

# perls_method($name) -> the type of a method every object has from perl
# itself, where no class gives its own; undef for any other name.
sub perls_method ($name) {
    state $of = {
        can => SoN::MOP::Type->named('CodeRef')->maybe,
        map { ( $_ => SoN::MOP::Type->named('Boolean') ) } qw(isa DOES),
    };
    return $of->{$name};
}

# is_handle_method($name) -> true for a method a file handle has: perl loads
# IO::File, whose they are, when one is first called.
my %HANDLE_METHOD = map { $_ => 1 } qw(
    new new_tmpfile open binmode new_from_fd fdopen close opened fileno getc eof print printf say truncate read sysread
    write syswrite stat autoflush output_field_separator output_record_separator input_record_separator
    input_line_number format_page_number format_lines_per_page format_lines_left format_name format_top_name
    format_line_break_characters format_formfeed formline format_write fcntl ioctl getline getlines constant ungetc
    blocking clearerr error sync flush printflush setbuf setvbuf untaint seek sysseek tell getpos setpos import
);
sub is_handle_method ($name) { return $HANDLE_METHOD{$name} ? 1 : 0 }

# core_builtins() -> the builtins CORE.tpm typed (a measured row may win).
sub core_builtins () { return sort keys %CORE }

# deref_dies_of($sigil, $type, $strict) -> true where perl's rv2av, rv2hv or
# rv2sv ($sigil @, %, $) of a value of stamp $type dies whatever takes it:
# a reference of another kind ("Not an ARRAY reference"; an object of the
# class feature is reftype OBJECT; qr// is REGEXP, which `$$r` reads), and
# under strict refs a string or a number. Undef is not here: a store or a
# reference taken makes the aggregate (autovivification). (audit 8 R1)
my %REF_KIND = ( '@' => 'ArrayRef', '%' => 'HashRef', '$' => 'ScalarRef' );
sub deref_dies_of ( $sigil, $type, $strict ) {
    my $want = $REF_KIND{$sigil} // return 0;
    my $t = SoN::MOP::Type->named($type);
    return 0 if $t->is_subtype( SoN::MOP::Type->named($want) );
    return 0 if $sigil eq '$' && $type eq 'Regex';
    return 1 if grep { $t->is_subtype( SoN::MOP::Type->named($_) ) } qw(ArrayRef HashRef ScalarRef CodeRef GlobRef Regex);  # not Object: `X->new` and `$self` are stamped it whatever they bless
    return ( $strict && grep { $t->is_subtype( SoN::MOP::Type->named($_) ) } qw(Str Boolean) ) ? 1 : 0;
}

# _facts($ir_op) -> ( what it yields, whether that is its operands' join, whether
# every operand is wanted alike, the types wanted of them ): what operand_type
# and result_for answer from, for the producer's C, which asks once an op
# (what is declared later joins nothing, and no operand of it is wanted).
sub _facts ($ir_op) {
    my ( $result, $is_join ) = ref $ir_op eq 'ARRAY'
        ? do {
            my $name = $ir_op->[1];
            ( ( $BUILTIN_SIGNATURES{$name} // ( exists $CORE{$name} ? { result => $CORE{$name} } : undef ) // $DECLARED{$name} // {} )->{result},
                $BUILTIN_RESULT_IS_JOIN{$name} );
        }
        : ( _result_type($ir_op), _result_is_join($ir_op) );
    my $every = !ref $ir_op && $NODE_OPERAND_TYPE{$ir_op};
    my $sig   = ref $ir_op ? $BUILTIN_SIGNATURES{ $ir_op->[1] } : $SIGNATURES{$ir_op};
    return ( $result, $is_join ? 1 : 0, $every ? ( 1, $every ) : ( 0, ( ( $sig // {} )->{operands} // [] )->@* ) );
}

# declare($name, \%signature) -- assert a signature for a function we do not
# compile. Same row shape as a builtin: { operands => [...], result => '...' }.
sub declare ($name, $sig) {
    die "TypeLibrary: a declaration cannot overwrite the builtin `$name`\n"
        if exists $BUILTIN_SIGNATURES{$name};
    die "TypeLibrary: a declaration cannot overwrite the operator `$name`\n"
        if exists $SIGNATURES{$name};
    die "TypeLibrary: a declaration for `$name` needs a `result`\n"
        unless ref $sig eq 'HASH' && defined $sig->{result};

    $DECLARED{$name} = { operands => ( $sig->{operands} // [] ),
                         result   => $sig->{result} };
    return;
}

# is_declared($name) -- was this row ASSERTED rather than measured?
sub is_declared ($name) { return exists $DECLARED{$name} ? 1 : 0 }

# known_declared() -- every declared name. The declared counterpart of
# known_builtins.
sub known_declared () { return sort keys %DECLARED }

sub result_for ($ir_op, @operands) {
    # A BUILTIN CALL IS KEYED BY ITS NAME, not by the node it shares with ~180
    # others. `Call/join` and `Call/abs` are different questions; routing them
    # here rather than at the call site is what keeps ONE public question.
    my ($result, $is_join);
    if ( ref $ir_op eq 'ARRAY' ) {
        my (undef, $builtin) = $ir_op->@*;
        # THE LANGUAGE WINS. A builtin row is measured against perl; a
        # declared one is someone's claim about their own code. Consulting
        # the builtins first means a bad declaration cannot miscompile `join`,
        # and `declare` refuses the collision outright as well -- two guards,
        # because this is the direction that turns a wrong claim into a wrong
        # program.
        my $sig = defined $builtin
            ? ( $BUILTIN_SIGNATURES{$builtin}
                // ( exists $CORE{$builtin} ? { result => $CORE{$builtin} } : undef )
                // $DECLARED{$builtin} )
            : undef;
        $result  = ( $sig // return undef )->{result};

        # A DECLARED ROW IS NEVER A JOIN. The join/cap rule says a result
        # varies with its operands, which is a fact measured about an operator.
        # Nothing measures a declaration, so it yields its `result` outright.
        $is_join = $BUILTIN_RESULT_IS_JOIN{$builtin} ? 1 : 0;
    }
    else {
        $result  = _result_type($ir_op) // return undef;
        $is_join = _result_is_join($ir_op);
    }
    return $result unless $is_join;

    return undef unless @operands;
    return undef if grep { !defined || $_ eq 'Unknown' } @operands;

    my $joined = SoN::MOP::Type->named( shift @operands );
    $joined = $joined->join(SoN::MOP::Type->named($_))
        for @operands;
    return undef if !$joined || $joined->name eq 'Unknown';
    # (-"7" is the number -7 and -"abc" the string "-abc": only a number's
    # negation is known to be a number)
    return $joined->name =~ /\A(?:Int|Num)\z/ ? $joined->name : 'Scalar' if !ref $ir_op && $ir_op eq 'Negate';

    # A MEET, not a replacement: the join is right about the operands and says
    # nothing about the operator, so it can escape upward. Bring it down to
    # what the operator can actually produce.
    my $capped = $joined->meet(SoN::MOP::Type->named($result));

    # None means the join and the cap share nothing. The cap is the honest
    # answer: what the operator yields is a fact about the OPERATOR, not about
    # what happened to arrive.
    return ( !$capped || $capped->name eq 'None' ) ? $result : $capped->name;
}

# signature($ir_op) -> a copy of its row, { operands => [...], result => ... },
# or undef. For t/operator-table-agrees-with-chalk.t, which compares rows; a
# caller wanting an op's type asks result_for.
sub signature ($ir_op) {
    my $sig = $SIGNATURES{$ir_op} or return undef;
    return { operands => [ $sig->{operands}->@* ], result => $sig->{result} };
}

# known_ops() -> every op this table describes. For tests that assert coverage.
sub known_ops () {
    return sort keys %SIGNATURES;
}

# known_builtins() -> every BUILTIN this table describes. The builtin index's
# counterpart of known_ops, and the only window onto it: the rows themselves
# stay private, and a caller still asks `result_for` for any actual answer.
sub known_builtins () {
    return sort keys %BUILTIN_SIGNATURES;
}

1;
