# ABOUTME: IR node for accessing a lexical pad slot by target index and variable name.
# ABOUTME: Used to represent $x, @arr, %hash style variable reads in the Sea of Nodes graph.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::Access;

# field $targ
# THE PARTS, NOT THE BLOB. This carried the whole spelling as one string
# ('@a'), which forced every consumer to re-parse it -- two hand-rolled
# parsers existed for the same string, `substr($v, 0, 1)` in the producer
# and `s/\A[\@\%]//` in the deparse emitter.
#
# perl's own terms (Symbol.pm): `qualify` turns "symbol names" into
# qualified "variable names", and `qualify("x")` is "main::x" -- NO SIGIL,
# because the symbol table is sigil-free. The sigil selects a slot WITHIN
# the glob, which is why $x and @x share one entry.
# field $sigil
# field $symbol
# Shared with a named sub (or, in a sub, with the program): the file-level
# variable itself, declared once above every sub. See
# docs/plans/2026-09-29-a-named-sub-shares-the-file-lexical.md.
# field $shared
# ...and of those, the FILE's (the program's own, or one a named sub reaches
# out to) -- not a sub's own aggregate a closure in it captures, which is
# made anew each call. Set once the graph is built (FromOptree): 1 for
# the program's file, a followed module's path (as perl compiled it) for
# that module's -- `$x` in two files is two variables.
# field $file
# A `my` MADE ANEW EACH PASS of a loop, as a place handed to a call (wire
# `fields.fresh_each_pass`, as a Ref says it): a consumer gives each pass
# its own scalar, which the callee's `\$_[N]` may outlive.
# field $fresh_each_pass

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
# method ADJUST

class SoN::IR::Node::LexicalAccess :isa(SoN::IR::Node::Access) { }

SoN::XS::overlay('SoN::IR::Node::LexicalAccess');
