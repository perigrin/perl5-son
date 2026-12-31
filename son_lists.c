/* ABOUTME: SoN::FromOptree's list rules in C: perl hands a list's items on as SVs, read when the
 * ABOUTME: list is used; what a later item or the callee may store by then is refused by name. */

/* _readonly_off_the_wire($op) -> true for an op that may push perl's
 * read-only yes, no or undef (EffectTable) as a value the wire does not
 * mark read-only: a bare `undef` is a Constant, which chalk keeps read-only */
#include "son.h"

#define IS_ONE       SON_ONE_OF
#define WANT(o)      ((o)->op_flags & OPf_WANT)
#define KIDLESS(o)   (SON_IS(o, OP_NULL) && !SON_HAS_KIDS(o))
#define IS_LIST(o)   (SON_IS(o, OP_LIST) || (SON_IS(o, OP_NULL) && (o)->op_targ == OP_LIST))
#define IS_BRANCH(o) IS_ONE(o, OP_AND, OP_OR, OP_DOR)
#define IS_PREINC(o) IS_ONE(o, OP_PREINC, OP_PREDEC, OP_I_PREINC, OP_I_PREDEC)
#define IS_ELEM(o)   IS_ONE(o, OP_AELEM, OP_HELEM, OP_MULTIDEREF, OP_AELEMFAST, OP_AELEMFAST_LEX)
#define IS_SLICE(o)  IS_ONE(o, OP_ASLICE, OP_HSLICE, OP_KVASLICE, OP_KVHSLICE)
#define IS_ARRAY(o)  IS_ONE(o, OP_PADAV, OP_RV2AV)
#define IS_HASH(o)   IS_ONE(o, OP_PADHV, OP_RV2HV)

static int ANY_KEY, UNKNOWN, ARGS, MAIN_ARGS, R_SCALAR;
static GV *mutated_literals, *held_item;
static son_map *signed_only, *takes_refs, *may_match;      /* of a sub, or a body: 1 no, 2 yes */

/* (a refusal croaks past what it was working on)
 * shortcut: that memory is not given back, use the savestack when refusals are not rare */

static void
cat_stores(pTHX_ son_stores *to, const son_stores *from)
{
    if (to->n + from->n > to->cap) {
        to->cap = (to->n + from->n) * 2;
        Renew(to->a, to->cap, son_store);
    }
    if (from->n) Copy(from->a, to->a + to->n, from->n, son_store);
    to->n += from->n;
}

/* what the ops from i on may store */
static void
later_effects(pTHX_ CV *cv, const son_ops *l, SSize_t i, son_stores *e)
{
    for (; i < l->n; i++) cat_stores(aTHX_ e, son_subtree_effects(aTHX_ cv, l->a[i]));
}

/* --- what an item hands on ------------------------------------------------ */

void
son_kids_of_list(pTHX_ OP *o, son_ops *l)
{
    OP *k;
    if (o && SON_HAS_KIDS(o))
        for (k = SON_FIRST(o); k; k = OpSIBLING(k)) son_push_op(aTHX_ l, k);
}

/* o, or its items where it is a list, those of a list in it in its place */
static void
list_kids(pTHX_ OP *o, son_ops *l)
{
    OP *k;
    if (!o) return;
    if (!IS_ONE(o, OP_NULL, OP_LIST) || !SON_HAS_KIDS(o)) {
        son_push_op(aTHX_ l, o);
        return;
    }
    for (k = SON_FIRST(o); k; k = OpSIBLING(k))
        if (IS_ONE(k, OP_NULL, OP_LIST) && SON_HAS_KIDS(k) && SON_IS(SON_FIRST(k), OP_PUSHMARK)) list_kids(aTHX_ k, l);
        else son_push_op(aTHX_ l, k);
}

/* the ops whose SVs o hands on; whether they are a list's (the Perl sub counts it in scalar context) */
bool
son_handed_on_leaves(pTHX_ OP *o, son_ops *l)
{
    OP *k, *last = NULL;
    son_ops kids = { NULL, 0, 0 };
    SSize_t i;
    o = son_strip_null(o);
    if (!SON_HAS_KIDS(o)) {
        son_push_op(aTHX_ l, o);
        return FALSE;
    }
    if (IS_BRANCH(o) || SON_IS(o, OP_COND_EXPR)) {
        k = SON_FIRST(o);
        if (SON_IS(o, OP_COND_EXPR)) k = OpSIBLING(k);
        for (i = 0; k && i < 2; i++, k = OpSIBLING(k)) son_handed_on_leaves(aTHX_ k, l);
        return TRUE;
    }
    if (SON_IS(o, OP_SCALAR)) {
        son_operand_kids(aTHX_ o, &kids);
        k = SON_FIRST(o);
        for (i = 0; i < kids.n; i++)
            if (!SON_IS(kids.a[i], OP_PUSHMARK) && !KIDLESS(kids.a[i])) { k = kids.a[i]; break; }
        Safefree(kids.a);
        return son_handed_on_leaves(aTHX_ k, l);
    }
    if (IS_ONE(o, OP_LEAVE, OP_LEAVETRY, OP_SCOPE)) {
        for (k = SON_FIRST(o); k; k = OpSIBLING(k))
            if (!IS_ONE(k, OP_ENTER, OP_NEXTSTATE, OP_DBSTATE) && !KIDLESS(k)) last = k;
        return last && son_handed_on_leaves(aTHX_ last, l);
    }
    if (IS_LIST(o)) {
        son_operand_kids(aTHX_ o, &kids);
        for (i = 0; i < kids.n; i++) {
            k = kids.a[i];
            if (!SON_IS(k, OP_PUSHMARK) && !KIDLESS(k) && WANT(k) != OPf_WANT_VOID) son_handed_on_leaves(aTHX_ k, l);
        }
        Safefree(kids.a);
        return TRUE;
    }
    son_push_op(aTHX_ l, o);
    return FALSE;
}

/* of those, the ones a `do` of statements copies */
bool
son_copied_leaves(pTHX_ OP *o, son_ops *l)
{
    OP *k;
    int i;
    o = son_strip_null(o);
    if (!SON_HAS_KIDS(o)) return FALSE;
    if (IS_ONE(o, OP_LEAVE, OP_LEAVETRY)) return son_handed_on_leaves(aTHX_ o, l);
    if (SON_IS(o, OP_SCALAR)) return son_copied_leaves(aTHX_ SON_FIRST(o), l);
    if (IS_BRANCH(o) || SON_IS(o, OP_COND_EXPR)) {
        k = SON_FIRST(o);
        if (SON_IS(o, OP_COND_EXPR)) k = OpSIBLING(k);
        for (i = 0; k && i < 2; i++, k = OpSIBLING(k)) son_copied_leaves(aTHX_ k, l);
        return TRUE;
    }
    if (SON_IS(o, OP_SCOPE) || IS_LIST(o)) {
        for (k = SON_FIRST(o); k; k = OpSIBLING(k))
            if (!IS_ONE(k, OP_PUSHMARK, OP_NEXTSTATE, OP_DBSTATE) && !KIDLESS(k)) son_copied_leaves(aTHX_ k, l);
        return TRUE;
    }
    return FALSE;
}

/* the items the consumer itself holds */
bool
son_top_leaves(pTHX_ OP *o, son_ops *l)
{
    son_ops kids = { NULL, 0, 0 };
    SSize_t i;
    o = son_strip_null(o);
    if (SON_IS(o, OP_SCALAR) && SON_HAS_KIDS(o)) return son_top_leaves(aTHX_ SON_FIRST(o), l);
    if (!IS_LIST(o)) {
        son_push_op(aTHX_ l, o);
        return FALSE;
    }
    if (SON_HAS_KIDS(o)) son_operand_kids(aTHX_ o, &kids);
    for (i = 0; i < kids.n; i++)
        if (!SON_IS(kids.a[i], OP_PUSHMARK) && !KIDLESS(kids.a[i])) son_top_leaves(aTHX_ kids.a[i], l);
    Safefree(kids.a);
    return TRUE;
}

bool
son_reread_by_consumer(pTHX_ OP *o)
{
    if (IS_ONE(o, OP_PADSV, OP_GVSV, OP_REPEAT, OP_VALUES, OP_MULTICONCAT) || IS_PREINC(o)) return TRUE;
    return op_class(o) == OPclass_BINOP && (o->op_flags & OPf_STACKED) && !IS_ONE(o, OP_SASSIGN, OP_AASSIGN, OP_SORT);
}

/* the scalar an assignment, or an op='s, value is; or NULL */
OP *
son_assign_target(pTHX_ OP *o)
{
    OP *in, *t;
    o = son_strip_null(o);
    if (SON_IS(o, OP_PADSV_STORE) || son_stores_its_targ(aTHX_ o)) return o;
    if (SON_IS(o, OP_SASSIGN) && SON_HAS_KIDS(o) && !(o->op_private & OPpASSIGN_BACKWARDS)) in = cBINOPx(o)->op_last;
    else if (op_class(o) == OPclass_BINOP && (o->op_flags & OPf_STACKED) && !IS_ONE(o, OP_SASSIGN, OP_SORT)) in = SON_FIRST(o);
    else return NULL;
    return (t = son_assign_target(aTHX_ in)) ? t : son_strip_null(in);
}

OP *
son_scalar_gv_op(OP *o)
{
    if (SON_IS(o, OP_GVSV)) return o;
    if (!SON_IS(o, OP_RV2SV) || !SON_HAS_KIDS(o)) return NULL;
    o = son_strip_null(SON_FIRST(o));
    return SON_IS(o, OP_GV) ? o : NULL;
}

/* the variable an assignment's or a pre-increment's value is; or NULL */
OP *
son_arg_place_target(pTHX_ OP *o)
{
    OP *t = son_assign_target(aTHX_ o);
    if (!t) {
        o = son_strip_null(o);
        if (!IS_PREINC(o) || !SON_HAS_KIDS(o)) return NULL;
        t = son_strip_null(SON_FIRST(o));
    }
    return ((IS_ONE(t, OP_PADSV, OP_PADSV_STORE) || son_stores_its_targ(aTHX_ t)) && t->op_targ) || son_scalar_gv_op(t) ? t : NULL;
}

/* _assigns_one_array($op) -> true for a list assignment into one array,
 * `my @l = LIST`: as an alias list's item it is that array, which the
 * walk aliases (POSIX's `s/^/:/ for my @list = @_`). */
bool
son_assigns_one_array(pTHX_ OP *o)
{
    son_ops l = { NULL, 0, 0 };
    SSize_t i, n = 0;
    OP *only = NULL;
    o = son_strip_null(o);
    if (!SON_IS(o, OP_AASSIGN)) return FALSE;
    list_kids(aTHX_ cBINOPx(o)->op_last, &l);
    for (i = 0; i < l.n; i++)
        if (!SON_IS(l.a[i], OP_PUSHMARK)) { only = l.a[i]; n++; }
    Safefree(l.a);
    return n == 1 && IS_ARRAY(son_strip_null(only));
}

/* $1, $& and the like: a match sets it */
bool
son_capture_var(pTHX_ CV *cv, OP *o)
{
    OP *g = son_scalar_gv_op(o);
    GV *gv = g ? son_op_gv(aTHX_ cv, g) : NULL;
    const char *s;
    STRLEN len, i;
    if (!gv || !GvNAME_HEK(gv)) return FALSE;
    s   = GvNAME(gv);
    len = GvNAMELEN(gv);
    if (len == 1 && memCHRs("&`'+\x0E", *s)) return TRUE;
    if (!len || *s < '1' || *s > '9') return FALSE;
    for (i = 1; i < len; i++) if (!isDIGIT_A(s[i])) return FALSE;
    return TRUE;
}

/* --- the callee ------------------------------------------------------------ */

static bool
can_have_first(pTHX_ OP *o)
{
    switch (op_class(o)) {
    case OPclass_NULL: case OPclass_BASEOP: case OPclass_SVOP: case OPclass_PADOP: case OPclass_PVOP: case OPclass_COP: return FALSE;
    default: return TRUE;
    }
}

/* the sub a call names, a lexical's one closure too, or NULL; *gv: the glob it is named by */
static CV *
callee_cv(pTHX_ CV *cv, OP *call, GV **gv)
{
    OP *list = can_have_first(aTHX_ call) ? SON_FIRST(call) : NULL, *k, *c = NULL;
    SV *got = NULL;
    *gv = NULL;
    if (!list || !can_have_first(aTHX_ list)) return NULL;
    for (k = SON_FIRST(list); k; k = OpSIBLING(k))
        if (!SON_IS(k, OP_PUSHMARK)) c = k;
    while (c && SON_IS(c, OP_NULL) && can_have_first(aTHX_ c)) c = SON_FIRST(c);
    if (!c) return NULL;
    if (SON_IS(c, OP_GV) && (*gv = son_op_gv(aTHX_ cv, c))) return isGV_with_GP(*gv) ? GvCV(*gv) : NULL;
    if (SON_IS(c, OP_PADSV) && c->op_targ)
        got = son_ask_perl(aTHX_ "SoN::FromOptree::_lexical_bound_once_to_closure", cv, sv_2mortal(newSVuv(c->op_targ)), G_EVAL);
    else if (SON_IS(c, OP_PADCV))
        got = son_ask_perl(aTHX_ "SoN::FromOptree::_anoncode_cv", cv, son_b_op(aTHX_ c), G_EVAL);
    return got ? (CV *)son_sv(aTHX_ got) : NULL;
}

/* whether a call's value may be the scalar an :lvalue sub returns */
IV
son_call_may_return_alias(pTHX_ CV *cv, OP *o)
{
    GV *gv;
    CV *sub = callee_cv(aTHX_ cv, o, &gv);
    OP *c;
    HV *lv;
    if (sub) return cBOOL(CvFLAGS(sub) & CVf_LVALUE);
    lv = (HV *)SvRV(son_ask_perl(aTHX_ "SoN::FromOptree::_program_lvalue_subs", NULL, NULL, 0));

    c = SON_FIRST(o);
    if (c && SON_IS(c, OP_NULL) && SON_HAS_KIDS(c)) c = SON_FIRST(c);
    while (c && OpHAS_SIBLING(c)) c = OpSIBLING(c);
    c = son_strip_null(c);
    if (c && SON_IS(c, OP_METHOD_NAMED)) {
        /* (a threaded perl keeps a method's name in the pad) */
        SV *name = cMETHOPx(c)->op_u.op_meth_sv;
        HE *he;
        if ((!name || SvIMMORTAL_INTERP(name)) && c->op_targ) name = son_pad_sv(aTHX_ cv, c->op_targ);
        if (!name || !SvPOK(name)) return HvUSEDKEYS(lv);
        he = hv_fetch_ent(lv, name, 0, 0);
        return he && SvTRUE(HeVAL(he));
    }
    if (gv) {
        HE *he = hv_fetch_ent(lv, sv_2mortal(newSVhek(GvNAME_HEK(gv))), 0, 0);
        return he && SvTRUE(HeVAL(he));
    }
    return HvUSEDKEYS(lv) ? 1 : 0;
}

/* --- whether it may be stored ---------------------------------------------- */

static bool
takes_a_ref(pTHX_ CV *cv)
{
    void **at = son_map_at(aTHX_ takes_refs, cv, NULL);
    if (!*at) {
        son_ops l = { NULL, 0, 0 };
        SSize_t i;
        bool any = FALSE;
        son_subtree_ops(aTHX_ son_root(aTHX_ cv), &l);
        for (i = 0; i < l.n && !any; i++) any = IS_ONE(l.a[i], OP_SREFGEN, OP_REFGEN);
        Safefree(l.a);
        *at = INT2PTR(void *, (IV)(any ? 2 : 1));
    }
    return PTR2IV(*at) == 2;
}

/* how many of the effects may store the SV p hands on (or 1); matches: a match may run */
/* _sv_may_be_stored($cv, $op, \@effects, $matches) -> true when a store in
 * @effects may be into the SV $op pushes ($matches: a match or a call
 * comes, which sets a capture variable again) */
IV
son_sv_may_be_stored(pTHX_ CV *cv, OP *p, const son_stores *e, bool matches)
{
    OP *t;
    SSize_t i;
    IV n = 0;
    int loc = -1;
    son_place pl;
    bool found, own;
    if (IS_ONE(p, OP_ORASSIGN, OP_ANDASSIGN, OP_DORASSIGN) && SON_HAS_KIDS(p))
        return son_sv_may_be_stored(aTHX_ cv, son_strip_null(SON_FIRST(p)), e, matches);
    if ((t = son_subst_r_target(p)) && t != p) return son_sv_may_be_stored(aTHX_ cv, son_strip_null(t), e, matches);
    if (son_capture_var(aTHX_ cv, p)) return matches;
    if (!e->n) return 0;
    if (IS_ONE(p, OP_SHIFT, OP_POP, OP_SPLICE, OP_DELETE)) {
        const bool refs = takes_a_ref(aTHX_ cv);
        for (i = 0; i < e->n; i++) n += e->a[i].loc == R_SCALAR || e->a[i].loc == ARGS || (refs && e->a[i].loc == UNKNOWN);
        return n;
    }
    if (SON_IS(p, OP_PADSV)) {
        if (!son_lex(aTHX_ cv, p->op_targ, &loc, &own)) loc = -1;
    }
    else if ((t = son_scalar_gv_op(p))) loc = son_gv_loc(aTHX_ '$', son_op_gv(aTHX_ cv, t));
    if (loc >= 0) {
        for (i = 0; i < e->n; i++) n += e->a[i].loc == loc || e->a[i].loc == R_SCALAR || e->a[i].loc == UNKNOWN || e->a[i].loc == ARGS;
        return n;
    }
    if (SON_IS(p, OP_GREPWHILE)) {
        son_ops items = { NULL, 0, 0 };
        for (t = SON_HAS_KIDS(p) ? SON_FIRST(p) : NULL; t && !SON_IS(t, OP_GREPSTART); t = OpSIBLING(t)) ;
        if (t) son_alias_list_items(aTHX_ t, &items);
        for (i = 0; i < items.n; i++) n += son_sv_may_be_stored(aTHX_ cv, son_strip_null(items.a[i]), e, matches) != 0;
        Safefree(items.a);
        return n;
    }
    if (SON_IS(p, OP_COND_EXPR)) {
        son_stores s = { NULL, 0, 0, NULL };
        cat_stores(aTHX_ &s, e);
        for (s.n = i = 0; i < e->n; i++)
            if (!(e->a[i].reshape && e->a[i].grows)) s.a[s.n++] = e->a[i];
        for (i = 0, t = OpSIBLING(SON_FIRST(p)); t && i < 2; i++, t = OpSIBLING(t)) {
            OP *a = son_strip_null(t);
            if (son_pushes_new_value(a) || KIDLESS(a) || son_returns_copies(aTHX_ cv, a)) continue;
            if (IS_ARRAY(a)) {
                found = son_aggregate_place(aTHX_ cv, a, &pl);
                n += !found || son_conflict(aTHX_ &pl, s.a, s.n);
                Safefree(pl.l);
            }
            else n += son_sv_may_be_stored(aTHX_ cv, a, &s, matches) != 0;
        }
        Safefree(s.a);
        return n;
    }
    found = SON_IS(p, OP_VALUES) && SON_HAS_KIDS(p) ? son_aggregate_place(aTHX_ cv, son_strip_null(SON_FIRST(p)), &pl)
                                                    : son_place_of(aTHX_ cv, p, &pl);
    n = !found || son_conflict(aTHX_ &pl, e->a, e->n);
    Safefree(pl.l);
    return n;
}

/* a match under o, but in a block of its own (undone at the block's end) */
static bool
has_match(OP *o)
{
    OP *k;
    if (IS_ONE(o, OP_MATCH, OP_SUBST)) return TRUE;
    if (IS_ONE(o, OP_LEAVE, OP_SCOPE, OP_LEAVELOOP, OP_LEAVETRY, OP_LEAVESUB) || !SON_HAS_KIDS(o)) return FALSE;
    for (k = SON_FIRST(o); k; k = OpSIBLING(k))
        if (has_match(k)) return TRUE;
    return FALSE;
}

/* a `local $x` of a package scalar under o */
static bool
localizes_scalar(OP *o)
{
    OP *k;
    if (IS_ONE(o, OP_GVSV, OP_RV2SV) && (o->op_private & OPpLVAL_INTRO)) return TRUE;
    if (!SON_HAS_KIDS(o)) return FALSE;
    for (k = SON_FIRST(o); k; k = OpSIBLING(k))
        if (localizes_scalar(k)) return TRUE;
    return FALSE;
}

/* _topic_is_a_constant: o is `$_` in the body of a map or a grep over
 * constants written out: perl dies of a store into one */
/* _topic_is_a_constant($cv, $op) -> true where $op is `$_` in the body of a
 * map or a grep over constants written out (`map { ($_ => f()) } 0, 1`):
 * perl dies of a store into one, whoever makes it. */
static bool
topic_is_a_constant(pTHX_ OP *o)
{
    OP *c, *p, *g = IS_ONE(o, OP_GVSV, OP_RV2SV) ? son_scalar_gv_op(o) : NULL;
    SV *key = g ? son_gvsv_key(aTHX_ g) : NULL;
    if (!key || strNE(SvPV_nolen(key), "$main::_")) return FALSE;
    for (c = o; (p = op_parent(c)); c = p) {
        son_ops items = { NULL, 0, 0 };
        SSize_t i;
        bool all;
        if (IS_ONE(p, OP_MAPSTART, OP_GREPSTART) && OpSIBLING(SON_FIRST(p)) == c) {
            OP *k;
            for (k = OpSIBLING(c); k; k = OpSIBLING(k)) son_push_op(aTHX_ &items, k);
        }
        else if (SON_IS(p, OP_LEAVELOOP) && SON_IS(SON_FIRST(p), OP_ENTERITER)
                 && (key = son_enteriter_key(aTHX_ SON_FIRST(p))) && strEQ(SvPV_nolen(key), "$main::_"))
            return FALSE;
        else continue;
        all = items.n > 0 && !localizes_scalar(c);
        for (i = 0; all && i < items.n; i++) all = IS_ONE(son_strip_null(items.a[i]), OP_CONST, OP_PUSHMARK);
        Safefree(items.a);
        return all;
    }
    return FALSE;
}

/* _later_may_store_sv($cv, $op, \@later) -> true when an op in @later may
 * store the SV $op pushes: by its variable's name, through a reference, by
 * a call nothing can be said of; any store, where its place is not known.
 * A capture variable (`$1`, `$&`) is set by a later match or a call. */
IV
son_later_may_store_sv(pTHX_ CV *cv, OP *p, const son_ops *later)
{
    son_stores e = { NULL, 0, 0, NULL };
    bool match = FALSE;
    SSize_t i;
    IV n;
    if (!later->n || topic_is_a_constant(aTHX_ p)) return 0;
    later_effects(aTHX_ cv, later, 0, &e);
    for (i = 0; i < later->n && !match; i++) match = has_match(later->a[i]);
    n = son_sv_may_be_stored(aTHX_ cv, p, &e, match);
    Safefree(e.a);
    return n;
}

/* --- the rules --------------------------------------------------------------- */

static bool
has_op(const son_ops *l, const OP *o)
{
    SSize_t i;
    for (i = 0; i < l->n; i++) if (l->a[i] == o) return TRUE;
    return FALSE;
}

static int
depth_of(OP *o)
{
    int n = 0;
    while ((o = op_parent(o))) n++;
    return n;
}

/* whether a and b are on different sides of one &&, ||, // or ?: -- where they meet */
static bool
are_alternatives(OP *a, OP *b)
{
    int da = depth_of(a), db = depth_of(b);
    for (; da > db; da--) a = op_parent(a);
    for (; db > da; db--) b = op_parent(b);
    if (a == b) return FALSE;
    while (op_parent(a) != op_parent(b)) { a = op_parent(a); b = op_parent(b); }
    a = op_parent(a);
    return a && (IS_BRANCH(a) || SON_IS(a, OP_COND_EXPR));
}

/* whether the item is held where it was pushed (%HELD_ITEM) */
static bool
is_held(pTHX_ OP *o)
{
    char key[TYPE_DIGITS(UV) + 1];
    HV *held = GvHV(held_item);
    return held && HvUSEDKEYS(held)
        && hv_exists(held, key, my_snprintf(key, sizeof key, "%" UVuf, PTR2UV(son_strip_null(o))));
}

/* _refuse_list_stored_later($cv, \@ops): the SVs @ops hand on, in order
 * (_handed_on_leaves: a `do` block's list item by item), where a later one
 * may store an earlier one: refused by name (fifth final audit, Q2, Q6).
 * The consumer of such a list reads its items when it runs: a foreach or
 * map aliases them, a `do` copies them at its end, a call reads @_. */
void
son_refuse_list_stored_later(pTHX_ CV *cv, const son_ops *ops, const son_ops *skip)
{
    son_ops l = { NULL, 0, 0 }, later = { NULL, 0, 0 };
    SSize_t *end, i, t, u;                   /* where each item's leaves end */
    Newx(end, ops->n + 1, SSize_t);
    for (i = 0; i < ops->n; i++) {
        son_handed_on_leaves(aTHX_ ops->a[i], &l);
        end[i] = l.n;
    }
    for (i = t = 0; t < l.n; t++) {
        OP *o = l.a[t];
        while (t >= end[i]) i++;
        if (has_op(skip, o) || son_pushes_new_value(o) || IS_ONE(o, OP_PUSHMARK, OP_NULL) || IS_ARRAY(o) || IS_HASH(o) || IS_SLICE(o)) continue;
        if (t == l.n - 1 && i == ops->n - 1) continue;           /* (nothing is later) */
        if (is_held(aTHX_ ops->a[i])) continue;
        if (SON_IS(o, OP_ENTERSUB) && !son_call_may_return_alias(aTHX_ cv, o)) continue;
        later.n = 0;
        for (u = t + 1; u < l.n; u++)
            if (!are_alternatives(o, l.a[u])) son_push_op(aTHX_ &later, l.a[u]);
        if (i < ops->n - 1) {
            son_ops top = { NULL, 0, 0 }, copy = { NULL, 0, 0 };
            son_top_leaves(aTHX_ ops->a[i], &top);
            son_copied_leaves(aTHX_ ops->a[i], &copy);
            if (!has_op(&copy, o) && (!has_op(&top, o) || !son_reread_by_consumer(aTHX_ o)))
                for (u = i + 1; u < ops->n; u++) son_push_op(aTHX_ &later, ops->a[u]);
            Safefree(top.a);
            Safefree(copy.a);
        }
        if (son_later_may_store_sv(aTHX_ cv, o, &later))
            croak("GAP: a list item perl hands on as an SV (%s) is read when the list is used, after a later item"
                  " may store it -- not yet lowered\n", SON_NAME(o));
    }
    Safefree(l.a);
    Safefree(later.a);
    Safefree(end);
}

/* the places in items of the arrays the caller takes where they stand (SON_REPORT, SON_SNAP), onto moved */
/* _refuse_moved_handed_on($cv, \@items, arrays => 1, after => \@effects):
 * AN ELEMENT HANDED ON BY ITS INDEX is a place on the wire, `Subscript
 * [@x, 0] place=true`, read when the consumer runs; perl's alias is the
 * scalar, which a later shift, unshift, delete (a push, against an index
 * from the end) leaves at another index or none. With `arrays`, an array
 * flattened too (a call's arguments, a map's list): its place is read after
 * a later push or shift. Refused by name where a later item, or what runs
 * after them all (`after`: a body), may move what it holds (sixth final
 * audit, U16).
 * With `report` or `snap`, an array item it would refuse is not refused:
 * its index among @items is returned, for the caller to take its scalars
 * where it stands. (Where a later item REMOVES one, perl's stack holds a
 * freed scalar and what it reads is chance: refused where it is seen, see
 * _refuse_freed_items.) */
void
son_refuse_moved_handed_on(pTHX_ CV *cv, const son_ops *items, int how, const son_stores *after, son_ops *moved)
{
    son_stores all = { NULL, 0, 0, NULL };
    SSize_t i, j, n;
    for (i = 0; i < items->n; i++) {
        OP *p = son_strip_null(items->a[i]);
        const bool elem = IS_ELEM(p);
        bool found, moves;
        son_place pl;
        if (is_held(aTHX_ p)) continue;
        if (!elem && !((how & SON_ARRAYS) && IS_ARRAY(p) && WANT(p) != OPf_WANT_SCALAR)) continue;
        if (SON_IS(p, OP_RV2AV) && SON_HAS_KIDS(p) && SON_IS(son_strip_null(SON_FIRST(p)), OP_CONST)) continue;
        all.n = 0;
        later_effects(aTHX_ cv, items, i + 1, &all);
        if (after) cat_stores(aTHX_ &all, after);
        for (n = j = 0; j < all.n; j++)
            if (all.a[j].reshape || all.a[j].loc == UNKNOWN) all.a[n++] = all.a[j];
        if (!(all.n = n)) continue;
        found = elem ? son_place_of(aTHX_ cv, p, &pl) : son_aggregate_place(aTHX_ cv, p, &pl);
        if ((how & SON_HASH_CELLS) && elem && found && pl.l[pl.n - 1].kind == 'h') goto next;
        if (elem && found) {            /* (a push moves no element whose index is known) */
            for (j = 0; j < pl.n && !(pl.l[j].kind == 'a' && !son_name_is_index(pl.l[j].key)); j++) ;
            if (j == pl.n) {
                for (n = j = 0; j < all.n; j++) if (!all.a[j].grows) all.a[n++] = all.a[j];
                all.n = n;
            }
        }
        if (found && !elem && pl.l[0].loc == ARGS) {
            for (n = j = 0; j < all.n; j++) if (all.a[j].loc != UNKNOWN) all.a[n++] = all.a[j];
            all.n = n;
        }
        if (!all.n) goto next;
        moves = !found || son_conflict(aTHX_ &pl, all.a, all.n);
        if (moves && !elem && (how & (SON_REPORT | SON_SNAP))) son_push_op(aTHX_ moved, INT2PTR(OP *, i));
        else if (moves)
            croak("GAP: %s is read when its consumer runs, after a later operand may move the container's elements (shift,"
                  " unshift, push, delete, a call) -- perl's alias is the scalar, not the index; not yet lowered\n",
                  elem ? "an element handed on by its index" : "an array flattened into a call's or a map's list");
      next:
        Safefree(pl.l);
    }
    Safefree(all.a);
}

/* the literal a hash is known to be still, or NULL */
static son_node *
known_literal(pTHX_ CV *cv, OP *p, SV *sim)
{
    SV *key, *v;
    son_node *lit;
    char buf[32];
    int len;
    if (SON_IS(p, OP_PADHV)) key = sv_2mortal(newSVuv(p->op_targ));
    else {
        son_stores e = { NULL, 0, 0, NULL };
        const char *s;
        STRLEN n;
        son_target_effects(aTHX_ cv, p, FALSE, &e);
        if (!e.n) return NULL;
        v = son_name_sv(e.a[0].loc);
        Safefree(e.a);
        s = SvPV(v, n);
        if (n < 3 || !strnEQ(s, "N:%", 3)) return NULL;
        key = newSVpvn_flags(s + 2, n - 2, SVs_TEMP | SvUTF8(v));
    }
    v   = son_sim_lookup(aTHX_ sim, key);
    lit = v ? son_node_of(v) : NULL;
    if (!lit || lit->kind != K_HashLiteral) return NULL;
    len = my_snprintf(buf, sizeof buf, "%" UVuf, PTR2UV(SvRV(v)));
    key = GvHV(mutated_literals) ? (hv_fetch(GvHV(mutated_literals), buf, len, 0) ? &PL_sv_yes : NULL) : NULL;
    return key ? NULL : lit;
}

void
son_refuse_hash_values_stored(pTHX_ CV *cv, const son_ops *items, const son_stores *callee, SV *sim)
{
    son_stores e = { NULL, 0, 0, NULL };
    SSize_t i, j, k, n;
    for (i = 0; i < items->n; i++) {
        OP *p = son_strip_null(items->a[i]);
        son_node *lit;
        son_place pl;
        if (!IS_HASH(p) || WANT(p) == OPf_WANT_SCALAR || (p->op_flags & OPf_REF)) continue;
        e.n = 0;
        if (!SON_IS(p, OP_PADHV)) later_effects(aTHX_ cv, items, i + 1, &e);
        if (callee) cat_stores(aTHX_ &e, callee);
        if (!e.n) continue;
        /* (a key the hash's literal does not hold is a new one: no value it pushed) */
        if (sim && (lit = known_literal(aTHX_ cv, p, sim)) && son_ninputs(lit)) {
            const SSize_t keys = (son_ninputs(lit) + 1) / 2;
            int *held;
            bool any = FALSE;
            Newx(held, keys, int);
            for (k = 0; k < keys; k++) {
                son_node *in = son_input(lit, 2 * k);
                held[k] = in && in->kind == K_Constant ? son_name(aTHX_ in->x[Constant_value] ? in->x[Constant_value] : &PL_sv_no) : ANY_KEY;
                any = any || held[k] == ANY_KEY;
            }
            for (n = j = 0; j < e.n && !any; j++) {
                for (k = 0; k < keys && held[k] != e.a[j].key; k++) ;
                if (e.a[j].loc == UNKNOWN || e.a[j].key == ANY_KEY || k < keys) e.a[n++] = e.a[j];
            }
            if (!any) e.n = n;
            Safefree(held);
            if (!e.n) continue;
        }
        if (!son_aggregate_place(aTHX_ cv, p, &pl) || son_conflict(aTHX_ &pl, e.a, e.n))
            croak("GAP: a hash flattened into a list hands on its value scalars, which a later item or the callee may store"
                  " before they are read -- the wire passes the hash's value; not yet lowered\n");
        Safefree(pl.l);
    }
    Safefree(e.a);
}

/* --- a call's arguments -------------------------------------------------------- */

/* whether the sub reads @_ by its signature alone */
static bool
reads_by_signature_only(pTHX_ CV *sub)
{
    void **at = son_map_at(aTHX_ signed_only, sub, NULL);
    son_ops l = { NULL, 0, 0 };
    SSize_t i;
    bool has = FALSE, only = TRUE;
    if (*at) return PTR2IV(*at) == 2;
    son_subtree_ops(aTHX_ son_root(aTHX_ sub), &l);
    for (i = 0; i < l.n && !has; i++) {
        const char *n = SON_NAME(l.a[i]);
        has = strEQ(n, "argcheck") || strEQ(n, "argelem") || strEQ(n, "multiparam") || strEQ(n, "signature");
    }
    for (i = 0; i < l.n && has && only; i++) {
        OP *o = l.a[i], *up;
        if (IS_ONE(o, OP_SHIFT, OP_POP)) only = cBOOL(SON_HAS_KIDS(o));
        else if (SON_IS(o, OP_GOTO)) only = FALSE;
        else if (SON_IS(o, OP_ENTERSUB)) only = cBOOL(o->op_flags & OPf_STACKED);
        else if (SON_IS(o, OP_MULTIDEREF)) {
            son_place p;
            son_mderef(aTHX_ sub, o, &p);
            only = p.n && p.l[0].loc != MAIN_ARGS && p.l[0].loc != UNKNOWN;
            Safefree(p.l);
        }
        else if (IS_ONE(o, OP_AELEMFAST, OP_GV)) {
            GV *gv = son_op_gv(aTHX_ sub, o);
            if (gv && GvNAMELEN(gv) == 1 && *GvNAME(gv) == '_')
                only = !(SON_IS(o, OP_AELEMFAST) || ((up = op_parent(o)) && SON_IS(up, OP_RV2AV)));
        }
    }
    Safefree(l.a);
    *son_map_at(aTHX_ signed_only, sub, NULL) = INT2PTR(void *, (IV)(has && only ? 2 : 1));
    return has && only;
}

/* whether code under o may run a match */
static bool
may_run_match(pTHX_ OP *o)
{
    void **at = son_map_at(aTHX_ may_match, o, NULL);
    if (!*at) {
        son_ops l = { NULL, 0, 0 };
        SSize_t i;
        bool any = FALSE;
        son_subtree_ops(aTHX_ o, &l);
        for (i = 0; i < l.n && !any; i++)
            any = IS_ONE(l.a[i], OP_MATCH, OP_SUBST, OP_SPLIT, OP_ENTERSUB, OP_ENTEREVAL, OP_DOFILE, OP_REQUIRE);
        Safefree(l.a);
        *at = INT2PTR(void *, (IV)(any ? 2 : 1));
    }
    return PTR2IV(*at) == 2;
}

/* `Class->new` of a feature class: only such a call is asked of perl */
static bool
is_feature_class_new(pTHX_ CV *cv, OP *call)
{
    OP *f = SON_FIRST(call), *k, *inv = NULL, *m = NULL;
    for (k = SON_IS(f, OP_PUSHMARK) ? OpSIBLING(f) : SON_HAS_KIDS(f) ? SON_FIRST(f) : NULL; k; k = OpSIBLING(k))
        if (!SON_IS(k, OP_PUSHMARK)) {
            if (!inv) inv = k;
            m = k;
        }
    if (!inv || !SON_IS(son_strip_null(m), OP_METHOD_NAMED) || !SON_IS(son_strip_null(inv), OP_CONST)) return FALSE;
    m = NULL;
    {
        SV *is = son_ask_perl(aTHX_ "SoN::FromOptree::_feature_class_new", cv, son_b_op(aTHX_ call), 0);
        return is && SvTRUE(is);
    }
}

/* a place the walk passes: a variable, an element, an assignment's target */
static bool
is_placed(pTHX_ CV *cv, OP *o)
{
    o = son_strip_null(o);
    return (IS_ONE(o, OP_PADSV, OP_GVSV, OP_RV2SV, OP_SASSIGN, OP_PADSV_STORE) || IS_ELEM(o) || IS_PREINC(o) || son_arg_place_target(aTHX_ o))
        && !son_capture_var(aTHX_ cv, o);
}

static bool
has_place_arms(pTHX_ CV *cv, OP *o)
{
    son_ops l = { NULL, 0, 0 };
    SSize_t i;
    if (!SON_IS(o, OP_COND_EXPR)) return FALSE;
    son_handed_on_leaves(aTHX_ o, &l);
    for (i = 0; i < l.n; i++) {
        OP *a = l.a[i];
        if (!is_placed(aTHX_ cv, a) && !IS_ONE(a, OP_CONST, OP_STUB) && !IS_ARRAY(a) && !IS_HASH(a) && !son_pushes_new_value(a)) break;
    }
    Safefree(l.a);
    return i == l.n;
}

/* whom the refusal names: a callee not known here, or those that read @_ late */
static SV *
callees_named(pTHX_ const son_site *s)
{
    SV *who = newSVpvs_flags("a callee reading @_ after a store: ", SVs_TEMP);
    SSize_t i;
    if (s->unknown || !s->ncvs) return newSVpvs_flags("a callee not known here", SVs_TEMP);
    for (i = 0; i < s->ncvs; i++) {
        GV *gv = CvGV(s->cvs[i]);
        if (i) sv_catpvs(who, ", ");
        if (gv && GvSTASH(gv) && HvNAME_HEK(GvSTASH(gv))) sv_catpvf(who, "%" HEKf "::%" HEKf, HEKfARG(HvNAME_HEK(GvSTASH(gv))), HEKfARG(GvNAME_HEK(gv)));
        else sv_catpvs(who, "?");
    }
    return who;
}

/* an argument's targets read where the callee reads @_: the wire passes none of them */
static void
refuse_list_assigns(pTHX_ CV *cv, OP *call, const son_ops *a)
{
    SSize_t i, j;
    for (i = 0; i < a->n; i++) {
        OP *o = son_strip_null(a->a[i]);
        son_ops l = { NULL, 0, 0 };
        son_stores e = { NULL, 0, 0, NULL };
        bool stored = FALSE;
        if (!SON_IS(o, OP_AASSIGN) || WANT(o) == OPf_WANT_SCALAR || son_assigns_one_array(aTHX_ o)) continue;
        later_effects(aTHX_ cv, a, 0, &e);
        list_kids(aTHX_ SON_FIRST(o), &l);
        for (j = 0; j < l.n && !stored; j++) {
            OP *v = son_strip_null(l.a[j]);
            stored = IS_ONE(v, OP_PADSV, OP_GVSV, OP_RV2SV) && son_sv_may_be_stored(aTHX_ cv, v, &e, FALSE);
        }
        Safefree(l.a);
        Safefree(e.a);
        if ((a->n > 1 && stored) || son_site_of(aTHX_ cv, call)->unknown || son_call_stores_through_args(aTHX_ cv, call))
            croak("GAP: a call's argument perl hands on as an SV (aassign) is each of its targets, which the wire does not"
                  " pass beside another argument when it reads a variable a store here may change, or to a callee that"
                  " stores through @_ -- not yet lowered\n");
    }
}

/* _refuse_args_handed_on($cv, $call): a sub's arguments are aliases, read
 * when the callee reads @_. One the call cannot pass as a place (an lvalue
 * substr, `$#a`, `$1`, a list `reverse`, a `do` block's or a list
 * assignment's value) and the callee or a later argument may store is
 * refused by name (fifth final audit, Q4, Q5). */
void
son_refuse_args_handed_on(pTHX_ CV *cv, OP *call)
{
    son_ops a = { NULL, 0, 0 }, l = { NULL, 0, 0 }, skip = { NULL, 0, 0 };
    const son_site *site = son_site_of(aTHX_ cv, call);
    SSize_t i, j, k;
    bool signs;                              /* takes @_ at entry (and so stores nothing through it) */
    son_entersub_args(aTHX_ call, TRUE, &a);
    son_refuse_moved_handed_on(aTHX_ cv, &a, SON_ARRAYS, NULL, NULL);
    signs = is_feature_class_new(aTHX_ cv, call);
    if (!signs && !site->unknown && site->ncvs) {
        signs = TRUE;
        for (i = 0; i < site->ncvs && signs; i++) signs = reads_by_signature_only(aTHX_ site->cvs[i]);
    }
    {
        son_stores e = { NULL, 0, 0, NULL };
        if (!signs) son_callee_effects(aTHX_ cv, call, &e);
        son_refuse_hash_values_stored(aTHX_ cv, &a, &e, NULL);
        Safefree(e.a);
    }
    refuse_list_assigns(aTHX_ cv, call, &a);
    for (i = 0; i < a.n; i++)
        if (is_placed(aTHX_ cv, a.a[i])) son_push_op(aTHX_ &skip, son_strip_null(a.a[i]));
    son_refuse_list_stored_later(aTHX_ cv, &a, &skip);
    Safefree(skip.a);
    for (i = 0; i < a.n; i++) son_handed_on_leaves(aTHX_ a.a[i], &l);
    for (i = 0; i < l.n && !son_readonly_unmarked(aTHX_ l.a[i]); i++) ;
    if (i < l.n && (site->unknown || son_call_stores_through_args(aTHX_ cv, call)))
        croak("GAP: a call's argument that is a read-only value (what defined, !, ==, exists, ref or a match yield),"
              " to a sub that may store through @_, is not yet lowered -- perl dies, the wire has no read-only value\n");
    for (j = 0; j < a.n; j++) {
        OP *top = son_strip_null(a.a[j]);
        bool as_place;
        if (is_held(aTHX_ top)) continue;
        if (!son_capture_var(aTHX_ cv, top)
            && (IS_ONE(top, OP_PADSV, OP_GVSV, OP_PADSV_STORE, OP_SASSIGN, OP_METHOD_NAMED, OP_METHOD, OP_RV2CV, OP_GV)
                || IS_ELEM(top) || IS_ARRAY(top) || IS_HASH(top) || IS_SLICE(top) || IS_PREINC(top)
                || (SON_IS(top, OP_RV2SV) && son_scalar_gv_op(top)) || son_arg_place_target(aTHX_ a.a[j]))) continue;
        as_place = SON_IS(top, OP_RV2SV) || has_place_arms(aTHX_ cv, top);
        l.n = 0;
        son_handed_on_leaves(aTHX_ top, &l);
        for (i = 0; i < l.n; i++) {
            OP *o = l.a[i];
            son_stores e = { NULL, 0, 0, NULL };
            bool match = FALSE;
            if (son_pushes_new_value(o) || IS_ARRAY(o) || IS_HASH(o) || IS_SLICE(o) || SON_IS(o, OP_PUSHMARK)) continue;
            if (SON_IS(o, OP_ENTERSUB) && !son_call_may_return_alias(aTHX_ cv, o)) continue;
            /* (what a later argument may store into a `$$r` is the lists rule's) */
            if (signs || !as_place || !SON_IS(top, OP_RV2SV)) later_effects(aTHX_ cv, &a, j + 1, &e);
            if (as_place && site->unknown && (SON_IS(top, OP_RV2SV) || !e.n) && SON_IS(o, OP_PADSV) && o->op_targ) {
                SV *here = son_ask_perl(aTHX_ "SoN::FromOptree::_lexical_named_only_here", cv, son_b_op(aTHX_ o), 0);
                if (here && SvTRUE(here)) { Safefree(e.a); continue; }
            }
            for (k = j + 1; k < a.n && !match; k++) match = may_run_match(aTHX_ a.a[k]);
            if (!signs) {
                if (as_place && !site->unknown)
                    for (k = 0; k < site->ncvs; k++) {
                        const son_stores *sum = son_summary(aTHX_ site->cvs[k]);
                        const SSize_t from = e.n;
                        SSize_t n, at;
                        cat_stores(aTHX_ &e, sum);
                        for (n = at = from; at < e.n; at++) if (e.a[at].loc != ARGS) e.a[n++] = e.a[at];
                        e.n = n;
                    }
                else {
                    if (as_place && SON_IS(top, OP_RV2SV)) later_effects(aTHX_ cv, &a, j + 1, &e);
                    cat_stores(aTHX_ &e, son_op_effects(aTHX_ cv, call));
                }
                if (!match) {
                    GV *gv;
                    CV *sub = callee_cv(aTHX_ cv, call, &gv);
                    OP *root = sub ? son_root(aTHX_ sub) : NULL;
                    match = !root || may_run_match(aTHX_ root);
                }
            }
            if (son_sv_may_be_stored(aTHX_ cv, o, &e, match))
                croak("GAP: a call's argument perl hands on as an SV (%s) is read when the callee reads @_, after"
                      " the call or a later argument may store it (%" SVf ") -- not yet lowered\n",
                      SON_NAME(o), SVfARG(signs ? newSVpvs_flags("a later argument", SVs_TEMP) : callees_named(aTHX_ site)));
            Safefree(e.a);
        }
    }
    Safefree(a.a);
    Safefree(l.a);
}

void
son_lists_boot(pTHX)
{
#define NAMED(s) son_name(aTHX_ newSVpvs_flags(s, SVs_TEMP))
    ANY_KEY   = NAMED("*");
    UNKNOWN   = NAMED("U");
    ARGS      = NAMED("P");
    MAIN_ARGS = NAMED("N:@main::_");
    R_SCALAR  = NAMED("R:scalar");
#undef NAMED
    mutated_literals = gv_fetchpvs("SoN::FromOptree::MUTATED_LITERALS", GV_ADDMULTI, SVt_PVHV);
    held_item   = gv_fetchpvs("SoN::FromOptree::HELD_ITEM", GV_ADDMULTI, SVt_PVHV);
    signed_only = son_map_new(aTHX);
    takes_refs  = son_map_new(aTHX);
    may_match   = son_map_new(aTHX);
}
