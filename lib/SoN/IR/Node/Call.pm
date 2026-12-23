# ABOUTME: Method, subroutine, or builtin call node in the Chalk IR.
# ABOUTME: Carries dispatch kind (method/sub/builtin) and callee name.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Value;

class SoN::IR::Node::Call :isa(SoN::IR::Value) {
    field $dispatch_kind :param :reader;
    field $name          :param :reader;

    # WHAT A FOLDED `sort` COMPARES, and in which direction. perl folds the
    # standard comparators into flags, so those sorts carry no block -- and
    # without these two facts three programs with three different answers are
    # indistinguishable on the wire. Undef for every other builtin.
    field $sort_cmp   :param :reader = undef;   # numeric | string
    field $sort_order :param :reader = undef;   # ascending | descending

    # THE `methods` KEY OF AN UNFOLDABLE COMPARATOR's BODY. A comparator perl
    # could not fold is a CALLEE -- an inline block, or a named sub -- and the
    # body lives beside the other graphs under this name rather than nested
    # here, the same shape AnonSub uses and for the same reason (a nested graph
    # has no serializer arm on either side of the wire).
    #
    # MUTUALLY EXCLUSIVE WITH sort_cmp/sort_order, which describe a fold. A
    # stacked sort's private bits do not describe its comparator -- measured,
    # `sort { $b->[1] <=> $a->[1] }` carries private=0x0, which reads as
    # "string ascending" and is false about a numeric descending sort -- so a
    # consumer seeing this field must order by the body and ignore the other
    # two. Undef for a folded sort and for every other builtin.
    field $sort_cmp_body :param :reader = undef;

    # THE PACKAGE OF THE SORT'S CALL SITE, beside sort_cmp_body. perl sets $a
    # and $b in this package, not the comparator's, so a consumer calling the
    # comparator must do it from here or the body reads unset globals.
    field $sort_package :param :reader = undef;

    # paren_form: true when the source used the parens-bounded call form
    # (e.g., `push(@arr, $x)`) rather than the bare list-op form
    # (e.g., `push @arr, $x`). Threaded from CallExpression alt 0 (paren
    # form) at parse time; defaults to false for backward compatibility
    # with the many sites that construct Call without setting it.
    # Consumed by the ExpressionList reify in Perl/Actions.pm: a bare
    # list-builtin call (paren_form false) absorbs the remaining list items
    # into its args; a paren-form call does not.
    # THE CALLSITE'S CONTEXT, from entersub's OPf_WANT: 'void' | 'scalar' |
    # 'list'. A perl sub is compiled ONCE and cannot see how it was called --
    # `wantarray` is a runtime function for exactly that reason -- so a callee
    # returning a list must carry both readings and the CALLSITE must say which
    # one it wants. Measured: the same f() gives 30 in scalar context and
    # 10,20,30 in list context, and the two entersubs differ only in this flag
    # (sKS vs lKS). Absent for a call whose context was not recorded.
    field $want :param :reader = undef;
    # (`caller`: the sub's own caller's context, threaded in -- a way into
    # the sub's value made in it; docs/research/2026-12-05-list-assign-
    # targets-and-the-caller-s-context.md, part 2)
    method set_want($w) { $want = $w }

    # THE BLOCK EVAL (or try) whose body this call is in, in its graph, or
    # undef: the callee's own die names no eval, so the call says which
    # catches it (as an Unwind's eval_id does for a die in this graph).
    # A CALL'S SITE, its statement's file, line and package: what `caller`
    # in the callee answers, and perl's message where no class answers a
    # method ("Can't locate object method ...").
    field $file :reader = undef;
    field $line :reader = undef;
    field $site_package :reader = undef;
    method set_site($f, $l, $p = undef) { ($file, $line, $site_package) = ($f, $l, $p) }

    field $eval_id :reader = undef;

    method set_eval_id($id) {
        $eval_id = $id;
        return;
    }

    # (A builtin that reads memory takes it as `mem`, SoN::IR::Node's
    # mem_in: never an input, so a `shift` result passed as the last ARGUMENT
    # is not taken for the edge. Wire v1 says `memory_input` and puts it last.)
    field $paren_form :param :reader = false;

    # `&name;` -- ampersand, no parentheses -- hands the CALLER's @_ to the
    # callee instead of a fresh one. entersub says so with OPpENTERSUB_AMPER
    # and no OPf_STACKED. The call then has no argument inputs, yet it is not
    # a no-argument call; a consumer must pass @_ through.
    field $shares_args :param :reader = false;

    # A direct call that RUNS AN EVAL STRING: perl's `eval STRING` whose code
    # B::SoN knew and compiled where it runs, as the body this call names (an
    # anonymous sub over the lexicals the code names, whose cells the AnonSub
    # of that name holds). It stands inside the eval's trap -- a Region with
    # eval_entry and eval_id -- as a block eval's body would.
    field $string_eval :param :reader = false;

    # The callee exists and was compiled elsewhere -- another module, an
    # import, XS. Not in this wire, and not missing: the program that loads
    # this one also loads it.
    field $external :param :reader = false;
    # ...and is XS: there is no Perl source for any backend to compile.
    field $xs :param :reader = false;

    # Resolved callee handle (a chalk MOP Method or Sub).
    # Per Phase 4, CallExpression resolves the symbolic name via
    # $mop->find_method() and stores the metaobject reference here so
    # codegen can read the callee's graph/params/return-type directly
    # without going through the symbol table at emit time.
    # May be undef for builtins or unresolved calls (still uses $name).
    #
    # Not part of content_hash: the SAME call signature (same dispatch,
    # name, inputs) should hash-cons to a single node regardless of
    # whether its target has been resolved yet. Resolution is a late
    # decoration applied by ClassBlock's post-pass after all methods
    # in scope have been registered on the MOP.
    field $target :param :reader = undef;

    # param_names: for Call(name='new'), the ordered list of :param field names
    # matching inputs[1..N]. Mirrors the New node's param_names field.
    # Empty/undef for non-constructor calls.
    field $param_names :param :reader = [];

    # class_name: the statically-known class for method-dispatch calls
    # (constructors included). Class structure is compile-time context, not
    # dataflow — the backend resolves this name against a registry built
    # from the sealed MOP; no metadata object rides as a node input
    # (docs/plans/2026-06-11-llvm-reads-mop-directly.md). Undef for
    # builtins/subs and for calls whose class is not statically known.
    field $class_name :param :reader = undef;

    # resolved_graph: for a direct sub call (dispatch_kind='direct'), the callee
    # SoN::IR::Graph, resolved by name against the loaded graph set. The
    # backend lowers a direct call by lowering this graph's result. Distinct
    # from $target (a MOP::Method/Sub handle for method dispatch); a top-level
    # sub is not a MOP class method, so it rides here. Not part of content_hash
    # (a late decoration, like $target).
    field $resolved_graph :param :reader = undef;

    method operation() { 'Call' }

    method content_hash() {
        return join('|', 'Call',
            "dispatch_kind=$dispatch_kind",
            "name=$name",
            (defined $class_name ? "class_name=$class_name" : ()),
            # THE COMPARATOR IS PART OF THE IDENTITY. Two sorts over the same
            # list differing only in their comparator are different values, and
            # without this they interned to one node.
            (defined $sort_cmp_body ? "sort_cmp_body=$sort_cmp_body" : ()),
            (defined $sort_package ? "sort_package=$sort_package" : ()),
            ($paren_form ? "paren_form=1" : ()),
            ($shares_args ? "shares_args=1" : ()),
            ($string_eval ? "string_eval=1" : ()),
            ($external ? "external=1" : ()),
            ($xs ? "xs=1" : ()),
            $self->_serialize_inputs());
    }

    # Late-binding setter for the resolved callee. Used by ClassBlock's
    # Phase 4 post-pass once the MOP has every class's methods registered.
    method set_target($mop_method) {
        $target = $mop_method;
        return;
    }

    # Late-binding setter for a direct call's resolved callee graph. Applied by
    # the JSON loader once every graph is deserialized.
    method set_resolved_graph($graph) {
        $resolved_graph = $graph;
        return;
    }
}

SoN::XS::overlay('SoN::IR::Node::Call');
