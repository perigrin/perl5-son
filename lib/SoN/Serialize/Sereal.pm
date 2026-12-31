# ABOUTME: Serialize SoN::IR::Graph instances (built by B::SoN's FromOptree)
# ABOUTME: to the B::SoN wire, a Sereal document. Provides to_sereal(\%named_graphs).

package SoN::Serialize::Sereal;

use v5.42.0;
use utf8;
use Exporter 'import';

our @EXPORT_OK = qw(to_sereal);

# (loaded with B::SoN, before the program: a program may leave the modules
# an encoder needs, such as Carp, unusable by the time it has compiled)
use Sereal::Encoder ();
use Scalar::Util qw(blessed);
use SoN ();
use SoN::Promote ();

# THE WIRE IS VERSION 2 (docs/plans/2026-11-20-wire-v2.md, section 3): `inputs`
# are values only, and `mem_in` / `mem_out` name the memory edges; an eval's
# die leaves by an edge, a loop goes round by one. Wire v1 is gone (stage 6);
# its reader for the deparser is SoN::Wire::as_v1. The `profile` that named
# the parts of v2 during the migration is gone too (stage 10): all are v2.

# _control_in($node) -- the node the wire names as $node's control_in.
sub _control_in ($node) {
    return undef unless $node->can('control_in');
    return $node->control_in;
}


# %main::'s keys at CHECK (B::SoN::compile): 1 where the program made one,
# undef where the toolchain did. A constant-key read of the stash carries
# whether its key was there (stash_has); chalk decides when that holds.
our %STASH_KEYS;



# -----------------------------------------------------------------------
# This is the cross-repo walk-order contract; the corpus gate enforces it.
# This function is a deliberate DUPLICATE of chalk-side IR loader
# copy (the repos are divorced); the gate keeps them honest.
#
# _all_nodes_topo($graph_or_nodes) — return all nodes in topological order.
# Accepts either a SoN::IR::Graph (calls ->nodes) or a plain arrayref of
# already-reachable nodes (a caller that computed its own reachable set via
# a full inputs+consumers BFS, e.g. a producer whose graph was never
# incrementally merge()'d into a Graph's own membership cache). Graph->nodes
# does a DFS over inputs[] only; Phi nodes reference a region via a separate
# field (not inputs[]), so Region may appear after Phi in the base list.
# This function re-sorts to ensure Phi region references are always
# serialized before their Phi nodes.
# -----------------------------------------------------------------------
sub _all_nodes_topo ($graph_or_nodes) {
    my $base = ref($graph_or_nodes) eq 'ARRAY'
        ? $graph_or_nodes
        : $graph_or_nodes->nodes;

    # Collect any Phi region nodes AND control_in-linked nodes not already in
    # the base list. Graph::nodes()'s membership cache is seeded by
    # merge()/_seed() and its consumer walk is filtered to cached members
    # (Graph.pm's `in_cache` check) -- a node reachable ONLY via a control_in
    # edge (produce-time control: set_control_in registers the use-def edge
    # via add_consumer, but never merge()s the node into the graph's own
    # cache) is invisible to that walk and would silently vanish from the
    # serialized output. Two distinct shapes need adding:
    #   (a) a node whose control predecessor is missing (walk control_in
    #       BACKWARD from every base node -- e.g. a void statement-effect
    #       Call reached only via a Return's control_in); and
    #   (b) a node that is itself missing because its only inbound edge is
    #       ITS OWN control_in pointing at an already-reachable node (e.g. a
    #       loop condition whose control_in is the Loop, but nothing's
    #       inputs() reference the condition) -- walk FORWARD via consumers()
    #       and keep any consumer whose control_in points back at the node
    #       being walked.
    # Fixpoint both directions together (an added node can itself expose
    # further control_in-only neighbors) until nothing new is found.
    my %seen = map { $_->id => 1 } $base->@*;
    my @extra;
    my @frontier = $base->@*;
    while (@frontier) {
        my @next_frontier;
        for my $node (@frontier) {
            if ($node->operation eq 'Phi') {
                my $region = $node->region;
                if (defined $region && !$seen{ $region->id }++) {
                    push @extra, $region;
                    push @next_frontier, $region;
                }
            }
            # (a) backward: this node's own control predecessor.
            if (defined _control_in($node)) {
                my $ctrl = _control_in($node);
                if (!$seen{ $ctrl->id }++) {
                    push @extra, $ctrl;
                    push @next_frontier, $ctrl;
                }
            }
            # (b) forward: a consumer whose control_in IS this node.
            if ($node->can('consumers')) {
                for my $c ($node->consumers->@*) {
                    next unless blessed($c);
                    next unless defined _control_in($c)
                        && _control_in($c)->id eq $node->id;
                    next if $seen{ $c->id }++;
                    push @extra, $c;
                    push @next_frontier, $c;
                }
            }
        }
        @frontier = @next_frontier;
    }

    # Always re-sort via DFS post-order so that Phi regions are guaranteed
    # to precede their Phi nodes (region is a predecessor, not in inputs[]).
    my @all = grep { blessed($_) } ($base->@*, @extra);
    my %visited;
    my %in_progress;
    my @order;

    # Predecessors of a node are its inputs plus, for Phi, its region, plus
    # (control-aware topo) its control_in edge when it has one. A node whose
    # ONLY inbound edge is control_in (e.g. a void statement-effect Call with
    # no data consumer) has no ordering constraint from inputs() alone and
    # could otherwise be emitted AFTER whatever reads it via control_in (e.g.
    # a Return whose control_in it is) -- a genuine forward reference the
    # loader would reject. Adding control_in as a predecessor here forces it
    # to be visited (and thus emitted) before its control_in consumer,
    # exactly like any other producer edge. control_in never closes a cycle
    # back through itself the way a loop Phi's backedge does (it is a
    # straight-line control chain: Start -> effect -> effect -> ... ->
    # Return/Loop), so no cycle-cut exclusion is needed here.
    #
    # A LOOP header Phi's second input (inputs[1], the back-edge value) is
    # the cycle-closing edge: it necessarily forward-references in any
    # serialization order (the loader defer-patches it via set_backedge once
    # every node exists). Treating it as an ordinary predecessor to visit
    # eagerly picks whichever side of the Phi<->backedge cycle the caller's
    # (unordered) input list happens to reach first: if the Phi is visited
    # before the value that reads it (e.g. an Add computing the next
    # iteration), descending into the backedge hits that Add's in-progress
    # cycle guard and lets the Add finish -- and get appended -- BEFORE the
    # Phi, producing a genuine (non-sanctioned) forward reference. Exclude
    # the backedge from a loop Phi's predecessors so only its init input
    # (inputs[0]) and region are visited eagerly, mirroring the
    # pre-unification SoN::IR::Graph::nodes() cycle-cut. A MERGE Phi (region
    # is a Region, not a Loop) has no such cycle and keeps both inputs.
    my $predecessors = sub ($n) {
        my @in = $n->inputs->@*;
        if ($n->operation eq 'Phi' && defined $n->region
                && $n->region->operation eq 'Loop') {
            @in = ($in[0]);
        }
        # (so is a Loop's back input, the last control of its pass: it closes
        # the control cycle -- the `loop` profile's other forward reference)
        @in = ($in[0]) if $n->operation eq 'Loop';
        # An input may itself be an arrayref of nodes rather than a bare node
        # (e.g. Unwind's exception-args list). Its elements are still
        # producer edges -- omitting them here (as a plain `blessed($_)`
        # filter would) lets a node reachable ONLY through that arrayref be
        # ordered AFTER the node referencing it, a forward reference the
        # loader rejects.
        my @preds = map {
            ref($_) eq 'ARRAY'
                ? grep { defined && blessed($_) } $_->@*
                : (defined $_ && blessed($_) ? $_ : ())
        } @in;
        if ($n->operation eq 'Phi' && defined $n->region) {
            push @preds, $n->region;
        }
        if (defined _control_in($n)) {
            push @preds, _control_in($n);
        }
        # (on wire v2 the memory a node names is emitted before it, as an input is)
        push @preds, $n->mem_in if $n->can('mem_in') && defined $n->mem_in;
        return @preds;
    };

    my $visit;
    $visit = sub ($n) {
        # A deep graph is a deep walk: forty nested merges (a dispatch of
        # guarded returns) pass perl's 100-frame warning, and the warning on
        # the producer's stderr is all it costs.
        no warnings 'recursion';
        return unless blessed($n);
        return if $visited{ $n->id };
        return if $in_progress{ $n->id };   # cycle guard
        $in_progress{ $n->id } = 1;
        for my $pred ($predecessors->($n)) {
            $visit->($pred);
        }
        delete $in_progress{ $n->id };
        $visited{ $n->id } = 1;
        push @order, $n;
    };

    for my $node (@all) {
        $visit->($node);
    }

    return \@order;
}


# to_sereal(...) -> the same wire as a Sereal document; wire_data's arguments.
#
# THE SUBSET CHALK'S DECODER READS (Chalk::Sereal::Decoder): protocol v5,
# uncompressed; canonical (keys sorted: the same wire is the same bytes); no
# shared hash keys and no deduped strings, so no COPY or ALIAS. A type is a
# frozen object (its class and its name), and one met again a REFP to it.
sub to_sereal (@args) {
    state $encoder = Sereal::Encoder->new( { protocol_version => 5, canonical => 1, no_shared_hashkeys => 1,
        dedupe_strings => 0, aliased_dedupe_strings => 0, compress => 0, freeze_callbacks => 1 } );
    return $encoder->encode( wire_data(@args) );
}

# wire_data(...) -> the wire as a perl structure, promoted, ready to encode.
sub wire_data ($named_graphs, $classes = undef, $data_section = undef,
             $phase_blocks = [], $modules = [], $graph_module = {},
             $dowarn = undef) {
    my %methods;
    for my $name (sort keys $named_graphs->%*) {
        $methods{$name} = _serialize_graph($named_graphs->{$name});
        # A sub from a followed module says which: an emitter loads it.
        $methods{$name}{module} = $graph_module->{$name}
            if defined $graph_module->{$name};
    }

    my $data = {
        version => 2,
        source  => undef,
        methods => \%methods,
        # (every node built with its memory as an operand says `mem_operand`)
        marks   => { mem_operand => !!1 },
    };

    # The declarative class section (4c): name, parent, fields, method-refs.
    # Chalk's loader replays it through the MOP declare_*/seal API.
    #
    # B::SoN builds these flags as plain 0/1, and they are made booleans HERE:
    # this section has no _extract_fields pass over it, so a plain 1 would reach
    # the wire as `1` where chalk's loader declared a boolean
    # (t/wire-booleans-are-booleans.t).
    $data->{classes} = _booleans($classes)
        if defined $classes && %$classes;

    # The text after __DATA__ / __END__, verbatim. Absent when the source has
    # none, so a consumer never mistakes an empty section for a missing one.
    $data->{data_section} = $data_section if defined $data_section;

    # The modules the program loaded and whose subs are on this wire
    # (B::SoN::_followed_modules), [{ name, file }], sorted. Absent when none.
    $data->{modules} = $modules if $modules && @$modules;

    # PERL'S WARNING SWITCHES for the program, a fact of the whole run:
    # { on => -w or $^W, all_on => -W, all_off => -X }, each a boolean. A
    # __WARN__ handler is called for perl's own warnings, and whether perl
    # raises any outside a `use warnings` is these. (A run-time `$^W = 1` is a
    # store on the graph; this is the value the run starts with.)
    $data->{dowarn} = { map { ( $_ => ( $dowarn->{$_} ? !!1 : !!0 ) ) } keys %$dowarn }
        if $dowarn;

    # The program's BEGIN and END blocks, in source order, each a graph like a
    # method's. Kept out of `methods` because a method is emitted as a named
    # sub, and these are not callable.
    $data->{phase_blocks} = [ map {
        { phase => $_->[0], _serialize_graph( $_->[1] )->%*,
          ( defined $_->[2] ? ( package => $_->[2] ) : () ) }
    } $phase_blocks->@* ] if $phase_blocks && $phase_blocks->@*;

    # THE PROMOTION PASS (design B): every graph is here; turn each place the
    # wire proves private back into a value, marked for the verifier.
    SoN::Promote::promote($data);
    return $data;
}

# _booleans($data) -- copy a structure, re-typing the known boolean keys
# as booleans.
#
# KEYED ON THE FIELD NAME, not on the value's shape. Perl cannot tell a boolean
# 1 from the integer 1, so "looks like 0 or 1" would also convert `fieldix => 0`
# and any count that happened to be 1. The producer knows which fields ARE
# booleans; that list is the fact, and it lives here rather than in the model.
my %BOOLEAN_FIELD = map { $_ => 1 } qw(
    uses_args is_reader invocant has_default is_param is_class
);

# A MAP KEYED BY NAMES -- methods, subs, classes -- has user-chosen keys, and a
# method called `is_param` is a name, not the flag. Its values are converted;
# its keys are not read as field names. Converted at every depth, the methods
# map turned `is_param => "K::is_param"` into `is_param => true`.
my %NAME_KEYED = map { $_ => 1 } qw(
    classes methods subs method_signatures method_return_types method_lines
);

sub _booleans ($data, $names = 0) {
    if (ref $data eq 'HASH') {
        return { map {
            my $v = $data->{$_};
            $_ => ( !$names && $BOOLEAN_FIELD{$_} && !ref $v
                    ? ( $v ? !!1 : !!0 )
                    : _booleans($v, !$names && $NAME_KEYED{$_}) )
        } keys %$data };
    }
    return [ map { _booleans($_) } @$data ] if ref $data eq 'ARRAY';
    return $data;
}

SoN::XS::overlay(__PACKAGE__);

1;
