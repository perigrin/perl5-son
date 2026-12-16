# ABOUTME: A match takes its subject from a pad target, the stack (OPf_STACKED),
# ABOUTME: or $_ — never from the op's targ unconditionally.

use v5.42.0;
use utf8;
use Test2::V0;

use SoN;
use SoN::FromOptree;

# Translate a code string under rpeep suppression (the production -MO=SoN path)
# and return the graph, or die on GAP/compile error.
sub translate ($code) {
    SoN::OptSuppress::suppress_peep();
    my $cv = eval $code;
    my $cerr = $@;
    SoN::OptSuppress::restore_peep();
    die "compile failed: $cerr" if $cerr;
    return SoN::FromOptree->translate($cv);
}

sub nodes_of ($g, $op) { grep { $_->operation eq $op } $g->nodes->@* }

# ---------------------------------------------------------------------------
# The subject of a match reaches the op three ways, and only ONE of them is the
# op's pad target (measured, perl 5.42):
#
#   $s =~ /re/   lexical subject IS the pad target      targ=1  flags=0x02
#   $g =~ /re/   package subject is PUSHED              targ=0  flags=0x46
#   /re/         unbound: the subject is $_             targ=0  flags=0x02
#
# Reading targ unconditionally gave the two targ-less forms a fabricated read of
# pad slot 0, emitted as LexicalAccess(varname: "$?0") — a name that belongs to no
# variable. That node reached the LLVM backend unstamped and GAPped there, so
# the failure LOOKED like a missing type. It was not: stamping it would have
# compiled a match against an uninitialized slot, turning a loud refusal into a
# silent wrong answer.
# ---------------------------------------------------------------------------

subtest 'an unbound match reads $_, resolved to its reaching definition' => sub {
    my $g = translate('sub { $_ = "test"; /^test/ ? 1 : 0 }');

    my @pads = nodes_of($g, 'LexicalAccess');
    is(scalar @pads, 0, 'no LexicalAccess is fabricated for the missing subject')
        or diag('varnames: ' . join(',', map { ( $_->sigil // '' ) . ( $_->symbol // '' ) // '(undef)' } @pads));

    # $_ is the package scalar main::_, an ordinary SSA variable, so the match
    # subject is the VALUE bound by `$_ = "test"` — not a node naming the
    # variable. Building a fresh EntryDef here instead would bypass the
    # binding and reach the backend as an untyped entry definition.
    my ($match) = nodes_of($g, 'RegexMatch');
    ok($match, 'the match node exists') or return;
    my $subject = $match->v1_inputs->[0];
    is($subject->operation, 'Constant', 'its subject is the reaching definition');
    is($subject->value, 'test', '... the value $_ was assigned');
};

subtest 'the match observes the assignment, whatever its value' => sub {
    # The point of the fix: the subject is whatever $_ was last defined as. A
    # subject that did not track the definition would match against something
    # else entirely (originally: an uninitialized pad slot).
    my $g = translate('sub { $_ = "nope"; /^test/ ? 1 : 0 }');
    my ($match) = nodes_of($g, 'RegexMatch');
    is($match->v1_inputs->[0]->value, 'nope',
        'a different assignment gives the match a different subject');
};

subtest 'a package-scalar subject is popped from the stack (OPf_STACKED)' => sub {
    my $g = translate('sub { our $pkgsubj = "test"; $pkgsubj =~ /^test/ ? 1 : 0 }');

    is(scalar nodes_of($g, 'LexicalAccess'), 0, 'no fabricated LexicalAccess');

    # A package scalar this body stores is read through memory: the subject
    # is the read at that store's version, and the store holds the value.
    my ($match) = nodes_of($g, 'RegexMatch');
    my $subject = $match->v1_inputs->[0];
    is($subject->operation, 'EntryDef', 'the pushed subject is the read of the package scalar');
    my ($store) = grep { ref $_ && $_->operation eq 'EntryWrite' } $subject->v1_inputs->@*;
    ok($store, '... at the version its store made') or return;
    is($store->v1_inputs->[1]->value, 'test', '... not a read of pad slot 0');
};

subtest 'an UNASSIGNED $_ is the entry definition' => sub {
    # With no reaching definition in this unit, the subject names the variable's
    # incoming value — the one role EntryDef keeps under package-scalar SSA.
    my $g = translate('sub { /^test/ ? 1 : 0 }');
    my ($match) = nodes_of($g, 'RegexMatch');
    ok($match, 'the match node exists') or return;
    my $subject = $match->v1_inputs->[0];
    is($subject->operation, 'EntryDef', 'the subject is the entry definition');
    is($subject->symbol, '_', '... naming $_');
};

subtest 'a lexical subject still comes from the pad target' => sub {
    my $g = translate('sub { my $s = "test"; $s =~ /^test/ ? 1 : 0 }');

    my ($match) = nodes_of($g, 'RegexMatch');
    my $subject = $match->v1_inputs->[0];
    isnt($subject->operation, 'EntryDef',
        'a lexical subject is NOT rerouted to a package scalar');
};

subtest 'a runtime pattern on a pushed subject pops in push order' => sub {
    # Both the subject and the matcher are on the stack, and this USED to
    # refuse on the grounds that the pop order was not established. It is:
    # regcomp is transparent and pushes the matcher AFTER the subject, so push
    # order gives pop order. `=~` is a binop and Match(subject, pattern) has
    # the operand order a binop has.
    #
    # The hazard the old refusal named is real and is what this now pins --
    # popping the subject first takes the PATTERN, and the swap is silent
    # because a Match with two inputs looks well-formed either way.
    # THE SUBJECT AND PATTERN MUST DIFFER, or the assertion cannot see a swap.
    # perl folds `our $ps = "x"` to a Constant, and `qr/x/` is a Constant whose
    # value is also "x" -- so that pairing is blind to the very inversion this
    # subtest exists to catch. Distinct values, and distinct const_types.
    my $g = translate('sub { our $ps = "abc"; my $re = qr/b/; $ps =~ $re ? 1 : 0 }');

    my ($match) = nodes_of($g, 'Match');
    ok($match, 'it builds a Match rather than refusing') or return;
    is(scalar($match->v1_inputs->@*), 2, 'a binop: two operands');

    my ($subject, $pattern) = $match->v1_inputs->@*;
    # (the subject is the read of $ps at its store: a written package scalar
    # is read through memory, and the store holds "abc")
    my ($store) = grep { ref $_ && $_->operation eq 'EntryWrite' } $subject->v1_inputs->@*;
    ok($store, 'operand 0 is a read at the store of $ps') or return;
    is($store->v1_inputs->[1]->value, 'abc', 'operand 0 is the SUBJECT');
    is($pattern->value, 'b',   'operand 1 is the PATTERN');
    is($pattern->const_type, 'regex', '... and it is the compiled regex');
};

done_testing;
