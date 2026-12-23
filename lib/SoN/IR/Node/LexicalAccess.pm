# ABOUTME: IR node for accessing a lexical pad slot by target index and variable name.
# ABOUTME: Used to represent $x, @arr, %hash style variable reads in the Sea of Nodes graph.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::Access;

class SoN::IR::Node::LexicalAccess :isa(SoN::IR::Node::Access) {
    field $targ    :param :reader;
    # THE PARTS, NOT THE BLOB. This carried the whole spelling as one string
    # ('@a'), which forced every consumer to re-parse it -- two hand-rolled
    # parsers existed for the same string, `substr($v, 0, 1)` in the producer
    # and `s/\A[\@\%]//` in the deparse emitter.
    #
    # perl's own terms (Symbol.pm): `qualify` turns "symbol names" into
    # qualified "variable names", and `qualify("x")` is "main::x" -- NO SIGIL,
    # because the symbol table is sigil-free. The sigil selects a slot WITHIN
    # the glob, which is why $x and @x share one entry.
    field $sigil  :param :reader;
    field $symbol :param :reader;
    # Shared with a named sub (or, in a sub, with the program): the file-level
    # variable itself, declared once above every sub. See
    # docs/plans/2026-09-29-a-named-sub-shares-the-file-lexical.md.
    field $shared :param :reader = 0;
    # ...and of those, the FILE's (the program's own, or one a named sub reaches
    # out to) -- not a sub's own aggregate a closure in it captures, which is
    # made anew each call. Set once the graph is built (FromOptree): 1 for
    # the program's file, a followed module's path (as perl compiled it) for
    # that module's -- `$x` in two files is two variables.
    field $file :reader = 0;
    method set_file($v) { $file = $v || 0; return }
    # A `my` MADE ANEW EACH PASS of a loop, as a place handed to a call (wire
    # `fields.fresh_each_pass`, as a Ref says it): a consumer gives each pass
    # its own scalar, which the callee's `\$_[N]` may outlive.
    field $fresh_each_pass :param :reader = 0;

    # BOTH REQUIRED, and the sigil is the load-bearing half. This node is
    # hash-consed by content, so two LexicalAccess nodes with the same symbol and
    # no sigil ARE THE SAME NODE -- `$_` and `@_` would silently become one.
    # That is the collision the stash-key work hit from the other direction:
    # one stash holds `$x` and `@x` as unrelated variables.
    #
    # EntryDef has required its sigil since it was written. This did not, and
    # a guarantee enforced at only one end of a wire is a convention rather
    # than a contract -- the chalk deserializer dies on a sigil-less
    # LexicalAccess, so the producer should not be able to emit one.
    ADJUST {
        # EVERY ACCESS TO A SHARED SLOT IS SHARED, by rule here and not per
        # builder: the s///r and tr///r subject was built without it, so one
        # read of a closed-over $x was a local slot a sub's store never
        # reached (sixth final audit, U11: ud417, ud423, uk373).
        $shared = 1
            if !$shared && defined $targ && $SoN::FromOptree::SHARED_SLOTS
            && $SoN::FromOptree::SHARED_SLOTS->{$targ};
        # A SECOND LEXICAL AGGREGATE OF THE SAME NAME in this sub is spelled
        # apart, and a second scalar kept in memory -- see
        # %SoN::FromOptree::PAD_SYMBOL.
        $symbol = $SoN::FromOptree::PAD_SYMBOL{$targ}
            if defined $targ && defined $sigil
            && defined $SoN::FromOptree::PAD_SYMBOL{$targ};
        # A SECOND SHARED FILE SCALAR OF THE SAME NAME, likewise -- see
        # SoN::FromOptree::_shared_scalar_renames.
        $symbol = $SoN::FromOptree::SHARED_SYMBOL{$targ}
            if $shared && defined $targ && defined $sigil && $sigil eq '$'
            && defined $SoN::FromOptree::SHARED_SYMBOL{$targ};
        die "LexicalAccess: a sigil is required (\$_ and \@_ are different"
          . " variables, and this node is hash-consed by content)\n"
            unless defined $sigil && length $sigil;
        die "LexicalAccess: a symbol is required\n"
            unless defined $symbol && length $symbol;
    }

    method operation() { 'LexicalAccess' }

    method content_hash() {
        # Identity is the variable name plus inputs. `targ` (the pad-slot index)
        # is CV-local and unstable across compilation units, so it is NOT
        # identity-bearing: two semantically identical reads at different pad
        # indices must hash-cons together. `targ` is retained as a field for
        # diagnostics / round-trip only (no consumer reads it behaviorally;
        # LexicalAccess resolves to its VarDecl via inputs[0]).
        return join('|', 'LexicalAccess', "sigil=$sigil", "symbol=$symbol",
            ($shared ? 'shared' : ()), ($fresh_each_pass ? 'fresh' : ()), $self->_serialize_inputs());
    }
}

SoN::XS::overlay('SoN::IR::Node::LexicalAccess');
