# ABOUTME: Serialize SoN::IR::Graph instances (built by B::SoN's FromOptree)
# ABOUTME: to the B::SoN wire JSON format. Provides to_json(\%named_graphs).

package SoN::Serialize::JSON;

use v5.42.0;
use utf8;
use Exporter 'import';

our @EXPORT_OK = qw(to_json);

use JSON::PP ();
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

sub _stash_has ($node) {
    return () unless %STASH_KEYS;    # serialized outside B::SoN::compile: not known
    my ($h, $k) = $node->inputs->@*;
    return () unless blessed($h) && $h->isa('SoN::IR::Node::EntryDef')
        && $h->sigil eq '%' && $h->symbol eq 'main::'
        && blessed($k) && $k->isa('SoN::IR::Node::Constant')
        && $k->const_type eq 'string' && ( $k->value // '' ) =~ /\A[A-Za-z_]\w*\z/;
    return () if exists $STASH_KEYS{ $k->value } && !$STASH_KEYS{ $k->value };
    return ( stash_has => $STASH_KEYS{ $k->value } ? 1 : 0 );
}

# -----------------------------------------------------------------------
# _extract_fields($node, \%id_remap) — returns a hashref of extra fields
# for nodes that carry them, or undef if no extra fields.
# id_remap is needed for Phi whose region field holds a node reference.
# -----------------------------------------------------------------------
sub _extract_fields ($node, $id_remap) {
    my $op = $node->operation;

    if ($op eq 'Constant') {
        return {
            const_type => $node->const_type,
            value      => defined $node->value ? "${\$node->value}" : undef,
            ( defined $node->flags ? ( flags => $node->flags ) : () ),
        };
    }
    if ($op eq 'Call') {
        return {
            dispatch_kind => $node->dispatch_kind,
            name          => $node->name,
            # (FOR THE PROMOTION PASS ONLY, which takes it off the wire: where
            # each place argument's variable was read where perl pushed it --
            # the version a promoted value is read at, where nothing between
            # stores it. SoN::FromOptree's %ARG_READ_AT.)
            ( do { my $r = $SoN::FromOptree::ARG_READ_AT{ Scalar::Util::refaddr($node) };
                   $r ? ( arg_read_at => [ map { blessed($_) && defined $id_remap->{ $_->id } ? $id_remap->{ $_->id } : undef } @$r ] ) : () } ),
            # WHAT A FOLDED `sort` COMPARES. Emitted only for sort, where perl
            # folded the comparator into flags and the block is therefore
            # absent -- without these, `sort {$a<=>$b}`, `sort {$b<=>$a}` and a
            # bare `sort` are byte-identical while perl gives three answers.
            ( defined $node->sort_cmp
                ? ( sort_cmp => $node->sort_cmp )
                : () ),
            ( defined $node->sort_order
                ? ( sort_order => $node->sort_order )
                : () ),
            # The `methods` key of an unfoldable comparator's body. Present
            # INSTEAD OF sort_cmp/sort_order, never beside them: a stacked
            # sort's private bits describe no fold and reading them as one is
            # wrong (measured: a numeric descending comparator carries
            # private=0x0, which reads as "string ascending").
            ( defined $node->sort_cmp_body
                ? ( sort_cmp_body => $node->sort_cmp_body )
                : () ),
            # The package whose $a and $b the sort sets: its call site's.
            ( defined $node->sort_package
                ? ( sort_package => $node->sort_package )
                : () ),
            # The callsite's context ('void'|'scalar'|'list'). A list-returning
            # callee carries every value AND its scalar reading; this is how a
            # consumer knows which one this callsite asked for.
            ( defined $node->want
                ? ( want => $node->want )
                : () ),
            # `&name;`: the call hands on the caller's @_.
            ( $node->shares_args ? ( shares_args => JSON::PP::true ) : () ),
            # A call that runs an eval string's compiled body.
            ( $node->string_eval ? ( string_eval => JSON::PP::true ) : () ),
            # The eval whose body the call is in (see Unwind's).
            ( defined $node->eval_id ? ( eval_id => $node->eval_id ) : () ),
            # A call's site: what `caller` answers in the callee, and what
            # perl's message names where no class answers a method.
            ( defined $node->line ? ( file => $node->file, line => $node->line ) : () ),
            ( defined $node->site_package ? ( package => $node->site_package ) : () ),
            ( $node->external ? ( external => JSON::PP::true ) : () ),
            ( $node->xs ? ( xs => JSON::PP::true ) : () ),
            # The statically-known class for a method dispatch (Class->new).
            ( defined $node->class_name
                ? ( class_name => $node->class_name )
                : () ),
            # Constructor :param keys parallel to the value inputs.
            ( defined $node->param_names
                ? ( param_names => $node->param_names )
                : () ),
        };
    }
    # `\(@a)` -- a reference to each element, a List -- rather than `\@a`.
    if ($op eq 'Ref') {
        my %f = ( ($node->each ? (each => JSON::PP::true) : ()),
                  ($node->fresh_each_pass ? (fresh_each_pass => JSON::PP::true) : ()),
                  ( defined $node->lvalue ? ( lvalue => $node->lvalue ) : () ),
                  ($node->anon ? (anon => JSON::PP::true) : ()),
                  # One that may die names its statement (Unwind's two fields).
                  ( defined $node->line ? ( file => $node->file, line => $node->line ) : () ) );
        return %f ? \%f : undef;
    }
    # A BITWISE OP UNDER THE `bitwise` FEATURE says which operator it is:
    # 'numeric' (& | ^ ~) or 'string' (&. |. ^. ~.). Absent for the dual
    # operator, which decides from its operands at runtime.
    if ($op =~ /\A(?:BitAnd|BitOr|BitXor|Complement)\z/) {
        my %f = ( ( defined $node->flavor ? ( flavor => $node->flavor ) : () ), ( $node->integer ? ( integer => JSON::PP::true ) : () ) );
        return %f ? \%f : undef;
    }
    # A PAD-BOUND AGGREGATE CARRIES THE NAME IT WAS BOUND TO, so a consumer can
    # WRITE the container. Without it an element store is unrenderable: the
    # aggregate is represented by the literal that initialised it, and
    # `(1,2,3)[0] = 7` is not assignable. Absent for an anonymous aggregate,
    # where there is no variable to name -- the stamp already separates the two
    # (Array/Hash vs ArrayRef/HashRef).
    if ($op eq 'ArrayLiteral' || $op eq 'HashLiteral') {
        return {
            ( defined $node->sigil  ? ( sigil  => $node->sigil )  : () ),
            ( defined $node->symbol ? ( symbol => $node->symbol ) : () ),
            ( $node->rebinds ? ( rebinds => JSON::PP::true ) : () ),
        };
    }

    if ($op eq 'AnonSub') {
        # The `methods` key holding this sub's body -- same field name Call
        # uses for the same purpose, so a consumer reads one spelling.
        return {
            ( defined $node->name ? ( name => $node->name ) : () ),
            # The captured variable names, POSITIONAL with the value inputs:
            # input N is the cell for captures[N], which the body reads as
            # CellParam(index => N). The body is a separate graph, so this
            # correspondence has to be on the wire -- there is no shared pad
            # to imply it.
            ( defined $node->captures && $node->captures->@*
                ? ( captures => $node->captures )
                : () ),
        };
    }
    if ($op eq 'MakeCell') {
        return {
            ( defined $node->cell_name ? ( cell_name => $node->cell_name ) : () ),
            # WHETHER ANY CLOSURE OVER THIS CELL WRITES IT. False lets a
            # consumer skip the cell and pass the value directly; true means
            # the indirection is load-bearing. JSON::PP booleans so the
            # consumer reads true/false rather than 1/"".
            captured_written =>
                ( $node->captured_written ? JSON::PP::true : JSON::PP::false ),
            ( $node->fresh_each_pass ? ( fresh_each_pass => JSON::PP::true ) : () ),
        };
    }
    if ($op eq 'CellParam') {
        # `index` is the position in the enclosing AnonSub's inputs; `name` is
        # the source variable, for diagnostics.
        return {
            index => $node->index,
            ( defined $node->name ? ( name => $node->name ) : () ),
        };
    }
    if ($op eq 'Phi') {
        # predecessors[i] is the Proj that inputs[i] arrives along. It rides
        # the wire as node INDICES, like region, and is omitted when the Phi
        # does not record it (a loop Phi pairs with the loop's entry and back
        # edges rather than a predecessor list).
        #
        # This is what lets the consumer answer "which slot is the then arm?"
        # by reading a field instead of searching the graph. The search it
        # replaces took three fixes and shipped an inverted merge in both
        # polarities -- see
        # docs/research/2026-08-18-phi-pairing-should-not-be-a-search.md in the
        # chalk repo.
        my $preds = $node->can('predecessors') ? $node->predecessors : undef;
        my @pred_ids;
        if (defined $preds && ref $preds eq 'ARRAY') {
            for my $p (@$preds) {
                # A predecessor outside the emitted set cannot be referenced by
                # index. Drop the whole list rather than emit a partial one the
                # consumer would silently mis-pair.
                unless (defined $p && defined $id_remap->{ $p->id }) {
                    @pred_ids = ();
                    last;
                }
                push @pred_ids, $id_remap->{ $p->id };
            }
        }
        return {
            region => $id_remap->{ $node->region->id },
            (@pred_ids ? (predecessors => \@pred_ids) : ()),
            ($node->memory ? (memory => JSON::PP::true()) : ()),
            # THE MEMORY WHERE A SUB'S EXITS MERGE (wire v2): only its Return
            # names it, and v1 has no place for it. Said, so a reader of v1
            # (SoN::Wire::as_v1) can leave it out: on the wire it is shaped
            # like a merge's memory Phi a Return names, which v1 keeps.
            ($node->v2_only ? (exits => JSON::PP::true()) : ()),
        };
    }
    if ($op eq 'Proj') {
        return { index => $node->index };
    }
    if ($op eq 'Assign') {
        my %f = (
            # A BINDING RECORD, not a store (wire v2): as B::SoN built it.
            ( $node->record ? ( record => JSON::PP::true ) : () ),
            ( $node->if_changed ? ( if_changed => JSON::PP::true ) : () ),
            ( defined $node->targets ? ( targets => 0 + $node->targets ) : () ),
            ( $node->local ? ( local => JSON::PP::true ) : () ),
        );
        return %f ? \%f : undef;
    }
    if ($op eq 'Return') {
        my %f = (
            ( $node->implicit  ? ( implicit  => JSON::PP::true ) : () ),
            ( $node->valueless ? ( valueless => JSON::PP::true ) : () ),
        );
        return %f ? \%f : undef;
    }
    if ($op eq 'PackageMark') {
        return { package => $node->package };
    }
    if ($op eq 'Leave') {
        return { kind => $node->kind, label => $node->label };
    }
    if ($op eq 'TernaryExpr') {
        return defined $node->rebind_arm ? { rebind_arm => 0 + $node->rebind_arm } : undef;
    }
    # NO PAD INDEX. `targ` is perl's scratchpad slot -- an artifact of how perl
    # stores a lexical in one CV, meaningless to a consumer, and unstable across
    # compilation units by the producer's own account (LexicalAccess::content_hash
    # excludes it for exactly that reason). Shipping it invited a consumer to
    # key on a number we tell them not to trust.
    #
    # Identity does not need it: two shadowed `my $x` stay distinct on the wire
    # because their MEMORY inputs differ, not because of the slot number.
    if ($op eq 'LexicalAccess') {
        return {
            ( defined $node->sigil  ? ( sigil  => $node->sigil )  : () ),
            ( defined $node->symbol ? ( symbol => $node->symbol ) : () ),
            ( $node->shared ? ( shared => 1 ) : () ),
            ( $node->file ? ( file => $node->file ) : () ),
        };
    }
    if ($op eq 'FieldAccess') {
        return {
            field_index => $node->field_index,
            field_stash => $node->field_stash,
        };
    }
    if ($op eq 'Parameter') {
        return {
            # The INDEX is the identity: a parameter is a value identified by
            # POSITION, and two reads of parameter 0 are one node. The name is
            # debug information; the sigil is what types it ($ scalar, @ array,
            # % hash), and a slurpy is NOT always an array -- `sub f(%h)` is a
            # hash.
            index => $node->index,
            name  => $node->name,
            sigil => $node->sigil,
            # When the default (the node's one input) applies: 'absent',
            # 'undef' or 'false'. Absent for a parameter with no default.
            ( defined $node->default_when
                ? ( default_when => $node->default_when ) : () ),
        };
    }
    # A BINDING IS NOT A STORE. `*g = \@a` aliases the NAME; `$g = \@a` stores a
    # reference. Emitted only when true, so an ordinary store is unchanged on
    # the wire.
    if ($op eq 'EntryWrite') {
        return undef unless $node->binds || $node->local;
        return { ( $node->binds ? ( binds => JSON::PP::true ) : () ), ( $node->local ? ( local => JSON::PP::true ) : () ) };
    }
    # WHEN THE LOOP'S BOUND IS EVALUATED -- see SoN::IR::Node::Loop. Emitted
    # only for the 'entry' form, so a consumer that does not know the field
    # keeps today's behaviour and an ordinary while/for wire is unchanged.
    if ($op eq 'Loop') {
        return ( ( $node->bound // 'each' ) eq 'entry' )
            ? { bound => 'entry' } : { bound => 'each' };
    }
    if ($op eq 'EntryDef') {
        return {
            package => $node->package,
            # The sigil is part of the variable's IDENTITY, not decoration:
            # `$_` and `@_` share the glob name `_` and are DIFFERENT
            # variables. Dropping it here would re-merge on the loader side
            # exactly what the producer just kept apart.
            sigil      => $node->sigil,
            symbol => $node->symbol,
            ( defined $node->metaclass ? ( metaclass => $node->metaclass ) : () ),
        };
    }
    if ($op eq 'CompoundAssign') {
        return { op => $node->op };
    }
    if ($op eq 'PostfixDeref') {
        return { sigil => $node->sigil, ($node->copy ? (copy => 1) : ()),
            ( defined $node->line ? ( eval_id => $node->eval_id, file => $node->file, line => $node->line, strict => ( $node->strict ? JSON::PP::true : JSON::PP::false ), package => $node->package ) : () ) };
    }
    # A MATCH WITH CODE BLOCKS names their bodies, in pattern order; emitted
    # only then, so every other match's wire is unchanged.
    my @code = ( $op =~ /\A(?:Regex)?Match\z/ && $node->code_bodies ) ? ( code_bodies => [ $node->code_bodies->@* ] ) : ();
    if ($op eq 'Match') {
        return { flags => $node->flags, @code };
    }
    if ($op eq 'RegexMatch') {
        return {
            pattern => $node->pattern,
            flags   => $node->flags,
            @code,
        };
    }
    # A Print states whether its operand 0 is an explicit filehandle. Emitted
    # only when true, so a plain print's node is byte-identical to before.
    if ($op eq 'Print') {
        return $node->has_filehandle ? { has_filehandle => JSON::PP::true } : undef;
    }
    # A Count the producer synthesized says so; emitted only when true.
    if ($op eq 'Count') {
        return $node->presence_test ? { presence_test => JSON::PP::true } : undef;
    }
    if ($op eq 'RegexSubst') {
        return {
            pattern     => $node->pattern,
            replacement => $node->replacement,
            flags       => $node->flags,
            # Emitted only when true, so a literal-pattern node's wire is
            # byte-identical to before. Same rule as Print's has_filehandle.
            ($node->pattern_is_input
                ? (pattern_is_input => JSON::PP::true) : ()),
            (defined $node->replacement_body
                ? (replacement_body => $node->replacement_body) : ()),
        };
    }
    # A ListAppend's inputs do not say whether the last one is a contribution
    # (map) or a predicate (grep), and the stamps cannot separate them.
    # A block eval's Region names where the protected body began. Emitted only
    # when set, so every other Region's wire is unchanged.
    # A die names the block eval that lexically holds it; emitted only then.
    # `use integer` arithmetic says so.
    my @integer = $node->can('integer') && $node->integer ? ( integer => JSON::PP::true ) : ();
    if (( $op eq 'Divide' || $op eq 'Modulo' ) && defined $node->line) {
        return { ( defined $node->eval_id ? ( eval_id => $node->eval_id ) : () ),
                 file => $node->file, line => $node->line, @integer };
    }
    return {@integer} if @integer;
    if ($op eq 'Unwind') {
        my %f = (
            ( defined $node->eval_id ? ( eval_id => $node->eval_id ) : () ),
            ( defined $node->line ? ( file => $node->file, line => $node->line ) : () ),
            ( $node->rethrow ? ( rethrow => JSON::PP::true ) : () ),
            ( defined $node->leave ? ( leave => $node->leave, label => $node->label ) : () ),
        );
        return %f ? \%f : undef;
    }
    if ($op eq 'Region' && $node->catch) {
        return { catch => JSON::PP::true, ( defined $node->eval_id ? ( eval_id => $node->eval_id ) : () ) };
    }
    if ($op eq 'Region') {
        my $entry = $node->can('eval_entry') ? $node->eval_entry : undef;
        # As a node INDEX, like `region` and `predecessors`. An entry outside
        # the emitted set is dropped rather than referenced by a hash the
        # consumer cannot resolve.
        return undef unless defined $entry
                         && defined $id_remap->{ $entry->id };
        return { eval_entry => $id_remap->{ $entry->id },
                 # A list- or runtime-context eval: how its value binds.
                 ( defined $node->eval_want
                     ? ( eval_want => $node->eval_want ) : () ),
                 ( $node->eval_may_die ? ( eval_may_die => JSON::PP::true ) : () ),
                 ( defined $node->eval_id ? ( eval_id => $node->eval_id ) : () ) };
    }
    # tr///'s character sets and flags. `d` is not recoverable from an empty
    # `to` -- `tr/x//` maps x to itself, `tr/x//d` removes it -- so the flags
    # ride alongside rather than being inferred.
    # chomp and chop are different operations over the same shape, and the
    # inputs do not say which.
    if ($op eq 'ReadOnly') {
        return { if_false => $node->if_false ? 1 : 0 };
    }
    if ($op eq 'Chomp' || $op eq 'ChompValue') {
        return { kind => $node->kind };
    }
    if ($op eq 'Transliterate') {
        return {
            from  => $node->from,
            to    => $node->to,
            flags => $node->flags,
        };
    }
    if ($op eq 'ListAppend') {
        return { collector => $node->collector };
    }
    # A LIST slice's inputs are [indices..., values...] and neither length is
    # recoverable from the other, so the split point rides on the node. The
    # CONTAINER form (aslice/hslice) leaves it 0 and keeps its wire
    # byte-identical: every input but the last is an index there.
    if ($op eq 'Slice') {
        my $n = $node->can('index_count') ? $node->index_count : 0;
        my $k = $node->can('kind') ? $node->kind : undef;
        my %f = (($n ? (index_count => $n) : ()), (defined $k ? (kind => $k) : ()),
            ($node->can('vivify') && $node->vivify ? (vivify => 1) : ()));
        return %f ? \%f : undef;
    }
    if ($op eq 'RegexCapture') {
        return { n => $node->n };
    }
    if ($op eq 'EnvRead') {
        return { key => $node->key };
    }
    if ($op eq 'NewObject') {
        return { class_name => $node->class_name };
    }
    if ($op eq 'FieldInit') {
        return { field_index => $node->field_index, field_stash => $node->field_stash };
    }
    if ($op eq 'SubDefined') {
        return { name => $node->name, answer => ( $node->answer ? 1 : 0 ), unless => [ $node->unless->@* ] };
    }
    if ($op eq 'VarDecl') {
        return { scope => $node->scope };
    }
    if ($op eq 'Coerce') {
        # from_repr/to_repr are part of Coerce's content hash. Without emitting
        # them the chalk loader rebuilds Coerce with UNDEF reprs, so the backend
        # cannot pick the right coercion arm.
        return {
            from_repr => $node->from_repr,
            to_repr   => $node->to_repr,
        };
    }
    if ($op eq 'Exists' || $op eq 'Delete' || $op eq 'ElemRestore') {
        my %f = ( ( defined $node->kind ? ( kind => $node->kind ) : () ), ( $op eq 'Exists' ? _stash_has($node) : () ) );
        $f{at_return} = 1 if $op eq 'ElemRestore' && $node->at_return;
        return %f ? \%f : undef;
    }
    if ($op eq 'Subscript') {
        my %f = ( ( defined $node->kind ? ( kind => $node->kind ) : () ), _stash_has($node) );
        return %f ? \%f : undef;
    }
    if ($op eq 'Lvalue') {
        return { kind => $node->kind };
    }
    if ($op eq 'LocalAlias') {
        return { name => $node->name };
    }
    if ($op eq 'Length') {
        return $node->bytes ? { bytes => 1 } : undef;
    }
    return undef;
}

# -----------------------------------------------------------------------
# This is the cross-repo walk-order contract; the corpus gate enforces it.
# This function is a deliberate DUPLICATE of chalk-side IR Serialize JSON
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

# -----------------------------------------------------------------------
# _serialize_graph($graph) — returns a Perl data structure for one graph.
# -----------------------------------------------------------------------
sub _serialize_graph ($graph) {
    # $graph is a SoN::IR::Graph, but FromOptree builds it by wrapping
    # start+returns at the very end of translate() rather than incrementally
    # merge()-ing every node in as Chalk's own Actions.pm does -- so the
    # Graph's own ->nodes (cache-gated on that membership set) silently
    # drops a node reachable ONLY via consumers() of an already-included
    # node: a while-loop's false-exit Proj (a consumer of Loop with no
    # downstream input reference), a loop condition (attached to its Loop
    # via control_in, not an inputs[] edge), or a void statement-effect Call/
    # Assign/Print reachable only via a downstream node's control_in (e.g. a
    # Return whose control_in is the effect). Do the full inputs+consumers+
    # control_in BFS ourselves (the pre-unification SoN::IR::Graph::nodes
    # contract, extended for produce-time control), then hand the reachable
    # set to Chalk's shared topo-sort (which also fixes up Phi-region
    # ordering and control_in predecessor ordering) rather than
    # reimplementing that half.
    my @worklist = ($graph->start, $graph->returns->@*);
    my %seen;
    my @reachable;
    while (my $n = shift @worklist) {
        next unless blessed($n);
        next if $seen{ $n->id }++;
        push @reachable, $n;
        for my $input ($n->inputs->@*) {
            if (ref($input) eq 'ARRAY') {
                push @worklist, $input->@*;
            }
            else {
                push @worklist, $input;
            }
        }
        push @worklist, $n->consumers->@* if $n->can('consumers');
        push @worklist, _control_in($n)
            if defined _control_in($n);
        push @worklist, $n->mem_in if defined $n->mem_in;
    }
    my $topo_nodes = _all_nodes_topo(\@reachable);

    # A FORWARDED LOOP PHI (trivial at sealing: wire v2 stage 9b) is not
    # written: where it is named, the node it stands for is (its init, made
    # before it, so the order holds).
    my @forwarded = grep { $_->operation eq 'Phi' && $_->resolved != $_ } $topo_nodes->@*;
    if (@forwarded) {
        my %fwd = map { ( $_->id => 1 ) } @forwarded;
        $topo_nodes = [ grep { !$fwd{ $_->id } } $topo_nodes->@* ];
    }

    # Build positional ID remap: node->id => positional index (0, 1, 2, ...)
    my %id_remap;
    for my ($pos, $node) (indexed $topo_nodes->@*) {
        $id_remap{ $node->id } = $pos;
    }
    $id_remap{ $_->id } = $id_remap{ $_->resolved->id } for @forwarded;

    # Emit each node
    my @nodes;
    for my $node ($topo_nodes->@*) {
        my $pos    = $id_remap{ $node->id };
        # An input may be an arrayref of nodes rather than a bare node (e.g.
        # Unwind's exception-args list) -- expand it the same way the
        # reachability walk above already does, rather than assuming every
        # element is blessed.
        my @inputs = map {
            ref($_) eq 'ARRAY'
                ? map { $id_remap{ $_->id } } $_->@*
                : $id_remap{ $_->id }
        } $node->inputs->@*;
        my $fields = _extract_fields($node, \%id_remap);
        # A PLACE: storage an alias is bound to (aliases-as-places).
        if ( $node isa SoN::IR::Node::Access && $node->place ) {
            $fields = { ( $fields // {} )->%*, place => JSON::PP::true,
                ( $node->vivify ? ( vivify => JSON::PP::true ) : () ),
                ( $node isa SoN::IR::Node::LexicalAccess && $node->fresh_each_pass ? ( fresh_each_pass => JSON::PP::true ) : () ) };
        }

        my %entry = (
            id     => $pos,
            op     => $node->operation,
            inputs => \@inputs,
        );
        $entry{fields} = $fields if defined $fields;
        if (defined $node->stamp) {
            $entry{stamp} = $node->stamp->type;
        }
        # Produce-time control: emit the control_in edge as its own wire key
        # (mirrors the chalk-side loader's expectation) so the loader can
        # decode it back onto control_in directly. Covers both a void
        # statement-effect's control predecessor and a loop-header
        # condition's structural edge to its Loop -- both are control_in at
        # produce time now, with no separate transitional marker table. Only
        # emit when the predecessor is itself part of the serialized set
        # (guaranteed here whenever the node itself is, by
        # _all_nodes_topo's control-aware membership walk).
        # (a Loop's control is its way in, inputs[0], and only that: v2)
        if (defined _control_in($node) && $node->operation ne 'Loop'
                && exists $id_remap{ _control_in($node)->id }) {
            $entry{control_in} = $id_remap{ _control_in($node)->id };
        }
        $entry{mem_in} = $id_remap{ $node->mem_in->id } if defined $node->mem_in;
        # (WHICH mem_in IS AN OPERAND -- the memory the node was built reading,
        # not memory it follows on the chain: said, so a reader of v1 need not
        # guess it by kind; audit 2, clause 3)
        $entry{mem_operand} = JSON::PP::true if defined $node->mem_in && $node->can('mem_operand') && $node->mem_operand;
        $entry{mem_out} = JSON::PP::true if $node->mem_out;
        # Region.head -> the owning If/Loop, set at produce time by
        # StackSim::merge / _build_single_exit / the Loop exit-Region
        # sites. An If/Loop is always a control predecessor of the Region
        # it owns, so it is always already in the topo order (and hence
        # in %id_remap) by the time the Region itself is emitted -- no
        # forward-ref defer-patch needed (unlike the loop-Phi backedge).
        if ($node->operation eq 'Region' && defined $node->head
                && exists $id_remap{ $node->head->id }) {
            $entry{head} = $id_remap{ $node->head->id };
        }

        push @nodes, \%entry;
    }

    # Find start node positional ID
    my $start_pos = $id_remap{ $graph->start->id };

    # Find return node positional IDs
    my @return_pos = map { $id_remap{ $_->id } } $graph->returns->@*;

    return {
        nodes   => \@nodes,
        start   => $start_pos,
        returns => \@return_pos,
    };
}

# -----------------------------------------------------------------------
# to_json(\%named_graphs) — serialize named graphs to a JSON string.
# -----------------------------------------------------------------------
# to_json(...) -> the wire as JSON text (UTF-8 bytes); wire_data's arguments.
sub to_json (@args) {
    my $data = wire_data(@args);
    # ->utf8 BECAUSE THE WIRE IS BYTES AND THE VALUES ARE CHARACTERS.
    # Without it `encode` returns a character string, and printing that to a
    # non-`:utf8` handle writes each character's low byte -- so a string
    # Constant holding anything above U+007F reached the wire as a raw byte,
    # inside JSON every consumer assumes is UTF-8. Measured: 4 of 34 corpus
    # files emitted a wire Python's json.load refuses outright, while perl's
    # decoder accepted it, which is why the producer writing and reading its
    # own wire never noticed.
    #
    # The values here are ALREADY CHARACTERS -- measured, both a "café"
    # literal and a high-byte string arrive with utf8_flag=ON -- so this
    # encodes once rather than twice, and the round trip returns the original
    # string exactly.
    #
    # NOT ->ascii, which is equally correct and optimises for the pathological
    # case: it escapes every non-ASCII character, so "café" becomes
    # "caf\u00e9" and the wire grows ~60% for any program containing ordinary
    # Unicode. Four corpus files carry raw high bytes; far more will one day
    # carry text. See docs/plans/2026-09-13-the-wire-is-not-valid-utf8.md,
    # which also records the measurement I first got backwards.
    return JSON::PP->new->canonical->pretty->utf8->encode($data);
}

# to_sereal(...) -> the same wire as a Sereal document; wire_data's arguments.
#
# THE SUBSET CHALK'S DECODER READS (Chalk::Sereal::Decoder): protocol v5,
# uncompressed; canonical (keys sorted: the same wire is the same bytes); no
# shared hash keys and no deduped strings, so no COPY, REFP or ALIAS. A JSON
# boolean is perl's own boolean here, which Sereal writes as a boolean.
sub to_sereal (@args) {
    state $encoder = Sereal::Encoder->new( { protocol_version => 5, canonical => 1, no_shared_hashkeys => 1,
        dedupe_strings => 0, aliased_dedupe_strings => 0, compress => 0 } );
    return $encoder->encode( _perl_booleans( wire_data(@args) ) );
}

# _perl_booleans($data) -- a copy with each JSON::PP boolean made perl's own.
sub _perl_booleans ($d) {
    return [ map { _perl_booleans($_) } @$d ] if ref $d eq 'ARRAY';
    return { map { ( $_ => _perl_booleans( $d->{$_} ) ) } keys %$d } if ref $d eq 'HASH';
    return $d ? builtin::true : builtin::false if ref $d eq 'JSON::PP::Boolean';
    return $d;
}

# wire_data(...) -> the wire as a perl structure, promoted, ready to encode.
sub wire_data ($named_graphs, $classes = undef, $data_section = undef,
             $phase_blocks = [], $modules = [], $graph_module = {}, $refused = {},
             $dowarn = undef, $start_up = undef) {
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
        marks   => { mem_operand => JSON::PP::true },
    };

    # The declarative class section (4c): name, parent, fields, method-refs.
    # Chalk's loader replays it through the MOP declare_*/seal API.
    #
    # THE MODEL DOES NOT SPEAK JSON. These flags are built as plain 0/1 by
    # B::SoN, and the encoder's boolean type is applied HERE, at the boundary,
    # where it belongs -- a record that reached for JSON::PP::true while being
    # constructed made the producer's data model depend on its serializer.
    #
    # The conversion is not cosmetic: this section is emitted RAW (there is no
    # _extract_fields pass over it), so a plain 1 would reach the wire as `1`
    # where chalk's loader declared a boolean. t/wire-booleans-are-json-booleans.t
    # pins the emitted text for exactly that reason -- a decoded comparison
    # cannot tell `true` from `1`, because JSON::PP decodes them equal.
    $data->{classes} = _json_booleans($classes)
        if defined $classes && %$classes;

    # The text after __DATA__ / __END__, verbatim. Absent when the source has
    # none, so a consumer never mistakes an empty section for a missing one.
    $data->{data_section} = $data_section if defined $data_section;

    # The modules the program loaded and whose subs are on this wire
    # (B::SoN::_followed_modules), [{ name, file }], sorted. Absent when none.
    $data->{modules} = $modules if $modules && @$modules;
    # A followed module's subs B::SoN refused, { name => "GAP: ..." }: a
    # consumer that reaches one refuses in the module's words. Absent: none.
    $data->{refused} = $refused if $refused && %$refused;
    # WHAT RAN BEFORE THE MAIN LINE AND IS NOT ON THE WIRE (B::SoN's
    # _start_up_refusal, audit 3, N9): "GAP: ...". A consumer that runs the
    # program from this wire refuses it; one that loads the modules itself
    # (the deparser's output does) need not.
    $data->{start_up} = $start_up if defined $start_up;

    # PERL'S WARNING SWITCHES for the program, a fact of the whole run:
    # { on => -w or $^W, all_on => -W, all_off => -X }, each a boolean. A
    # __WARN__ handler is called for perl's own warnings, and whether perl
    # raises any outside a `use warnings` is these. (A run-time `$^W = 1` is a
    # store on the graph; this is the value the run starts with.)
    $data->{dowarn} = { map { ( $_ => ( $dowarn->{$_} ? JSON::PP::true : JSON::PP::false ) ) } keys %$dowarn }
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

# _json_booleans($data) -- copy a structure, re-typing the known boolean keys
# as the encoder's booleans.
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

sub _json_booleans ($data, $names = 0) {
    if (ref $data eq 'HASH') {
        return { map {
            my $v = $data->{$_};
            $_ => ( !$names && $BOOLEAN_FIELD{$_} && !ref $v
                    ? ( $v ? JSON::PP::true : JSON::PP::false )
                    : _json_booleans($v, !$names && $NAME_KEYED{$_}) )
        } keys %$data };
    }
    return [ map { _json_booleans($_) } @$data ] if ref $data eq 'ARRAY';
    return $data;
}

SoN::XS::overlay(__PACKAGE__);

1;
