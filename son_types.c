/* ABOUTME: B::SoN's typing passes in C: which nodes of a graph have no type yet, what gives them one,
 * ABOUTME: and which operands want another. The facts are B::SoN::TypeLibrary's, asked once an op. */
#include "son.h"

static int unknown, none, scalar, array, hash;     /* types by number */

/* --- what the library says of an op, or of a builtin by its name --- */

typedef struct {
    int result;                    /* or -1 */
    bool is_join, every;           /* every: each operand is wanted as wants[0] */
    int n, *wants;                 /* (-1 in it: nothing is wanted there) */
} facts_t;

static facts_t *of_kind[SON_NCLASSES];
static signed char sees_undef[SON_NCLASSES];       /* %B::SoN::SEES_UNDEF: 1, or -1 for not */
static HV *of_builtin;                             /* name -> facts_t * */

static int
type_or_none(pTHX_ SV *sv)
{
    int t = -1;
    if (SvOK(sv) && (t = son_type_named(aTHX_ sv)) < 0) croak("Unknown type: %" SVf "\n", SVfARG(sv));
    return t;
}

static facts_t *
ask_library(pTHX_ SV *op)
{
    dSP;
    facts_t *f;
    int n, i;
    Newxz(f, 1, facts_t);
    ENTER;
    SAVETMPS;
    PUSHMARK(SP);
    XPUSHs(op);
    PUTBACK;
    n = call_pv("B::SoN::TypeLibrary::_facts", G_LIST);
    SPAGAIN;
    SP -= n;
    f->result  = type_or_none(aTHX_ SP[1]);
    f->is_join = SvTRUE(SP[2]);
    f->every   = SvTRUE(SP[3]);
    f->n       = n - 3;
    Newx(f->wants, f->n + 1, int);
    for (i = 0; i < f->n; i++) f->wants[i] = type_or_none(aTHX_ SP[4 + i]);
    PUTBACK;
    FREETMPS;
    LEAVE;
    return f;
}

/* the facts of a node's op: a builtin's own (B::SoN::TypeLibrary::type_key) */
static const facts_t *
facts_of(pTHX_ const son_node *n)
{
    if (n->kind == K_Call && n->x[Call_name] && n->x[Call_dispatch_kind] && strEQ(SvPV_nolen(n->x[Call_dispatch_kind]), "builtin")) {
        SV *name = n->x[Call_name];
        HE *he = hv_fetch_ent(of_builtin, name, 0, 0);
        if (!he) {
            AV *key = newAV();
            SV *ref = sv_2mortal(newRV_noinc((SV *)key));
            av_push(key, newSVpvs("Call"));
            av_push(key, newSVsv(name));
            he = hv_store_ent(of_builtin, name, newSViv(PTR2IV(ask_library(aTHX_ ref))), 0);
        }
        return INT2PTR(facts_t *, SvIV(HeVAL(he)));
    }
    if (!of_kind[n->kind]) of_kind[n->kind] = ask_library(aTHX_ son_op_name(aTHX_ n));
    return of_kind[n->kind];
}

static int
wanted(const facts_t *f, SSize_t i)
{
    return f->every ? f->wants[0] : i < f->n ? f->wants[i] : -1;
}

/* --- a node's type and inputs --- */

/* its type, or -1 when it carries no stamp */
static int
type_of(pTHX_ const son_node *n)
{
    return n && n->x[Node_stamp] ? son_stamp_type(aTHX_ n->x[Node_stamp]) : -1;
}

/* v1_inputs: its inputs, then the memory it names as one */
#define ninputs(n) (son_ninputs(n) + ((n)->mem_operand ? 1 : 0))
static son_node *
input(const son_node *n, SSize_t i)
{
    const SSize_t own = son_ninputs(n);
    return i < own ? son_input(n, i) : i == own ? son_mem_operand(n) : NULL;
}

static bool
sv_is(pTHX_ SV *sv, const char *text)
{
    return sv && SvOK(sv) && strEQ(SvPV_nolen(sv), text);
}

/* %SoN::FromOptree::ARGS_COPY has it: the copy a sub makes of an argument */
static GV *args_copy;
static bool
is_args_copy(pTHX_ const son_node *n)
{
    return n->body && GvHV(args_copy) && HvUSEDKEYS(GvHV(args_copy)) && hv_exists_ent(GvHV(args_copy), sv_2mortal(newSVuv(PTR2UV(n->body))), 0);
}

/* --- what is kept of each graph, until _forget_types --- */

typedef struct { son_node *node; SSize_t i; int want; } want_t;
typedef struct begun { struct begun *next; SV *pass; IV at; } begun_t;
typedef struct graph {
    struct graph *next;
    IV set;                        /* how many types were set in it */
    AV *untyped;                   /* its nodes with no type when `listed` were set */
    IV listed;
    begun_t *begun;                /* a pass -> the types set when it last began */
    AV *nodes;                     /* (holds what wants names) */
    want_t *wants;
    SSize_t nwants;
} graph_t;
static son_map *graph_at;
static graph_t *graphs;

static graph_t *
kept_of(pTHX_ SV *graph)
{
    void **at;
    if (!SvROK(graph)) croak("not a graph");
    at = son_map_at(aTHX_ graph_at, SvRV(graph), NULL);
    if (!*at) {
        graph_t *g;
        Newxz(g, 1, graph_t);
        g->next = graphs;
        graphs  = g;
        *at     = g;
    }
    return (graph_t *)*at;
}

static void
forget(pTHX)
{
    while (graphs) {
        graph_t *g = graphs;
        graphs = g->next;
        while (g->begun) {
            begun_t *b = g->begun;
            g->begun = b->next;
            SvREFCNT_dec(b->pass);
            Safefree(b);
        }
        SvREFCNT_dec(g->untyped);
        SvREFCNT_dec(g->nodes);
        Safefree(g->wants);
        Safefree(g);
    }
    son_map_free(aTHX_ graph_at);
    graph_at = son_map_new(aTHX);
}

static void
set_type(pTHX_ graph_t *g, son_node *n, int type)
{
    SvREFCNT_dec(n->x[Node_stamp]);
    n->x[Node_stamp] = newSVsv(son_stamp_sv(aTHX_ type));
    g->set++;
}

static AV *
untyped(pTHX_ SV *graph)
{
    graph_t *g = kept_of(aTHX_ graph);
    AV *from, *left;
    SSize_t i;
    if (g->untyped && g->listed == g->set) return g->untyped;
    from = g->untyped ? g->untyped : son_graph_nodes(aTHX_ graph);
    left = newAV();
    for (i = 0; i <= AvFILLp(from); i++)
        if (type_of(aTHX_ son_node_of(AvARRAY(from)[i])) == unknown) av_push(left, SvREFCNT_inc_simple_NN(AvARRAY(from)[i]));
    SvREFCNT_dec(g->untyped);
    g->untyped = left;
    g->listed  = g->set;
    return left;
}

/* no type was set in it since this pass last began on it */
static bool
settled(pTHX_ SV *pass, SV *graph)
{
    graph_t *g = kept_of(aTHX_ graph);
    begun_t *b;
    for (b = g->begun; b; b = b->next)
        if (sv_eq(b->pass, pass)) {
            const bool same = b->at == g->set;
            b->at = g->set;
            return same;
        }
    Newx(b, 1, begun_t);
    b->next  = g->begun;
    b->pass  = newSVsv(pass);
    b->at    = g->set;
    g->begun = b;
    return FALSE;
}

/* the graphs of a hash by name, in their names' order */
static AV *
by_name(pTHX_ SV *ref)
{
    AV *names = (AV *)sv_2mortal((SV *)newAV()), *list = (AV *)sv_2mortal((SV *)newAV());
    HV *hv;
    HE *he;
    SSize_t i;
    if (!SvROK(ref) || SvTYPE(SvRV(ref)) != SVt_PVHV) croak("graphs are a hash");
    hv = (HV *)SvRV(ref);
    hv_iterinit(hv);
    while ((he = hv_iternext(hv))) av_push(names, newSVsv(hv_iterkeysv(he)));
    if (AvFILLp(names) >= 0) sortsv(AvARRAY(names), AvFILLp(names) + 1, Perl_sv_cmp);
    for (i = 0; i <= AvFILLp(names); i++) {
        he = hv_fetch_ent(hv, AvARRAY(names)[i], 0, 0);
        if (he && SvTRUE(HeVAL(he))) av_push(list, SvREFCNT_inc_simple_NN(HeVAL(he)));
    }
    return list;
}

/* --- a type from the operands' --- */

/* _derived_type, or -1 */
static int
derived(pTHX_ const son_node *n)
{
    const SSize_t count = ninputs(n);
    const facts_t *f;
    SSize_t i;
    int t, joined = -1;
    switch (n->kind) {
    case K_Constant:
        return sv_is(aTHX_ n->x[Constant_const_type], "regex") ? son_type_named(aTHX_ sv_2mortal(newSVpvs("Regex"))) : -1;
    case K_Ref: {
        static const char *const to[][2] = { { "ArrayRef", "Array" }, { "HashRef", "Hash" }, { "CodeRef", "Code" }, { "GlobRef", "Glob" } };
        const char *is;
        if ((t = type_of(aTHX_ input(n, 0))) < 0 || (t = son_type_plain(t)) == unknown) return -1;
        is = SvPV_nolen(son_type_name(aTHX_ t));
        for (i = 0; i < 4; i++)
            if (strEQ(is, to[i][0]) || strEQ(is, to[i][1])) return son_type_named(aTHX_ sv_2mortal(newSVpv(to[i][0], 0)));
        return son_type_named(aTHX_ sv_2mortal(newSVpvs("ScalarRef")));
    }
    case K_Assign:
    case K_CompoundAssign:
        t = count == 2 ? type_of(aTHX_ input(n, 1)) : -1;
        return t == unknown ? -1 : t;
    default:
        break;
    }
    /* (what does not depend on its operands was stamped when it was made) */
    if ((n->kind == K_Add || n->kind == K_Subtract || n->kind == K_Multiply || n->kind == K_Divide || n->kind == K_Modulo) && son_is_integer(aTHX_ n))
        return son_type_named(aTHX_ sv_2mortal(newSVpvs("Int")));    /* `use integer` */
    f = facts_of(aTHX_ n);
    if (!f->is_join || !count) return -1;
    for (i = 0; i < count; i++) {
        if ((t = type_of(aTHX_ input(n, i))) < 0 || (t = son_type_plain(t)) == unknown) return -1;
        joined = i ? son_stamp_join(joined, t) : t;
    }
    if (joined == unknown) return -1;
    if (n->kind == K_Negate) {
        const char *is = SvPV_nolen(son_type_name(aTHX_ joined));
        return strEQ(is, "Int") || strEQ(is, "Num") ? joined : scalar;
    }
    t = son_stamp_meet(joined, f->result);
    return t == none ? f->result : t;
}

/* _stamp_derived(\%graphs) -- stamps a node can compute from what it already
 * holds: its own attributes, or the kind of its single operand.
 * 
 * WHAT WAS WRONG. Three separate one-line answers the producer had in hand:
 * 
 *   \@a          a reference to an array is an ArrayRef -- the operand node is
 *                right there as the input, and its kind IS the answer
 *   qr/foo/      the producer wrote const_type => 'regex' into this node's OWN
 *                attributes and then stamped the node Unknown
 *   $n * 2       arithmetic over two stamped operands is decidable
 *   $a[0] = 42   an assignment yields the value it STORED, so it takes the RHS
 *                type -- the reason `$x = $y = 5` works
 * 
 * ONLY PROPAGATES. An untyped operand leaves the result untyped: arithmetic
 * widens what it is given and invents nothing. `f() * 2` where f is untyped
 * stays Unknown, and has a test saying so. */
static void
stamp_derived(pTHX_ SV *all)
{
    AV *list = by_name(aTHX_ all);
    SV *pass = sv_2mortal(newSVpvs("_stamp_derived"));
    SSize_t g, i;
    for (g = 0; g <= AvFILLp(list); g++) {
        SV *graph = AvARRAY(list)[g];
        AV *open;
        if (settled(aTHX_ pass, graph)) continue;
        open = untyped(aTHX_ graph);
        for (i = 0; i <= AvFILLp(open); i++) {
            son_node *n = son_node_of(AvARRAY(open)[i]);
            int t;
            /* (still: one pass types a node two graphs hold, and one after another in it) */
            if (son_isa(n, K_Value) && type_of(aTHX_ n) == unknown && (t = derived(aTHX_ n)) >= 0)
                set_type(aTHX_ kept_of(aTHX_ graph), n, t);
        }
    }
}

/* _stamp_merges(\%graphs) -- stamp every node that YIELDS ONE OF ITS ARMS with
 * the join of those arms.
 * 
 * ONE RULE, FOUR NODE KINDS. A Phi yields whichever arm's edge was taken. `&&`
 * and `||` yield one operand or the other; so does `//`. None of them computes a
 * new value, so in every case the result type is the join of the candidates --
 * the same question, and join is the answer to all of it.
 * Treating them separately would be four spellings of one rule.
 * 
 * WHAT WAS WRONG. The join was already being applied at TWO construction sites
 * -- _patch_loop_phi for a loop-carried slot, and the guarded-loop merge path --
 * but nowhere else, so an ordinary if/else merge reached the wire Unknown even
 * with both arms Int constants, and `$a // $b` over two Ints did too. Measured
 * over chalk's 231 corpus cases: 19 Phis and 8 logical-ops whose inputs were ALL
 * already stamped. This generalises what those two sites do rather than adding a
 * new rule.
 * 
 * THE LOGICAL OPS ARE WHY THIS RUNS TO FIXPOINT ACROSS KINDS, not just within
 * Phi: a `//` feeding a merge leaves the Phi poisoned until the `//` itself is
 * typed. Measured -- the corpus's `my $x = $a // 0; if (...) { $x = 1 }` case had
 * a correctly-poisoned Phi whose real root was an Unknown DefinedOr.
 * 
 * TO FIXPOINT, because a Phi may feed another Phi -- a merge inside a merge, an
 * elsif chain, a merge whose arm is a loop-carried value. One pass stamps the
 * innermost, the next stamps what reads it. Iterating until nothing changes is
 * what carries a type up a nested chain; a single pass leaves the outer merges
 * Unknown, which is the shape the corpus's nested-if cases have.
 * 
 * AN UNKNOWN INPUT POISONS THE RESULT, and must: join(Int, Unknown) is Unknown.
 * Taking the typed arm instead would assert a type the other path cannot
 * support. That is the same rule _patch_loop_phi's _is_narrowed guard enforces,
 * and it is why this only speaks when EVERY input is narrowed.
 * 
 * The bound is a backstop, not a schedule: the lattice has finite height and a
 * join only ever moves up it, so this converges in a couple of passes. A run
 * that hits the bound means the lattice or an input mutated under it, and
 * stopping is better than spinning. */
static void
stamp_merges(pTHX_ SV *all)
{
    AV *list = by_name(aTHX_ all);
    SV *pass = sv_2mortal(newSVpvs("_stamp_merges"));
    SSize_t g, i, k;
    int round;
    bool changed = TRUE;
    for (round = 0; changed && round < 10; round++) {
        changed = FALSE;
        for (g = 0; g <= AvFILLp(list); g++) {
            SV *graph = AvARRAY(list)[g];
            AV *open;
            if (settled(aTHX_ pass, graph)) continue;
            open = untyped(aTHX_ graph);
            for (i = 0; i <= AvFILLp(open); i++) {
                son_node *n = son_node_of(AvARRAY(open)[i]);
                SSize_t count;
                int joined = -1, t;
                if (!n || (n->kind != K_Phi && n->kind != K_And && n->kind != K_Or && n->kind != K_DefinedOr)) continue;
                if (type_of(aTHX_ n) != unknown) continue;
                count = ninputs(n);
                for (k = 0; k < count; k++) {
                    if ((t = type_of(aTHX_ input(n, k))) < 0 || t == unknown) break;
                    joined = k ? son_stamp_join(joined, t) : t;
                }
                if (k < count || joined < 0 || joined == unknown) continue;
                set_type(aTHX_ kept_of(aTHX_ graph), n, joined);
                changed = TRUE;
            }
        }
    }
}

/* --- a type from the uses --- */

static bool
sees(pTHX_ const son_node *n)
{
    if (!sees_undef[n->kind]) {
        HV *hv = get_hv("B::SoN::SEES_UNDEF", 0);
        HE *he = hv ? hv_fetch_ent(hv, son_op_name(aTHX_ n), 0, 0) : NULL;
        sees_undef[n->kind] = he && SvTRUE(HeVAL(he)) ? 1 : -1;
    }
    return sees_undef[n->kind] > 0;
}

static void
note(pTHX_ HV *set, const son_node *n)
{
    SV *symbol = n->x[LexicalAccess_symbol];
    (void)hv_store_ent(set, symbol ? symbol : sv_2mortal(newSVpvs("")), &PL_sv_yes, 0);
}

static bool
noted(pTHX_ HV *set, const son_node *n)
{
    SV *symbol = n->x[LexicalAccess_symbol];
    return hv_exists_ent(set, symbol ? symbol : sv_2mortal(newSVpvs("")), 0);
}

/* what is asked of a node by its uses, by id: RAW (taken as it is somewhere), and the type wanted + 1 */
#define RAW ((UV)1 << 16)
#define ASKED(map, n) (*(UV *)son_map_at(aTHX_ (map), (n)->id, NULL))

static bool
from_args(pTHX_ const son_node *src)
{
    SSize_t i, count;
    if (src->kind == K_ArgsSource || is_args_copy(aTHX_ src)) return TRUE;
    if (src->kind != K_Call || !sv_is(aTHX_ src->x[Call_name], "shift")) return FALSE;
    count = ninputs(src);
    for (i = 0; i < count; i++) {
        son_node *in = input(src, i);
        if (in && in->kind == K_ArgsSource) return TRUE;
    }
    return FALSE;
}

static void
infer_in(pTHX_ SV *graph)
{
    AV *open = untyped(aTHX_ graph), *nodes;
    HV *param, *raw_sym;
    son_map *asked;
    SSize_t i, k;
#define INFERABLE(n) (son_isa(n, K_Value) && ((n)->kind == K_LexicalAccess || (n)->kind == K_FieldAccess || (n)->kind == K_Parameter \
                      || ((n)->kind == K_Subscript && is_args_copy(aTHX_ (n)))))
    for (i = 0; i <= AvFILLp(open); i++)
        if (INFERABLE(son_node_of(AvARRAY(open)[i]))) break;
    if (i > AvFILLp(open)) return;

    param   = (HV *)sv_2mortal((SV *)newHV());
    raw_sym = (HV *)sv_2mortal((SV *)newHV());
    asked   = son_map_new(aTHX);
    nodes   = son_graph_nodes(aTHX_ graph);
    for (i = 0; i <= AvFILLp(nodes); i++) {
        son_node *n = son_node_of(AvARRAY(nodes)[i]), *in;
        const SSize_t last = ninputs(n) - 1;
        if (n->kind != K_Assign || last < 0 || !(in = input(n, last)) || !from_args(aTHX_ in)) continue;
        for (k = 0; k < last; k++)
            if ((in = input(n, k)) && in->kind == K_LexicalAccess) note(aTHX_ param, in);
    }
    for (i = 0; i <= AvFILLp(nodes); i++) {
        son_node *n = son_node_of(AvARRAY(nodes)[i]);
        const SSize_t count = ninputs(n);
        const facts_t *f;
        IV targets;
        if (!count) continue;
        f = facts_of(aTHX_ n);
        targets = n->kind == K_Assign ? n->x[Assign_targets] ? SvIV(n->x[Assign_targets]) : 1 : n->kind == K_VarDecl;
        for (k = 0; k < count; k++) {
            son_node *in = input(n, k);
            const int want = wanted(f, k);
            int hops = 0;
            if (!in) continue;
            if (want < 0) {
                if (k < targets || !sees(aTHX_ n)) continue;
                if (in->kind == K_LexicalAccess && in->x[Access_place] && SvTRUE(in->x[Access_place])) note(aTHX_ raw_sym, in);
                if (son_isa(in, K_Value) && !(n->kind == K_Assign && is_args_copy(aTHX_ in))) ASKED(asked, in) |= RAW;
                continue;
            }
            if (!son_isa(in, K_Value)) continue;
            while (in && in->kind == K_Coerce && hops++ < 8) in = input(in, 0);
            if (son_isa(in, K_Value)) {
                const UV was = ASKED(asked, in), had = was & (RAW - 1);
                ASKED(asked, in) = (was & RAW) | (UV)((had ? son_stamp_meet((int)had - 1, want) : want) + 1);
            }
        }
    }
    for (i = 0; i <= AvFILLp(open); i++) {
        son_node *n = son_node_of(AvARRAY(open)[i]);
        int declared = -1, want;
        UV of;
        if (!INFERABLE(n) || type_of(aTHX_ n) != unknown) continue;    /* (a node two graphs hold) */
        of = ASKED(asked, n);
        if (n->kind == K_LexicalAccess && noted(aTHX_ raw_sym, n) && noted(aTHX_ param, n)) continue;
        if ((of & RAW) && (n->kind == K_Parameter || (n->kind == K_LexicalAccess && noted(aTHX_ param, n)) || is_args_copy(aTHX_ n))) continue;
        if (n->kind == K_LexicalAccess)
            declared = sv_is(aTHX_ n->x[LexicalAccess_sigil], "@") ? array : sv_is(aTHX_ n->x[LexicalAccess_sigil], "%") ? hash : scalar;
        else if (n->kind == K_FieldAccess) declared = scalar;
        if (declared == array || declared == hash) {
            set_type(aTHX_ kept_of(aTHX_ graph), n, declared);
            continue;
        }
        want = (int)(of & (RAW - 1)) - 1;
        if (want < 0 || want == unknown) continue;
        if (declared >= 0) want = son_stamp_meet(declared, want);
        if (want != none && want != unknown) set_type(aTHX_ kept_of(aTHX_ graph), n, want);
    }
    son_map_free(aTHX_ asked);
}

/* --- as perl calls them --- */

static son_node *
node_arg(pTHX_ SV *sv)
{
    son_node *n = son_node_of(sv);
    if (!n) croak("not a node");
    return n;
}

XS(xs_set_type)
{
    dXSARGS;
    int t;
    if (items != 3) croak_xs_usage(cv, "graph, node, type");
    if (SvROK(ST(2))) t = son_stamp_type(aTHX_ ST(2));
    else if ((t = son_type_named(aTHX_ ST(2))) < 0) croak("Unknown type: %" SVf "\n", SVfARG(ST(2)));
    set_type(aTHX_ kept_of(aTHX_ ST(0)), node_arg(aTHX_ ST(1)), t);
    XSRETURN_EMPTY;
}

XS(xs_settled)
{
    dXSARGS;
    if (items != 2) croak_xs_usage(cv, "pass, graph");
    ST(0) = sv_2mortal(newSViv(settled(aTHX_ ST(0), ST(1))));
    XSRETURN(1);
}

XS(xs_untyped)
{
    dXSARGS;
    AV *open;
    SSize_t i;
    int kind = -1;
    if (items < 1 || items > 2) croak_xs_usage(cv, "graph, kind = undef");
    if (items == 2 && SvOK(ST(1)) && (kind = son_kind_of(aTHX_ ST(1))) < 0) croak("no node is a %" SVf, SVfARG(ST(1)));
    open = untyped(aTHX_ ST(0));
    SP -= items;
    for (i = 0; i <= AvFILLp(open); i++)
        if (kind < 0 || son_isa(son_node_of(AvARRAY(open)[i]), (son_kind)kind)) XPUSHs(sv_mortalcopy(AvARRAY(open)[i]));
    PUTBACK;
}

/* the passes over every graph */
enum { FORGET, COUNT, MERGES, DERIVED, BACKWARD };
XS(xs_every)
{
    dXSARGS;
    dXSI32;
    AV *list;
    SSize_t g, i;
    IV n = 0;
    if (items != (ix == FORGET ? 0 : 1)) croak("the graphs are asked of, by name");
    switch (ix) {
    case FORGET:   forget(aTHX); break;
    case MERGES:   stamp_merges(aTHX_ ST(0)); break;
    case DERIVED:  stamp_derived(aTHX_ ST(0)); break;
    case BACKWARD:
        list = by_name(aTHX_ ST(0));
        for (g = 0; g <= AvFILLp(list); g++) infer_in(aTHX_ AvARRAY(list)[g]);
        break;
    case COUNT:
        list = by_name(aTHX_ ST(0));
        for (g = 0; g <= AvFILLp(list); g++) {
            AV *open = untyped(aTHX_ AvARRAY(list)[g]);
            /* (one that another graph holds too may have its type from there) */
            for (i = 0; i <= AvFILLp(open); i++) {
                const son_node *v = son_node_of(AvARRAY(open)[i]);
                n += son_isa(v, K_Value) && type_of(aTHX_ v) == unknown;
            }
        }
        ST(0) = sv_2mortal(newSViv(n));
        XSRETURN(1);
    }
    XSRETURN_EMPTY;
}

XS(xs_derived_type)
{
    dXSARGS;
    int t;
    const son_node *n;
    if (items != 1) croak_xs_usage(cv, "node");
    n = node_arg(aTHX_ ST(0));
    t = derived(aTHX_ n);
    ST(0) = t < 0 ? &PL_sv_undef : sv_mortalcopy(n->kind == K_Assign || n->kind == K_CompoundAssign ? son_stamp_sv(aTHX_ t) : son_type_name(aTHX_ t));
    XSRETURN(1);
}

XS(xs_coercion_sites)
{
    dXSARGS;
    graph_t *g;
    SSize_t i, k, w;
    if (items != 1) croak_xs_usage(cv, "graph");
    g = kept_of(aTHX_ ST(0));
    if (!g->nodes) {    /* (which operands a type is wanted of: the same until an edge changes) */
        SSize_t cap = 64;
        g->nodes = son_graph_nodes(aTHX_ ST(0));
        SvREFCNT_inc_simple_void_NN(g->nodes);
        Newx(g->wants, cap, want_t);
        for (i = 0; i <= AvFILLp(g->nodes); i++) {
            son_node *n = son_node_of(AvARRAY(g->nodes)[i]);
            const SSize_t count = son_ninputs(n);
            const facts_t *f = count ? facts_of(aTHX_ n) : NULL;
            for (k = 0; k < count; k++) {
                const int want = wanted(f, k);
                /* (a Print's handle is where it prints, not what) */
                if (want < 0 || (!k && n->kind == K_Print && n->x[Print_has_filehandle] && SvTRUE(n->x[Print_has_filehandle]))) continue;
                if (g->nwants == cap) {
                    cap *= 2;    /* (Renew asks its size more than once) */
                    Renew(g->wants, cap, want_t);
                }
                g->wants[g->nwants].node = n;
                g->wants[g->nwants].i    = k;
                g->wants[g->nwants++].want = want;
            }
        }
    }
    SPAGAIN;    /* (the library was asked: the stack may have moved) */
    SP -= items;
    for (w = 0; w < g->nwants; w++) {
        const want_t *at = &g->wants[w];
        son_node *in = son_input(at->node, at->i);
        AV *site;
        int from;
        /* (a field at no memory version is a place, stored through) */
        if (!son_isa(in, K_Value) || in->kind == K_Coerce || (in->kind == K_FieldAccess && !in->mem_in) || (from = type_of(aTHX_ in)) < 0) continue;
        from = son_type_plain(from);
        if (from == unknown || son_stamp_meet(from, at->want) == from) continue;
        site = newAV();
        av_push(site, son_node_handle(aTHX_ at->node));
        av_push(site, newSViv(at->i));
        av_push(site, newSVsv(son_type_name(aTHX_ from)));
        av_push(site, newSVsv(son_type_name(aTHX_ at->want)));
        XPUSHs(sv_2mortal(newRV_noinc((SV *)site)));
    }
    PUTBACK;
}

static void
pass(pTHX_ const char *name, I32 which)
{
    CV *cv = newXS(name, xs_every, __FILE__);
    XSANY.any_i32 = which;
}

/* _infer_backward: _infer_backward(\%graphs) -- type a value from what its USES require.
 * 
 * WHAT WAS MISSING. Every other pass runs FORWARD: operands to result, refusing
 * when an operand is Unknown. That leaves a value with NO forward seed untyped
 * forever -- a sub parameter, a `:param` field. Nothing flows in, so nothing
 * forward can decide it.
 * 
 * But a use site CONSTRAINS its operands. `$x + 1` puts `$x` in numeric context,
 * so `$x` is Num -- from the BODY ALONE, with no callsite. That is the
 * information the producer was holding and never asked for.
 * 
 * THE MEET IS THE OPERATION. A value carries what its declaration gives it (a
 * scalar slot is `Scalar`) and its uses impose a requirement; the type is
 * meet(declared, required). meet(Scalar, Num) = Num. This is the first caller of
 * meet in the codebase -- forward passes join, this one meets.
 * 
 * `Num` AND NOT `Int`, even though the corpus calls `add1(5)`. `add1(0.5)` is
 * legal and nothing in the body excludes it, so Int would be unsound. Narrowing
 * to Int needs the CALLSITE, which is a separate pass over a different edge.
 * 
 * ONLY VALUES WITH NO FORWARD ANSWER. A node the forward passes already typed
 * keeps that type -- this fills gaps, it does not overrule. And a value no
 * constraining op consumes stays Unknown: the pass reads requirements, it does
 * not invent them.
 * 
 * ONE SWEEP: a requirement is read off the graph's edges and the ops' signatures,
 * never off a stamp, so nothing typed since makes a new one. */

/* _count_unknown_stamps: _count_unknown_stamps(\%graphs) -- how many Value nodes are still untyped.
 * 
 * The fixpoint's progress measure. Every pass only ever REPLACES an `Unknown`
 * with a narrower type, so this count falls monotonically and reaching a
 * steady state means no pass can make further progress. */

void
son_types_boot(pTHX)
{
#define TYPE(v, name) v = son_type_named(aTHX_ sv_2mortal(newSVpvs(name)))
    TYPE(unknown, "Unknown");
    TYPE(none,    "None");
    TYPE(scalar,  "Scalar");
    TYPE(array,   "Array");
    TYPE(hash,    "Hash");
#undef TYPE
    of_builtin = newHV();
    graph_at   = son_map_new(aTHX);
    args_copy  = gv_fetchpvs("SoN::FromOptree::ARGS_COPY", GV_ADDMULTI, SVt_PVHV);
    newXS("SoN::XS::B::SoN::_set_type", xs_set_type, __FILE__);
    newXS("SoN::XS::B::SoN::_settled", xs_settled, __FILE__);
    newXS("SoN::XS::B::SoN::_untyped", xs_untyped, __FILE__);
    newXS("SoN::XS::B::SoN::_derived_type", xs_derived_type, __FILE__);
    newXS("SoN::XS::B::SoN::_coercion_sites", xs_coercion_sites, __FILE__);
    pass(aTHX_ "SoN::XS::B::SoN::_forget_types", FORGET);
    pass(aTHX_ "SoN::XS::B::SoN::_count_unknown_stamps", COUNT);
    pass(aTHX_ "SoN::XS::B::SoN::_stamp_merges", MERGES);
    pass(aTHX_ "SoN::XS::B::SoN::_stamp_derived", DERIVED);
    pass(aTHX_ "SoN::XS::B::SoN::_infer_backward", BACKWARD);
}
