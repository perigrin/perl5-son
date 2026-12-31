# ABOUTME: Container for a complete Chalk computation graph with hash-cons scope.
# ABOUTME: Owns %cache and $cfg_counter; merge() hash-conses nodes into this graph.
use 5.42.0;
use utf8;
use experimental 'class';
use SoN ();
no warnings 'experimental::class';

# Legacy constructor params (optional, used by existing callers pre-Phase 2).
# New code constructs empty graphs and accumulates via merge().
# field $start_param
# field $returns_param
# field $schedule

# Per-graph hash-cons cache (content-hash → node).
# Scoped to this graph so consumer lists cannot leak across graphs.
# Bidirectional traversal in nodes() relies on per-graph scope: consumer
# lists never reach nodes from a different graph because each graph hash-
# conses its own nodes.
# field %cache

# Unique ID allocator for CFG nodes (If, Proj, Region, Loop, Start, Return, Unwind).
# CFG nodes are never hash-consed; each call site gets a distinct node.
# field $cfg_counter

# Hash-cons a freshly-constructed data node into this graph.
# If an identical node (same content_hash) already exists, returns the existing one.
# Otherwise adds the node to the cache and returns it.
#
# Per-call nodes (counter-suffixed ids: VarDecl#3, Assign#7, If#2, ...)
# are keyed by id, never by content: two content-identical statement
# effects are distinct members, and merge must return the node it was
# handed — substituting a content-equal earlier member would silently
# re-point a statement at the wrong side effect.
# method merge


# Returns the nodes that were explicitly merged/seeded into this graph —
# the membership set ONLY, without the transitive input closure that
# nodes() walks. Use when "belongs to this graph" matters (e.g. which
# nodes are an ADJUST body's statements) rather than reachability.
# method members

class SoN::IR::Graph {
    # Node lists kept (graph address => [ graph, list ]) by a caller that sets
    # this to a hash: B::SoN's passes over finished graphs. Whoever changes an
    # edge drops that graph's (edges_changed). (The graph is held so that its
    # address names no other.)
    our $KEPT;
}

SoN::XS::overlay('SoN::IR::Graph');
