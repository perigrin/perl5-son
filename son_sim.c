/* ABOUTME: SoN::FromOptree::StackSim in C: perl's stack of nodes, its marks, and what each variable
 * ABOUTME: holds, where the walk stands. The Perl class says why each rule is there. */
#include "son.h"

enum { CONTROL, MEMORY, LAST_MATCH, CAPTURE_MERGE, NHELD };

typedef struct {
    AV *stack;
    SSize_t *marks, nmarks, cap;
    HV *scope;                      /* targ, or a package variable's name -> its value */
    HV *defined;                    /* targ -> how many times it was defined here */
    SV *held[NHELD];
} sim_t;

static GV *on_define, *one_sided;

static int
sim_free(pTHX_ SV *sv, MAGIC *mg)
{
    sim_t *s = (sim_t *)mg->mg_ptr;
    int i;
    PERL_UNUSED_ARG(sv);
    SvREFCNT_dec(s->stack);
    SvREFCNT_dec(s->scope);
    SvREFCNT_dec(s->defined);
    for (i = 0; i < NHELD; i++) SvREFCNT_dec(s->held[i]);
    Safefree(s->marks);
    Safefree(s);
    return 0;
}

static const MGVTBL sim_vtbl = { NULL, NULL, NULL, NULL, sim_free };

static SV *
sim_new(pTHX_ SV *control, SV *memory, sim_t **made)
{
    sim_t *s;
    SV *self;
    Newxz(s, 1, sim_t);
    self = son_new_object(aTHX_ "SoN::FromOptree::StackSim", &sim_vtbl, s);
    s->stack   = newAV();
    s->scope   = newHV();
    s->defined = newHV();
    s->held[CONTROL]       = newSVsv(control);
    s->held[MEMORY]        = newSVsv(memory);
    s->held[LAST_MATCH]    = newSV(0);
    s->held[CAPTURE_MERGE] = newSV(0);
    *made = s;
    return self;
}

#define SIM(sv) ((sim_t *)son_object_of(aTHX_ (sv), &sim_vtbl, "stack simulator"))
#define DEPTH(s) (AvFILLp((s)->stack) + 1)

static void
push_mark(pTHX_ sim_t *s, SSize_t at)
{
    if (s->nmarks == s->cap) {
        s->cap = s->cap ? s->cap * 2 : 8;
        Renew(s->marks, s->cap, SSize_t);
    }
    s->marks[s->nmarks++] = at;
}

static void
bind_value(pTHX_ sim_t *s, SV *targ, SV *node)
{
    sv_setsv(HeVAL(hv_fetch_ent(s->scope, targ, 1, 0)), node);
}

/* --- for the step --- */

void son_sim_push(pTHX_ SV *sim, SV *node) { av_push(SIM(sim)->stack, newSVsv(node)); }
SSize_t son_sim_depth(pTHX_ SV *sim) { return DEPTH(SIM(sim)); }
SV *son_sim_memory(pTHX_ SV *sim) { return SIM(sim)->held[MEMORY]; }

void
son_sim_mark(pTHX_ SV *sim)
{
    sim_t *s = SIM(sim);
    push_mark(aTHX_ s, DEPTH(s));
}

SV *
son_sim_lookup(pTHX_ SV *sim, SV *targ)
{
    HE *he = hv_fetch_ent(SIM(sim)->scope, targ, 0, 0);
    return he ? HeVAL(he) : NULL;
}

/* bind it and count it; what waits on the variable (ON_DEFINE) is told */
void
son_sim_define(pTHX_ SV *sim, SV *targ, SV *node)
{
    sim_t *s  = SIM(sim);
    SV *count = HeVAL(hv_fetch_ent(s->defined, targ, 1, 0));
    HE *told  = GvHV(on_define) && HvUSEDKEYS(GvHV(on_define)) ? hv_fetch_ent(GvHV(on_define), targ, 0, 0) : NULL;
    SV *old   = NULL;
    sv_setiv(count, SvOK(count) ? SvIVX(count) + 1 : 1);
    if (told && SvTRUE(HeVAL(told))) {
        HE *had = hv_fetch_ent(s->scope, targ, 0, 0);
        old = had ? sv_mortalcopy(HeVAL(had)) : &PL_sv_undef;
    }
    bind_value(aTHX_ s, targ, node);
    if (old) {
        dSP;
        PUSHMARK(SP);
        EXTEND(SP, 3);
        PUSHs(sim);
        PUSHs(node);
        PUSHs(old);
        PUTBACK;
        call_sv(HeVAL(told), G_VOID | G_DISCARD);
    }
}

/* a copy that lists its keys as perl's { %scope } does (newHVhv keeps the buckets instead) */

static HV *
copy_scope(pTHX_ sim_t *s)
{
    HV *copy = newHV();
    HE *he;
    hv_iterinit(s->scope);
    while ((he = hv_iternext(s->scope))) (void)hv_store_ent(copy, hv_iterkeysv(he), newSVsv(HeVAL(he)), 0);
    return copy;
}

/* --- the arm of a branch a control node stands in --- */

/* Merge two states at a convergence point, creating Phi nodes. $owner,
 * when given, is the If/Loop node this Region merges the arms of;
 * set_region wires BOTH the forward pointer (owner.region -> this
 * Region, read by the backend's merge-Phi placement) and the back-
 * pointer (Region.head -> owner, read by the control-chain walk) at
 * produce time, so the loader never has to re-derive them from the
 * control_in chain.
 * Walk a control node back to the Proj its arm hangs off, or undef.
 * 
 * The Region input records what ran LAST on an arm (the control-chain
 * link); this recovers what the arm STARTED from (its identity). Doing it
 * once here, at construction, replaces a search in every consumer.
 * 
 * Bounded by a seen-set: an arm's control chain is acyclic, but a loop
 * back-edge elsewhere in the graph must not turn a shape this cannot
 * classify into a hang -- the failure mode that made an earlier
 * producer-side descent recurse forever on `perl -MO=SoN -e 'sub foo {42}'`.
 * 
 * Exposed as SoN::FromOptree::StackSim::arm_proj so FromOptree's
 * single-exit merge can use the SAME walk rather than keeping its own copy.
 * It had one inline (a hand-written "while not Proj, follow control_in"),
 * which is the fourth place this search had been written. */
static son_node *
arm_proj(pTHX_ son_node *n)
{
    const U32 walk = son_new_walk();
    while (n) {
        if (n->id->in == walk) return NULL;
        n->id->in = walk;
        if (n->kind == K_Proj) return n;
        if (n->kind == K_Region) {
            SV *head = n->x[Region_head];
            if (!head && son_ninputs(n) == 1) {
                n = son_input(n, 0);
                continue;
            }
            n = head ? son_node_of(head) : NULL;
            if (!n) return NULL;
        }
        n = son_control_in(n);
    }
    return NULL;
}

/* of owner, when one it is in is */
/* The arm Proj of $owner itself. An arm can hold a NESTED If with no
 * Region -- its other arm left by `return` or `last` -- and the first
 * Proj up the chain is then the inner If's: `if (C) { return if D; pop
 * @o }` paired the outer join's Phi with the inner arm, and the copy
 * into it was emitted before the pop it reads. Step up through such an
 * If to the one being merged; with no owner, or none reached, the
 * nearest Proj as before. */
static son_node *
owner_arm_proj(pTHX_ son_node *n, son_node *owner)
{
    son_node *proj = arm_proj(aTHX_ n), *p = proj;
    const U32 walk = son_new_walk();
    if (!owner) return proj;
    while (p && p->id->out != walk) {
        son_node *of = son_input(p, 0);
        p->id->out = walk;
        if (!of || of == owner) return p;
        p = arm_proj(aTHX_ son_control_in(of));
    }
    return proj;
}

/* --- the type of a join --- */

/* '@' or '%' for a value that is an array or a hash, or 0 */
static char
aggregate(pTHX_ son_node *n, son_map *seen)
{
    void **met;
    SV *sigil;
    int i, from, to;
    if (!n || *(met = son_map_at(aTHX_ seen, n, NULL))) return 0;
    *met = n;
    if (n->kind == K_LexicalAccess && (sigil = n->x[LexicalAccess_sigil]) && SvOK(sigil)) {
        const char *is = SvPV_nolen(sigil);
        if ((*is == '@' || *is == '%') && !is[1]) return *is;
    }
    if (n->x[Node_stamp] && SvOK(n->x[Node_stamp])) {
        const char *type = SvPV_nolen(son_type_name(aTHX_ son_stamp_type(aTHX_ n->x[Node_stamp])));
        if (strNE(type, "Unknown")) return strEQ(type, "Array") ? '@' : strEQ(type, "Hash") ? '%' : 0;
    }
    if      (n->kind == K_Phi)         from = 0, to = son_ninputs(n);
    else if (n->kind == K_TernaryExpr) from = 1, to = 3;
    else return 0;
    for (i = from; i < to; i++) {
        const char is = aggregate(aTHX_ son_input(n, i), seen);
        if (is) return is;
    }
    return 0;
}

static char
aggregate_of(pTHX_ son_node *n)
{
    son_map *seen = son_map_new(aTHX);
    const char is = aggregate(aTHX_ n, seen);
    son_map_free(aTHX_ seen);
    return is;
}

/* the stamp of a join of the two, or NULL for none to give */
/* A MERGE YIELDS THE JOIN OF ITS ARMS, when both arms say something. A
 * merge Phi built here was left Unknown until B::SoN's post-pass, but a
 * loop that carries it reads it DURING the walk: _patch_loop_phi refuses an
 * unstamped back-edge. Measured on perl's comp/require.t, where `$i++`
 * (an Increment, stamped Scalar) under `print "not " unless ...` merged to
 * 
 *     Phi/Unknown(Increment/Scalar, Increment/Scalar)
 * 
 * and the loop refused. An Unknown arm leaves the Phi Unknown -- that
 * poisoning is honest and the loop handler's own rule. The `next if` path
 * in _walk_loop_body already stamped its merges this way; this is the same
 * rule at the one place every merge Phi is built. */
static SV *
joined_stamp(pTHX_ SV *x, SV *y)
{
    son_node *l = son_node_of(x), *r = son_node_of(y);
    const char is = aggregate_of(aTHX_ l);
    int lt, rt, unknown;
    if (is && is == aggregate_of(aTHX_ r))
        return son_stamp_sv(aTHX_ son_type_named(aTHX_ sv_2mortal(newSVpv(is == '@' ? "Array" : "Hash", 0))));
    if (!l || !r) croak("Can't call method \"can\" on an undefined value");
    if (!l->x[Node_stamp] || !r->x[Node_stamp]) return NULL;
    lt = son_stamp_type(aTHX_ l->x[Node_stamp]);
    rt = son_stamp_type(aTHX_ r->x[Node_stamp]);
    unknown = son_type_named(aTHX_ sv_2mortal(newSVpv("Unknown", 0)));
    return lt == unknown || rt == unknown ? NULL : son_stamp_sv(aTHX_ son_stamp_join(lt, rt));
}

/* --- two paths meeting --- */

static bool
same_value(pTHX_ SV *x, SV *y)
{
    son_node *l = son_node_of(x), *r = son_node_of(y);
    return l && r ? son_resolved(l) == son_resolved(r) : !l && !r;
}

typedef struct { SV *factory, *region, *preds; } join_t;

static void
arg(pTHX_ son_args *a, const char *name, SV *v)
{
    son_arg_set(a, sv_2mortal(newSVpv(name, 0)), v);
}

static SV *
pair(pTHX_ SV *x, SV *y)
{
    AV *av = newAV();
    av_push(av, newSVsv(x));
    av_push(av, newSVsv(y));
    return sv_2mortal(newRV_noinc((SV *)av));
}

static SV *
join_phi(pTHX_ const join_t *j, SV *mine, SV *theirs, SV *stamp, bool memory)
{
    SV *k[SON_MAX_ARGS], *v[SON_MAX_ARGS];
    son_args a = { k, v, 0 };
    arg(aTHX_ &a, "inputs", pair(aTHX_ mine, theirs));
    arg(aTHX_ &a, "region", j->region);
    if (j->preds) {
        AV *of = (AV *)SvRV(j->preds);
        arg(aTHX_ &a, "predecessors", pair(aTHX_ AvARRAY(of)[0], AvARRAY(of)[1]));
    }
    if (stamp)  arg(aTHX_ &a, "stamp", stamp);
    if (memory) arg(aTHX_ &a, "memory", sv_2mortal(newSViv(1)));
    return son_node_sv(aTHX_ son_factory_make(aTHX_ j->factory, "Phi", &a));
}

/* a hash's keys, sorted (mortal) */
static AV *
sorted_keys(pTHX_ HV *hv)
{
    AV *keys = (AV *)sv_2mortal((SV *)newAV());
    HE *he;
    hv_iterinit(hv);
    while ((he = hv_iternext(hv))) av_push(keys, newSVsv(hv_iterkeysv(he)));
    sortsv(AvARRAY(keys), av_count(keys), Perl_sv_cmp);
    return keys;
}

/* what the walk's rule gives into for each variable only the other path binds */
static void
fill_one_sided(pTHX_ SV *factory, HV *into, HV *from)
{
    AV *keys = sorted_keys(aTHX_ from);
    SSize_t i;
    for (i = 0; i < av_count(keys); i++) {
        SV *targ = AvARRAY(keys)[i], *v;
        dSP;
        if (hv_exists_ent(into, targ, 0)) continue;
        ENTER;
        SAVETMPS;
        PUSHMARK(SP);
        EXTEND(SP, 3);
        PUSHs(factory);
        PUSHs(targ);
        PUSHs(HeVAL(hv_fetch_ent(from, targ, 0, 0)));
        PUTBACK;
        call_sv(GvSV(one_sided), G_SCALAR);
        SPAGAIN;
        v = POPs;
        PUTBACK;
        if (SvOK(v)) (void)hv_store_ent(into, targ, newSVsv(v), 0);
        FREETMPS;
        LEAVE;
    }
}

static SV *
merge(pTHX_ sim_t *s, sim_t *o, SV *factory, SV *owner)
{
    join_t j = { factory, NULL, NULL };
    son_node *of = SvOK(owner) ? son_node_of(owner) : NULL, *mine, *theirs;
    HV *others = (HV *)sv_2mortal((SV *)copy_scope(aTHX_ o));
    AV *keys;
    SSize_t i;
    {
        SV *k[SON_MAX_ARGS], *v[SON_MAX_ARGS];
        son_args a = { k, v, 0 };
        arg(aTHX_ &a, "inputs", pair(aTHX_ s->held[CONTROL], o->held[CONTROL]));
        j.region = son_node_sv(aTHX_ son_factory_make_cfg(aTHX_ factory, "Region", &a));
    }
    if (SvOK(owner)) {
        dSP;
        PUSHMARK(SP);
        XPUSHs(owner);
        XPUSHs(j.region);
        PUTBACK;
        call_method("set_region", G_VOID | G_DISCARD);
    }
    mine   = owner_arm_proj(aTHX_ son_node_of(s->held[CONTROL]), of);
    theirs = owner_arm_proj(aTHX_ son_node_of(o->held[CONTROL]), of);
    if (mine && theirs) j.preds = pair(aTHX_ son_node_sv(aTHX_ mine), son_node_sv(aTHX_ theirs));

    if (GvSV(one_sided) && SvTRUE(GvSV(one_sided))) {
        fill_one_sided(aTHX_ factory, others, s->scope);
        fill_one_sided(aTHX_ factory, s->scope, others);
    }
    keys = sorted_keys(aTHX_ s->scope);
    for (i = 0; i < av_count(keys); i++) {
        SV *l = HeVAL(hv_fetch_ent(s->scope, AvARRAY(keys)[i], 0, 0));
        HE *r = hv_fetch_ent(others, AvARRAY(keys)[i], 0, 0);
        if (r && !same_value(aTHX_ l, HeVAL(r)))
            sv_setsv(l, join_phi(aTHX_ &j, l, HeVAL(r), joined_stamp(aTHX_ l, HeVAL(r)), FALSE));
    }
    if (DEPTH(s) && DEPTH(o)) {
        SV *r = sv_2mortal(av_pop(o->stack)), *l = AvARRAY(s->stack)[DEPTH(s) - 1];
        if (!same_value(aTHX_ l, r)) sv_setsv(l, join_phi(aTHX_ &j, l, r, NULL, FALSE));
    }
    if (SvOK(s->held[MEMORY]) && SvOK(o->held[MEMORY]) && !same_value(aTHX_ s->held[MEMORY], o->held[MEMORY]))
        sv_setsv(s->held[MEMORY], join_phi(aTHX_ &j, s->held[MEMORY], o->held[MEMORY], NULL, TRUE));
    sv_setsv(s->held[CONTROL], j.region);
    return j.region;
}

/* --- as perl calls them --- */

XS(xs_sim_new)
{
    dXSARGS;
    SV *control = NULL, *memory = &PL_sv_undef;
    sim_t *s;
    int i;
    for (i = 1; i < items; i += 2) {
        const char *name = SvPV_nolen(ST(i));
        SV *v = i + 1 < items ? ST(i + 1) : &PL_sv_undef;
        if      (strEQ(name, "control")) control = v;
        else if (strEQ(name, "memory"))  memory  = v;
        else croak("Unrecognized parameters for \"SoN::FromOptree::StackSim\" constructor: %s", name);
    }
    if (!control) croak("Required parameter 'control' is missing for \"SoN::FromOptree::StackSim\" constructor");
    ST(0) = sim_new(aTHX_ control, memory, &s);
    XSRETURN(1);
}

/* snapshot: Create a snapshot for branching. Copies the stack values, mark POSITIONS
 * (verbatim -- push_mark would re-record them at the copy's final depth and
 * collapse them all to the top), scope bindings, and last-match reference. */

/* mark_depth: The stack position of the innermost mark, or 0 when there is none.
 * 
 * READ-ONLY, unlike pop_to_mark: a handler that wants the values ABOVE the
 * current mark without claiming the mark itself needs this. Consuming a
 * mark that belongs to an enclosing construct leaves a later handler with
 * none, which surfaces as "No mark on mark stack" -- an internal error
 * rather than an honest GAP. */

enum { POP_NODE, PEEK_NODE, POP_TO_MARK, PUSH_MARK, HAS_MARK, MARK_DEPTH, STACK_DEPTH, SCOPE_BINDINGS, DEFINED_TOTAL, SNAPSHOT };

/* asked with nothing more */
XS(xs_sim_ask)
{
    dXSARGS;
    dXSI32;
    sim_t *s;
    SV *v = NULL;
    SSize_t i;
    if (items != 1) croak_xs_usage(cv, "sim");
    s = SIM(ST(0));
    switch (ix) {
    case POP_NODE:
        if (!DEPTH(s)) croak("Stack underflow");
        v = sv_2mortal(av_pop(s->stack));
        break;
    case PEEK_NODE:
        v = DEPTH(s) ? sv_mortalcopy(AvARRAY(s->stack)[DEPTH(s) - 1]) : sv_newmortal();
        break;
    case POP_TO_MARK: {
        AV *args;
        SSize_t from, n;
        if (!s->nmarks) croak("No mark on mark stack");
        from = s->marks[--s->nmarks];
        n    = DEPTH(s) > from ? DEPTH(s) - from : 0;
        args = newAV();
        if (n) {
            av_extend(args, n - 1);
            for (i = n - 1; i >= 0; i--) AvARRAY(args)[i] = av_pop(s->stack);
            AvFILLp(args) = n - 1;
        }
        v = sv_2mortal(newRV_noinc((SV *)args));
        break;
    }
    case PUSH_MARK:
        push_mark(aTHX_ s, DEPTH(s));
        XSRETURN_IV(s->nmarks);
    case HAS_MARK:    XSRETURN_IV(s->nmarks);
    case MARK_DEPTH:  XSRETURN_IV(s->nmarks ? s->marks[s->nmarks - 1] : 0);
    case STACK_DEPTH: XSRETURN_IV(DEPTH(s));
    case SCOPE_BINDINGS:
        v = sv_2mortal(newRV_noinc((SV *)copy_scope(aTHX_ s)));
        break;
    case DEFINED_TOTAL: {
        IV n = 0;
        HE *he;
        hv_iterinit(s->defined);
        while ((he = hv_iternext(s->defined))) n += SvIVX(HeVAL(he));
        XSRETURN_IV(n);
    }
    case SNAPSHOT: {
        sim_t *c;
        v = sim_new(aTHX_ s->held[CONTROL], s->held[MEMORY], &c);
        for (i = 0; i < DEPTH(s); i++) av_push(c->stack, newSVsv(AvARRAY(s->stack)[i]));
        for (i = 0; i < s->nmarks; i++) push_mark(aTHX_ c, s->marks[i]);
        SvREFCNT_dec(c->scope);
        c->scope = copy_scope(aTHX_ s);
        sv_setsv(c->held[LAST_MATCH], s->held[LAST_MATCH]);
        sv_setsv(c->held[CAPTURE_MERGE], s->held[CAPTURE_MERGE]);
        break;
    }
    }
    ST(0) = v;
    XSRETURN(1);
}

XS(xs_sim_held)
{
    dXSARGS;
    dXSI32;
    if (items != 1) croak_xs_usage(cv, "sim");
    ST(0) = sv_mortalcopy(SIM(ST(0))->held[ix]);
    XSRETURN(1);
}

XS(xs_sim_set_held)
{
    dXSARGS;
    dXSI32;
    if (items != 2) croak_xs_usage(cv, "sim, node");
    sv_setsv(SIM(ST(0))->held[ix], ST(1));
    ST(0) = ST(1);
    XSRETURN(1);
}

enum { PUSH_NODE, NODE_AT, RESTORE_MARKS, LOOKUP, DEFINED_COUNT };

XS(xs_sim_one)
{
    dXSARGS;
    dXSI32;
    sim_t *s;
    SV **at, *v = sv_newmortal();
    HE *he;
    if (items != 2) croak_xs_usage(cv, "sim, what");
    s = SIM(ST(0));
    switch (ix) {
    case PUSH_NODE:
        av_push(s->stack, newSVsv(ST(1)));
        XSRETURN_IV(DEPTH(s));
    case NODE_AT:
        if ((at = av_fetch(s->stack, SvIV(ST(1)), 0))) v = sv_mortalcopy(*at);
        break;
    case RESTORE_MARKS: {
        AV *to;
        SSize_t i;
        if (!SvROK(ST(1)) || SvTYPE(SvRV(ST(1))) != SVt_PVAV) croak("restore_marks: not a list of places");
        to = (AV *)SvRV(ST(1));
        s->nmarks = 0;
        for (i = 0; i < av_count(to); i++) push_mark(aTHX_ s, SvIV(AvARRAY(to)[i]));
        XSRETURN_IV(s->nmarks);
    }
    case LOOKUP:
        if ((he = hv_fetch_ent(s->scope, ST(1), 0, 0))) v = sv_mortalcopy(HeVAL(he));
        break;
    case DEFINED_COUNT:
        he = hv_fetch_ent(s->defined, ST(1), 0, 0);
        XSRETURN_IV(he ? SvIVX(HeVAL(he)) : 0);
    }
    ST(0) = v;
    XSRETURN(1);
}

enum { REPLACE_AT, BIND, DEFINE };

XS(xs_sim_put)
{
    dXSARGS;
    dXSI32;
    sim_t *s;
    if (items != 3) croak_xs_usage(cv, "sim, where, node");
    s = SIM(ST(0));
    if (ix == REPLACE_AT) {
        SV **at = av_fetch(s->stack, SvIV(ST(1)), 1);
        if (!at) croak("Modification of non-creatable array value attempted, subscript %" IVdf, SvIV(ST(1)));
        sv_setsv(*at, ST(2));
    }
    else if (ix == BIND) bind_value(aTHX_ s, ST(1), ST(2));
    else {
        son_sim_define(aTHX_ ST(0), ST(1), ST(2));
        XSRETURN_EMPTY;
    }
    ST(0) = ST(2);
    XSRETURN(1);
}

XS(xs_sim_merge)
{
    dXSARGS;
    SV *region;
    if (items < 3 || items > 4) croak_xs_usage(cv, "sim, other, factory, owner = undef");
    region = merge(aTHX_ SIM(ST(0)), SIM(ST(1)), ST(2), items > 3 ? ST(3) : &PL_sv_undef);
    ST(0) = region;
    XSRETURN(1);
}

XS(xs_sim_arm_proj)
{
    dXSARGS;
    if (items != 1) croak_xs_usage(cv, "node");
    ST(0) = son_node_sv(aTHX_ arm_proj(aTHX_ son_node_of(ST(0))));
    XSRETURN(1);
}

XS(xs_sim_joined_stamp)
{
    dXSARGS;
    SV *stamp;
    if (items != 2) croak_xs_usage(cv, "x, y");
    if (!(stamp = joined_stamp(aTHX_ ST(0), ST(1)))) XSRETURN_EMPTY;
    ST(0) = newSVpvs_flags("stamp", SVs_TEMP);
    ST(1) = stamp;
    XSRETURN(2);
}

static void
method(pTHX_ const char *name, XSUBADDR_t body, I32 which)
{
    CV *cv = newXS(Perl_form(aTHX_ "SoN::XS::SoN::FromOptree::StackSim::%s", name), body, __FILE__);
    XSANY.any_i32 = which;
}

void
son_sim_boot(pTHX)
{
    on_define = gv_fetchpvs("SoN::FromOptree::StackSim::ON_DEFINE", GV_ADDMULTI, SVt_PVHV);
    one_sided = gv_fetchpvs("SoN::FromOptree::StackSim::ONE_SIDED", GV_ADDMULTI, SVt_PV);
    method(aTHX_ "new", xs_sim_new, 0);
    method(aTHX_ "pop_node", xs_sim_ask, POP_NODE);
    method(aTHX_ "peek_node", xs_sim_ask, PEEK_NODE);
    method(aTHX_ "pop_to_mark", xs_sim_ask, POP_TO_MARK);
    method(aTHX_ "push_mark", xs_sim_ask, PUSH_MARK);
    method(aTHX_ "has_mark", xs_sim_ask, HAS_MARK);
    method(aTHX_ "mark_depth", xs_sim_ask, MARK_DEPTH);
    method(aTHX_ "stack_depth", xs_sim_ask, STACK_DEPTH);
    method(aTHX_ "scope_bindings", xs_sim_ask, SCOPE_BINDINGS);
    method(aTHX_ "defined_total", xs_sim_ask, DEFINED_TOTAL);
    method(aTHX_ "snapshot", xs_sim_ask, SNAPSHOT);
    method(aTHX_ "control", xs_sim_held, CONTROL);
    method(aTHX_ "memory", xs_sim_held, MEMORY);
    method(aTHX_ "last_match", xs_sim_held, LAST_MATCH);
    method(aTHX_ "capture_merge", xs_sim_held, CAPTURE_MERGE);
    method(aTHX_ "set_control", xs_sim_set_held, CONTROL);
    method(aTHX_ "set_memory", xs_sim_set_held, MEMORY);
    method(aTHX_ "set_last_match", xs_sim_set_held, LAST_MATCH);
    method(aTHX_ "set_capture_merge", xs_sim_set_held, CAPTURE_MERGE);
    method(aTHX_ "push_node", xs_sim_one, PUSH_NODE);
    method(aTHX_ "node_at", xs_sim_one, NODE_AT);
    method(aTHX_ "restore_marks", xs_sim_one, RESTORE_MARKS);
    method(aTHX_ "lookup", xs_sim_one, LOOKUP);
    method(aTHX_ "defined_count", xs_sim_one, DEFINED_COUNT);
    method(aTHX_ "replace_at", xs_sim_put, REPLACE_AT);
    method(aTHX_ "bind", xs_sim_put, BIND);
    method(aTHX_ "define", xs_sim_put, DEFINE);
    method(aTHX_ "merge", xs_sim_merge, 0);
    method(aTHX_ "arm_proj", xs_sim_arm_proj, 0);
    method(aTHX_ "_joined_stamp", xs_sim_joined_stamp, 0);
}
