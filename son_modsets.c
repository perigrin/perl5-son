/* ABOUTME: SoN::FromOptree::ModSets in C: what a sub may store into, through the subs it calls,
 * ABOUTME: and whether that may reach a place. The Perl module says what each rule is for. */

/* place($cv, $op) -> where an element operand lives: { levels => [ { loc,
 * key, kind } ... ] outermost first, holder => loc of the scalar holding the
 * first reference (or undef), refd => may a reference reach the container }. */
#include "son.h"

/* A LOCATION OR A KEY IS A NUMBER: the index of its text here. What the rules
 * ask of a location's text is read from it once. */
typedef struct {
    SV  *sv;
    char what;          /* N L F R P U, or 0: a key only */
    char kind;          /* $ @ % of what it names, or 0 */
    bool index;         /* /\A\d+\z/ */
    UV   cv, targ;      /* an L's */
} name_t;

static name_t *names;
static int nnames, names_cap;
static HV *name_ids;
static int ANY_KEY, ZERO, UNKNOWN, ARGS, TOPIC, ERROR, MAIN_ARGS, R_SCALAR, R_ARRAY, R_HASH;     /* * 0 U P N:$main::_ N:$main::@ N:@main::_ R:... */

static GV *keep_own;                                                 /* *KEEP_OWN: perl code localizes it too */
static son_map *sites, *directs, *summaries, *reached, *under, *under_keep, *under_all, *referenceds;

#define EACH_KID(o, k)  for (k = SON_HAS_KIDS(o) ? SON_FIRST(o) : NULL; k; k = OpSIBLING(k))
#define KEEP_OWN()      SvTRUE(GvSVn(keep_own))
#define WITH_KEEP_OWN   ENTER; sv_setiv(save_scalar(keep_own), 1)
#define WITHOUT_KEEP_OWN ENTER; sv_setiv(save_scalar(keep_own), 0)

int
son_name(pTHX_ SV *sv)
{
    HE *he = hv_fetch_ent(name_ids, sv, 1, 0);
    SV *id = HeVAL(he);
    name_t *n;
    STRLEN len, i;
    const char *s;
    if (SvOK(id))
        return (int)SvIVX(id);
    if (nnames == names_cap) {
        names_cap = names_cap ? names_cap * 2 : 1024;
        Renew(names, names_cap, name_t);
    }
    n = &names[nnames];
    Zero(n, 1, name_t);
    n->sv = newSVsv(sv);
    s = SvPV(n->sv, len);
    SvREADONLY_on(n->sv);
    n->index = len > 0;
    for (i = 0; i < len; i++)
        if (!isDIGIT_A(s[i])) n->index = FALSE;
    if (len == 1 && (*s == 'P' || *s == 'U'))
        n->what = *s;
    else if (len > 2 && s[1] == ':' && memCHRs("NLFR", *s)) {
        n->what = *s;
        if (*s == 'R')
            n->kind = strEQ(s, "R:array") ? '@' : strEQ(s, "R:hash") ? '%' : '$';
        else if (memCHRs("$@%", s[2]))
            n->kind = s[2];
        if (*s == 'L' && len > 4) {
            const char *end = s + len;
            if (grok_atoUV(s + 4, &n->cv, &end) && *end == ':') {
                const char *stop = s + len;
                if (!grok_atoUV(end + 1, &n->targ, &stop)) n->cv = 0;
            }
            else n->cv = 0;
        }
    }
    sv_setiv(id, nnames);
    return nnames++;
}

SV *son_name_sv(int id) { return names[id].sv; }
bool son_name_is_index(int id) { return names[id].index; }

static int name_pv(pTHX_ const char *s) { return son_name(aTHX_ newSVpvn_flags(s, strlen(s), SVs_TEMP)); }

void
son_modsets_boot(pTHX)
{
    name_ids    = newHV();
    ANY_KEY         = name_pv(aTHX_ "*");
    ZERO        = name_pv(aTHX_ "0");
    UNKNOWN     = name_pv(aTHX_ "U");
    ARGS        = name_pv(aTHX_ "P");
    TOPIC       = name_pv(aTHX_ "N:$main::_");
    ERROR       = name_pv(aTHX_ "N:$main::@");
    MAIN_ARGS   = name_pv(aTHX_ "N:@main::_");
    R_SCALAR    = name_pv(aTHX_ "R:scalar");
    R_ARRAY     = name_pv(aTHX_ "R:array");
    R_HASH      = name_pv(aTHX_ "R:hash");
    keep_own    = gv_fetchpvs("SoN::FromOptree::ModSets::KEEP_OWN", GV_ADD, SVt_PV);
    sites       = son_map_new(aTHX);
    directs     = son_map_new(aTHX);
    summaries   = son_map_new(aTHX);
    reached     = son_map_new(aTHX);
    under       = son_map_new(aTHX);
    under_keep  = son_map_new(aTHX);
    under_all   = son_map_new(aTHX);
    referenceds = son_map_new(aTHX);
}

static void
push_store(pTHX_ son_stores *e, int loc, int key, bool reshape)
{
    son_store *s;
    if (e->n == e->cap) {
        e->cap = e->cap ? e->cap * 2 : 8;
        Renew(e->a, e->cap, son_store);
    }
    s = &e->a[e->n++];
    s->loc     = loc < 0 ? UNKNOWN : loc;
    s->key     = key;
    s->reshape = reshape;
    s->grows   = s->vivifies = FALSE;
}

static void
push_one(pTHX_ son_stores *e, const son_store *s)
{
    push_store(aTHX_ e, s->loc, s->key, s->reshape);
    e->a[e->n - 1].grows    = s->grows;
    e->a[e->n - 1].vivifies = s->vivifies;
}

/* --- what is still Perl: called by name --------------------------------- */

/* PKG::name($cv, ARG), a scalar; NULL when undef. (ARG NULL: none) */
SV *
son_ask_perl(pTHX_ const char *name, CV *cv, SV *arg, I32 flags)
{
    dSP;
    SV *got;
    PUSHMARK(SP);
    EXTEND(SP, 2);
    if (cv)  PUSHs(son_b_sv(aTHX_ (SV *)cv));
    if (arg) PUSHs(arg);
    PUTBACK;
    call_pv(name, G_SCALAR | flags);
    SPAGAIN;
    got = POPs;
    PUTBACK;
    return SvOK(got) ? got : NULL;
}

/* { pad index => 1 } for the sub's own variables a reference or a closure reaches */
static bool
is_referenced(pTHX_ CV *cv, PADOFFSET targ)
{
    HV *hv = (HV *)*son_map_at(aTHX_ referenceds, cv, NULL);
    char buf[32];
    SV **v;
    int len;
    if (!hv) {
        SV *got = son_ask_perl(aTHX_ "SoN::FromOptree::ModSets::_referenced", cv, NULL, 0);
        hv = (HV *)SvREFCNT_inc(SvRV(got));
        *son_map_at(aTHX_ referenceds, cv, NULL) = hv;
    }
    len = my_snprintf(buf, sizeof buf, "%" UVuf, (UV)targ);
    v = hv_fetch(hv, buf, len, 0);
    return v && SvTRUE(*v);
}

/* --- locations ----------------------------------------------------------- */

static void
cat_utf8(pTHX_ SV *sv, const char *s, STRLEN len, bool utf8)
{
    sv_catpvn_flags(sv, s, len, utf8 ? SV_CATUTF8 : SV_CATBYTES);
}

static void
cat_hek(pTHX_ SV *sv, HEK *hek)
{
    cat_utf8(aTHX_ sv, HEK_KEY(hek), HEK_LEN(hek), cBOOL(HEK_UTF8(hek)));
}

int
son_gv_loc(pTHX_ char sigil, GV *gv)
{
    SV *sv;
    if (!gv || !isGV_with_GP(gv))
        return -1;
    if (!GvSTASH(gv) || !HvNAME_HEK(GvSTASH(gv)))
        croak("Can't locate object method \"NAME\" via package \"B::SPECIAL\"");
    sv = newSVpvs_flags("N:", SVs_TEMP);
    sv_catpvn(sv, &sigil, 1);
    cat_hek(aTHX_ sv, HvNAME_HEK(GvSTASH(gv)));
    sv_catpvs(sv, "::");
    cat_hek(aTHX_ sv, GvNAME_HEK(gv));
    return son_name(aTHX_ sv);
}

/* (loc, own): a pad variable, by the pad that declares it */
/* _lex($cv, $targ) -> (loc, own): a pad variable, by the pad that declares it.
 * A capture is followed OUTSIDE to its declaration; a field or an `our` name is
 * not a lexical's storage. */
bool
son_lex(pTHX_ CV *cv, PADOFFSET targ, int *loc, bool *own)
{
    bool mine = TRUE;
    while (1) {
        PADNAME *pn = son_padname(aTHX_ cv, targ);
        const char *pv = pn ? PadnamePV(pn) : NULL;
        CV *out;
        SV *sv;
        if (!pv || !memCHRs("$@%", *pv) || PadnameLEN(pn) < 2)
            return FALSE;
        *own = FALSE;
        if (PadnameIsFIELD(pn)) {
            sv = newSVpvs_flags("F:", SVs_TEMP);
            cat_utf8(aTHX_ sv, pv, PadnameLEN(pn), TRUE);
            *loc = son_name(aTHX_ sv);
            return TRUE;
        }
        if (PadnameIsOUR(pn)) {
            HV *st = PadnameOURSTASH(pn);
            sv = newSVpvs_flags("N:", SVs_TEMP);
            sv_catpvn(sv, pv, 1);
            if (st) cat_hek(aTHX_ sv, HvNAME_HEK(st));
            else    sv_catpvs(sv, "main");
            sv_catpvs(sv, "::");
            cat_utf8(aTHX_ sv, pv + 1, PadnameLEN(pn) - 1, TRUE);
            *loc = son_name(aTHX_ sv);
            return TRUE;
        }
        out = CvOUTSIDE(cv);
        if (!PadnameOUTER(pn) || !PARENT_PAD_INDEX(pn) || !out || SvTYPE(out) != SVt_PVCV) {
            *own = mine && !PadnameOUTER(pn);
            *loc = son_name(aTHX_ sv_2mortal(newSVpvf("L:%c:%" UVuf ":%" UVuf, *pv, PTR2UV(cv), (UV)targ)));
            return TRUE;
        }
        targ = PARENT_PAD_INDEX(pn);
        cv   = out;
        mine = FALSE;
    }
}

SV *
son_sv_of(pTHX_ CV *cv, OP *o)
{
    SV *sv = op_class(o) == OPclass_SVOP ? cSVOPx(o)->op_sv : NULL;
    if ((!sv || SvIMMORTAL_INTERP(sv)) && o->op_targ)
        sv = son_pad_sv(aTHX_ cv, o->op_targ);
    return sv && !SvIMMORTAL_INTERP(sv) ? sv : NULL;
}

/* a constant's value as a key: its string, or its integer; '*' for neither */
static int
sv_key(pTHX_ SV *sv)
{
    /* (by what B gives its class: a B::NV has neither) */
    if (!sv || SvIMMORTAL_INTERP(sv) || SvTYPE(sv) == SVt_NULL || SvTYPE(sv) == SVt_NV || SvTYPE(sv) == SVt_INVLIST)
        return ANY_KEY;
    if (SvTYPE(sv) != SVt_IV && SvPOK(sv))
        return son_name(aTHX_ sv);
    if (SvTYPE(sv) == SVt_PV)
        return ANY_KEY;
    return son_name(aTHX_ sv_2mortal(newSViv(SvIV(sv))));
}

static int iv_key(pTHX_ IV iv) { return son_name(aTHX_ sv_2mortal(newSViv(iv))); }

int
son_const_key(pTHX_ CV *cv, OP *o)
{
    o = son_strip_null(o);
    return o && SON_IS(o, OP_CONST) ? sv_key(aTHX_ son_sv_of(aTHX_ cv, o)) : ANY_KEY;
}

/* where an aggregate op's container is: FALSE when nothing says; loc -1 when it
 * has no name; holder: the op yielding the reference, or NULL */
bool
son_container(pTHX_ CV *cv, OP *o, int *loc, OP **holder)
{
    OP *in;
    bool own, array;
    GV *gv;
    *loc = -1;
    *holder = NULL;
    o = son_strip_null(o);
    if (SON_IS(o, OP_PADAV) || SON_IS(o, OP_PADHV)) {
        if (!son_lex(aTHX_ cv, o->op_targ, loc, &own)) *loc = -1;
        return TRUE;
    }
    array = SON_IS(o, OP_RV2AV);
    if (!(array || SON_IS(o, OP_RV2HV)) || !SON_HAS_KIDS(o))
        return FALSE;
    in = son_strip_null(SON_FIRST(o));
    if (SON_IS(in, OP_GV)) {
        gv = son_op_gv(aTHX_ cv, in);
        *loc = son_gv_loc(aTHX_ array ? '@' : '%', gv);
        if (*loc == MAIN_ARGS) *loc = ARGS;
        return TRUE;
    }
    *loc = array ? R_ARRAY : R_HASH;
    *holder = in;
    return TRUE;
}

/* a multideref's levels, outermost first; the holder of the first reference */
void
son_mderef(pTHX_ CV *cv, OP *o, son_place *p)
{
    UNOP_AUX_item *items = cUNOP_AUXx(o)->op_aux;
    UV actions = items->uv;
    SSize_t cap = 0;
    p->l = NULL;
    p->n = 0;
    p->holder = -1;
    p->has_holder = FALSE;
#ifdef USE_ITHREADS
#  define ITEM_SV(i) son_pad_sv(aTHX_ cv, (i)->pad_offset)
#else
#  define ITEM_SV(i) UNOP_AUX_item_sv(i)
#endif
    while (1) {
        const int act = actions & MDEREF_ACTION_MASK;
        bool array, own;
        son_level *l;
        if (act == MDEREF_reload) {
            actions = (++items)->uv;
            continue;
        }
        if (p->n == cap) {
            cap = cap ? cap * 2 : 4;
            Renew(p->l, cap, son_level);
        }
        l = &p->l[p->n];
        array   = act < MDEREF_HV_pop_rv2hv_helem;
        l->kind = array ? 'a' : 'h';
        l->loc  = array ? R_ARRAY : R_HASH;
        l->key  = ANY_KEY;
        l->refd = -1;
        switch (act) {
        case MDEREF_AV_padav_aelem: case MDEREF_HV_padhv_helem:
            if (!son_lex(aTHX_ cv, (++items)->pad_offset, &l->loc, &own)) l->loc = UNKNOWN;
            break;
        case MDEREF_AV_gvav_aelem: case MDEREF_HV_gvhv_helem:
            ++items;
            l->loc = son_gv_loc(aTHX_ array ? '@' : '%', (GV *)ITEM_SV(items));
            if (l->loc < 0) l->loc = UNKNOWN;
            break;
        case MDEREF_AV_padsv_vivify_rv2av_aelem: case MDEREF_HV_padsv_vivify_rv2hv_helem:
            if (!son_lex(aTHX_ cv, (++items)->pad_offset, &p->holder, &own)) p->holder = -1;
            break;
        case MDEREF_AV_gvsv_vivify_rv2av_aelem: case MDEREF_HV_gvsv_vivify_rv2hv_helem:
            ++items;
            p->holder = son_gv_loc(aTHX_ '$', (GV *)ITEM_SV(items));
            break;
        }
        switch (actions & MDEREF_INDEX_MASK) {
        case MDEREF_INDEX_const:
            ++items;
            p->l[p->n].key = array ? iv_key(aTHX_ items->iv) : sv_key(aTHX_ ITEM_SV(items));
            break;
        case MDEREF_INDEX_padsv: case MDEREF_INDEX_gvsv:
            ++items;
            break;
        }
        p->n++;
        if (actions & MDEREF_FLAG_last)
            return;
        actions >>= MDEREF_SHIFT;
    }
}

/* --- stores -------------------------------------------------------------- */

/* a store into a pad variable: one the sub declares is seen by no caller,
 * unless a closure or a reference reaches it */
/* _lex_effects($cv, $targ, $reshape, $key) -> the effects of a store into a pad
 * variable. One the sub declares itself is a new one each call: seen by no
 * caller, unless a closure or a reference reaches it. */
static void
lex_effects(pTHX_ CV *cv, PADOFFSET targ, bool reshape, int key, son_stores *e)
{
    int loc;
    bool own;
    char kind;
    if (!son_lex(aTHX_ cv, targ, &loc, &own))
        return;
    if (!own || KEEP_OWN()) {
        push_store(aTHX_ e, loc, key, reshape);
        return;
    }
    if (!is_referenced(aTHX_ cv, targ))
        return;
    kind = names[loc].kind;
    push_store(aTHX_ e, loc, key, reshape);
    push_store(aTHX_ e, kind == '$' ? R_SCALAR : kind == '@' ? R_ARRAY : R_HASH, key, reshape);
}

static int signed_byte(const OP *o) { return o->op_private > 127 ? o->op_private - 256 : o->op_private; }

static OP *
kid(OP *o, int n)       /* (n -1: the last) */
{
    OP *k, *last = NULL;
    EACH_KID(o, k) {
        if (n-- == 0) return k;
        last = k;
    }
    return n < -1 ? last : NULL;
}

/* neither a pushmark nor an ex-op with nothing under it */
static bool is_real(const OP *o) { return !SON_IS(o, OP_PUSHMARK) && (!SON_IS(o, OP_NULL) || SON_HAS_KIDS(o)); }

static OP *
real_kid(OP *o, int n)
{
    OP *k;
    EACH_KID(o, k)
        if (is_real(k) && n-- == 0) return k;
    return NULL;
}

static bool
is_aggregate(const OP *o)
{
    return SON_IS(o, OP_PADAV) || SON_IS(o, OP_PADHV) || SON_IS(o, OP_RV2AV) || SON_IS(o, OP_RV2HV);
}

/* the effects of storing into an lvalue: the variable itself (for an aggregate
 * a reshape), or each of its elements */
/* _target_effects($cv, $op, $how) -> the effects of storing into $op, an lvalue:
 * $how 'whole' (the variable itself; for an aggregate a reshape) or 'elems'
 * (each of an aggregate's elements, as chomp(@a) or an argument does). */
void
son_target_effects(pTHX_ CV *cv, OP *o, bool whole, son_stores *e)
{
    int n, loc;
    OP *k, *holder, *t;
    if (!o)
        return;
    n = SON_IS(o, OP_NULL) && o->op_targ ? (int)o->op_targ : o->op_type;
    o = son_strip_null(o);
    if (SON_IS(o, OP_NULL)) {
        if (!SON_HAS_KIDS(o)) return;
    }
    else n = o->op_type;
    switch (n) {
    case OP_PUSHMARK: case OP_CONST: case OP_UNDEF: case OP_STUB: case OP_PADRANGE: case OP_NULL:
        return;
    case OP_LIST:
        EACH_KID(o, k) son_target_effects(aTHX_ cv, k, whole, e);
        return;
    case OP_COND_EXPR:
        son_target_effects(aTHX_ cv, kid(o, 1), whole, e);
        son_target_effects(aTHX_ cv, kid(o, 2), whole, e);
        return;
    case OP_PADSV: case OP_PADSV_STORE:
        lex_effects(aTHX_ cv, o->op_targ, FALSE, ANY_KEY, e);
        return;
    case OP_PADAV: case OP_PADHV:
        lex_effects(aTHX_ cv, o->op_targ, whole, ANY_KEY, e);
        return;
    case OP_GVSV: case OP_RV2SV:
        t = n == OP_GVSV ? o : son_strip_null(SON_FIRST(o));
        if (n == OP_GVSV || SON_IS(t, OP_GV))
            push_store(aTHX_ e, son_gv_loc(aTHX_ '$', son_op_gv(aTHX_ cv, t)), ANY_KEY, FALSE);
        else
            push_store(aTHX_ e, R_SCALAR, ANY_KEY, FALSE);
        return;
    case OP_RV2AV: case OP_RV2HV:
        son_container(aTHX_ cv, o, &loc, &holder);
        if (loc == ARGS && whole)           /* the sub's own @_ */
            return;
        push_store(aTHX_ e, loc, ANY_KEY, whole);
        return;
    case OP_AELEM: case OP_HELEM: {
        OP *c = kid(o, 0), *c0 = son_strip_null(c);
        const int key = son_const_key(aTHX_ cv, kid(o, 1));
        if (SON_IS(c0, OP_PADAV) || SON_IS(c0, OP_PADHV)) {
            lex_effects(aTHX_ cv, c0->op_targ, FALSE, key, e);
            return;
        }
        son_container(aTHX_ cv, c, &loc, &holder);
        push_store(aTHX_ e, loc, key, FALSE);
        return;
    }
    case OP_AELEMFAST:
        loc = son_gv_loc(aTHX_ '@', son_op_gv(aTHX_ cv, o));
        push_store(aTHX_ e, loc, iv_key(aTHX_ signed_byte(o)), FALSE);
        return;
    case OP_AELEMFAST_LEX: case OP_AELEMFASTLEX_STORE:
        lex_effects(aTHX_ cv, o->op_targ, FALSE, iv_key(aTHX_ signed_byte(o)), e);
        return;
    case OP_MULTIDEREF: {
        son_place p;
        son_mderef(aTHX_ cv, o, &p);
        push_store(aTHX_ e, p.l[p.n - 1].loc, p.l[p.n - 1].key, FALSE);
        Safefree(p.l);
        return;
    }
    case OP_ASLICE: case OP_HSLICE: case OP_KVASLICE: case OP_KVHSLICE:
        t = NULL;
        EACH_KID(o, k) if (is_aggregate(son_strip_null(k))) t = k;
        loc = -1;
        if (t) son_container(aTHX_ cv, t, &loc, &holder);
        push_store(aTHX_ e, loc, ANY_KEY, FALSE);
        return;
    case OP_AV2ARYLEN: {
        SSize_t i = e->n;
        son_target_effects(aTHX_ cv, kid(o, 0), TRUE, e);
        for (; i < e->n; i++) e->a[i].reshape = TRUE;
        return;
    }
    case OP_SUBSTR: case OP_VEC: case OP_POS:
        son_target_effects(aTHX_ cv, real_kid(o, n == OP_SUBSTR && (o->op_private & OPpSUBSTR_REPL_FIRST) ? 1 : 0), TRUE, e);
        return;
    }
    /* (an `s///r` that matches nothing is its target -- `$_` unbound: unknown) */
    if ((t = son_subst_r_target(o))) {
        if (t == o) push_store(aTHX_ e, UNKNOWN, ANY_KEY, FALSE);
        else        son_target_effects(aTHX_ cv, t, whole, e);
        return;
    }
    if (n == OP_ENTERSUB)                    /* an lvalue sub */
        push_store(aTHX_ e, UNKNOWN, ANY_KEY, FALSE);
}

/* what the op itself stores (not its kids) */
void
son_stores_of(pTHX_ CV *cv, OP *o, son_stores *e)
{
    const int n = o->op_type;
    const OPclass cl = op_class(o);
    OP *first = kid(o, 0), *last = kid(o, -1);
    const son_effect *row = son_effect_of(o);
    SSize_t i;
    switch (n) {
    case OP_SASSIGN:
        if (first && OpSIBLING(first) == last && first != last) {
            son_target_effects(aTHX_ cv, last, TRUE, e);
            return;
        }
        break;
    case OP_AASSIGN:
        son_target_effects(aTHX_ cv, last, TRUE, e);
        return;
    case OP_PADSV_STORE:
        lex_effects(aTHX_ cv, o->op_targ, FALSE, ANY_KEY, e);
        return;
    case OP_AELEMFASTLEX_STORE:
        lex_effects(aTHX_ cv, o->op_targ, FALSE, iv_key(aTHX_ signed_byte(o)), e);
        return;
    }
    if (o->op_targ && (o->op_private & OPpTARGET_MY) && (PL_opargs[n] & OA_TARGLEX))
        lex_effects(aTHX_ cv, o->op_targ, FALSE, ANY_KEY, e);
    switch (n) {
    case OP_PREINC: case OP_PREDEC: case OP_POSTINC: case OP_POSTDEC:
    case OP_I_PREINC: case OP_I_PREDEC: case OP_I_POSTINC: case OP_I_POSTDEC:
    case OP_ORASSIGN: case OP_ANDASSIGN: case OP_DORASSIGN:   /* (the store has only a value: a sassign of one kid) */
        son_target_effects(aTHX_ cv, first, TRUE, e);
    }
    /* op= (a PMOP's STACKED is its =~ target: subst is below, a match stores nothing) */
    if ((cl == OPclass_BINOP || cl == OPclass_LISTOP || cl == OPclass_LOOP) && (o->op_flags & OPf_STACKED) && n != OP_SASSIGN)
        son_target_effects(aTHX_ cv, first, TRUE, e);
    if (n == OP_MULTICONCAT && (o->op_flags & OPf_STACKED)) {
        son_target_effects(aTHX_ cv, last, TRUE, e);
        son_target_effects(aTHX_ cv, first, TRUE, e);
    }
    if ((n == OP_SUBST && !(cPMOPx(o)->op_pmflags & PMf_NONDESTRUCT)) || (n == OP_TRANS && !(o->op_private & OPpTRANS_IDENTICAL))) {
        PADNAME *pn;
        if (o->op_flags & OPf_STACKED)
            son_target_effects(aTHX_ cv, son_bound_target(o), TRUE, e);
        else if (o->op_targ && (pn = son_padname(aTHX_ cv, o->op_targ)) && PadnamePV(pn)
                 && *PadnamePV(pn) == '$' && PadnameLEN(pn) > 1)
            lex_effects(aTHX_ cv, o->op_targ, FALSE, ANY_KEY, e);
        else
            push_store(aTHX_ e, TOPIC, ANY_KEY, FALSE);
    }
    if (row->stores_operands) {
        OP *k = real_kid(o, 0);
        if (row->stores_operands == SON_STORES_ALL) {
            if (!k) push_store(aTHX_ e, TOPIC, ANY_KEY, FALSE);      /* chomp; */
            for (; k; k = OpSIBLING(k))
                if (is_real(k)) son_target_effects(aTHX_ cv, k, FALSE, e);
        }
        else son_target_effects(aTHX_ cv, row->stores_operands == SON_STORES_FIRST ? k : real_kid(o, 1), TRUE, e);
    }
    /* (a 4-argument substr stores its string, as its lvalue form does) */
    if (son_replaces_first(o))
        son_target_effects(aTHX_ cv, o, TRUE, e);
    i = e->n;
    switch (n) {
    /* An element of @_ read through, `$_[0]{k}`: an undef one is made a container. */
    case OP_AELEM: {
        const U8 deref = o->op_private & OPpDEREF;
        int loc;
        OP *holder;
        if (!(o->op_flags & OPf_MOD) || (deref != OPpDEREF_AV && deref != OPpDEREF_HV)) return;
        if (SON_IS(son_strip_null(first), OP_PADAV)) return;
        son_container(aTHX_ cv, first, &loc, &holder);
        if (loc == ARGS) {
            const int key = son_const_key(aTHX_ cv, kid(o, 1));
            if (!SvTRUE(son_ask_perl(aTHX_ "SoN::FromOptree::ModSets::may_be_given_undef", cv, son_name_sv(key), 0))) return;
            push_store(aTHX_ e, loc, key, FALSE);
            e->a[e->n - 1].vivifies = TRUE;
        }
        return;
    }
    /* The container's elements are moved, removed or replaced. */
    case OP_PUSH: case OP_UNSHIFT: case OP_POP: case OP_SHIFT: case OP_SPLICE:
        son_target_effects(aTHX_ cv, real_kid(o, 0), TRUE, e);
        for (; i < e->n; i++) {
            e->a[i].reshape = TRUE;
            if (n == OP_PUSH) e->a[i].grows = TRUE;
        }
        return;
    case OP_DELETE:                    /* (its element names its container; a slice's too) */
        son_target_effects(aTHX_ cv, first, TRUE, e);
        for (; i < e->n; i++) {
            e->a[i].reshape = TRUE;
            e->a[i].key = ANY_KEY;
        }
        return;
    case OP_UNDEF:
        son_target_effects(aTHX_ cv, first, TRUE, e);
        return;
    case OP_SORT:
        if (!(o->op_private & OPpSORT_INPLACE)) return;
        son_target_effects(aTHX_ cv, last, TRUE, e);
        for (; i < e->n; i++) e->a[i].reshape = TRUE;
        return;
    case OP_SPLIT:
        if (!(o->op_private & OPpSPLIT_ASSIGN)) return;
        if (o->op_private & OPpSPLIT_LEX) lex_effects(aTHX_ cv, o->op_targ, TRUE, ANY_KEY, e);
        else                              push_store(aTHX_ e, UNKNOWN, ANY_KEY, FALSE);
        return;
    case OP_ENTERTRY:                  /* (an eval clears it, or a die sets it) */
        push_store(aTHX_ e, ERROR, ANY_KEY, FALSE);
        return;
    }
}

/* --- calls --------------------------------------------------------------- */

bool
son_is_call(const OP *o)
{
    switch (o->op_type) {
    case OP_ENTERSUB: case OP_ENTEREVAL: case OP_REQUIRE: case OP_DOFILE: case OP_TIE: case OP_UNTIE: case OP_GOTO:
        return TRUE;
    }
    return FALSE;
}

bool
son_is_local(OP *o)
{
    if (SON_IS(o, OP_SASSIGN))
        o = son_strip_null(cBINOPx(o)->op_last);
    switch (o->op_type) {
    case OP_GVSV: case OP_RV2SV: case OP_RV2AV: case OP_RV2HV:
        return cBOOL(o->op_private & OPpLVAL_INTRO);
    }
    return FALSE;
}

/* a call's items: under its ex-list, or its own kids */
static OP *
call_items(OP *call)
{
    OP *k = SON_HAS_KIDS(call) ? SON_FIRST(call) : NULL;
    return k && !OpHAS_SIBLING(k) && SON_HAS_KIDS(k) ? SON_FIRST(k) : k;
}

/* the argument ops: no pushmark, no cv */
static void
call_args(pTHX_ OP *call, son_ops *l)
{
    OP *k;
    for (k = call_items(call); k && OpHAS_SIBLING(k); k = OpSIBLING(k))
        if (!SON_IS(k, OP_PUSHMARK)) son_push_op(aTHX_ l, k);
}

static bool
one_callee(pTHX_ son_site *s, CV *cv, bool shares)
{
    if (!cv || SvTYPE(cv) < SVt_PVCV || SvTYPE(cv) > SVt_PVFM)
        return FALSE;
    Newx(s->cvs, 1, CV *);
    s->cvs[0] = cv;
    s->ncvs = 1;
    s->shares = shares;
    return TRUE;
}

static bool
method_callees(pTHX_ CV *cv, OP *c, OP *items, son_site *s)
{
    SV *sv = cMETHOPx(c)->op_u.op_meth_sv, **got;
    const char *name, *p;
    STRLEN len;
    HV *by;
    AV *subs;
    OP *inv;
    bool plain;
    SSize_t i;
    if ((!sv || SvIMMORTAL_INTERP(sv)) && c->op_targ)
        sv = son_pad_sv(aTHX_ cv, c->op_targ);
    if (!sv || !SvPOK(sv))
        return FALSE;
    name = SvPV(sv, len);
    plain = SON_IS(c, OP_METHOD_NAMED);
    for (p = name + len - 2; p >= name; p--)
        if (p[0] == ':' && p[1] == ':') {
            plain = FALSE;
            len -= p + 2 - name;
            name = p + 2;
            break;
        }
    by   = (HV *)SvRV(son_ask_perl(aTHX_ "SoN::FromOptree::ModSets::_user_subs", NULL, NULL, 0));
    got  = hv_fetch(by, name, SvUTF8(sv) ? -(I32)len : (I32)len, 0);
    subs = got && SvROK(*got) ? (AV *)SvRV(*got) : NULL;
    /* (`$self->m` in a method of a closed feature class reaches that class's m alone) */
    for (inv = items; inv && SON_IS(inv, OP_PUSHMARK); inv = OpSIBLING(inv))
        ;
    inv = son_strip_null(inv);
    if (plain && subs && inv && inv != c && SON_IS(inv, OP_PADSV)) {
        PADNAME *pn = son_padname(aTHX_ cv, inv->op_targ);
        GV *gv = CvGV(cv);
        if (pn && PadnamePV(pn) && strEQ(PadnamePV(pn), "$self") && gv && GvSTASH(gv) && HvNAME_HEK(GvSTASH(gv))
            && HvSTASH_IS_CLASS(GvSTASH(gv))) {
            dSP;
            SV *closed;
            PUSHMARK(SP);
            EXTEND(SP, 2);
            PUSHs(sv_2mortal(newSVhek(HvNAME_HEK(GvSTASH(gv)))));
            PUSHs(newSVpvn_flags(name, len, SVs_TEMP | (SvUTF8(sv) ? SVf_UTF8 : 0)));
            PUTBACK;
            call_pv("SoN::FromOptree::ModSets::closed_method", G_SCALAR);
            SPAGAIN;
            closed = POPs;
            PUTBACK;
            if (SvOK(closed))
                for (i = 0; i < av_count(subs); i++) {
                    CV *one = (CV *)son_sv(aTHX_ AvARRAY(subs)[i]);
                    GV *g = CvGV(one);
                    SV *is;
                    if (!g || !GvSTASH(g) || !HvNAME_HEK(GvSTASH(g))) continue;
                    is = sv_2mortal(newSVhek(HvNAME_HEK(GvSTASH(g))));
                    sv_catpvs(is, "::");
                    cat_hek(aTHX_ is, GvNAME_HEK(g));
                    if (sv_eq(is, closed)) return one_callee(aTHX_ s, one, FALSE);
                }
        }
    }
    if (subs && av_count(subs)) {
        s->ncvs = av_count(subs);
        Newx(s->cvs, s->ncvs, CV *);
        for (i = 0; i < s->ncvs; i++) s->cvs[i] = (CV *)son_sv(aTHX_ AvARRAY(subs)[i]);
        return TRUE;
    }
    /* Methods every object has that store nothing of the program's. */
    return (len == 3 && (memEQ(name, "isa", 3) || memEQ(name, "can", 3))) || (len == 4 && memEQ(name, "DOES", 4))
        || (len == 7 && memEQ(name, "VERSION", 7));
}

/* the subs a call may reach; FALSE for one that cannot be resolved */
/* _callees($cv, $entersub) -> (\@cvs, $shares_args) or () for a call that
 * cannot be resolved: a named sub, a method by its name (every sub of that
 * name), a code ref held by a lexical stored once with `\&name` or `sub {...}`. */
bool
son_callees(pTHX_ CV *cv, OP *call, son_site *s)
{
    OP *items = SON_HAS_KIDS(call) ? SON_FIRST(call) : NULL, *c, *in = NULL;
    SV *got;
    CV *code;
    const bool shares = (call->op_private & OPpENTERSUB_AMPER) && !(call->op_flags & OPf_STACKED);
    if (items && !OpHAS_SIBLING(items) && SON_IS(items, OP_NULL))
        items = SON_HAS_KIDS(items) ? SON_FIRST(items) : NULL;
    if (!items)
        return FALSE;
    for (c = items; OpHAS_SIBLING(c); c = OpSIBLING(c))
        ;
    c = son_strip_null(c);
    if (SON_IS(c, OP_RV2CV))
        in = son_strip_null(SON_FIRST(c));
    switch (c->op_type) {
    case OP_METHOD_NAMED: case OP_METHOD_SUPER: case OP_METHOD_REDIR: case OP_METHOD_REDIR_SUPER:
        s->method = TRUE;
        return method_callees(aTHX_ cv, c, items, s);
    case OP_PADCV:         /* A LEXICAL SUB (`my sub f`) */
        got  = son_ask_perl(aTHX_ "SoN::FromOptree::_anoncode_cv", cv, son_b_op(aTHX_ c), G_EVAL);
        code = got ? (CV *)son_sv(aTHX_ got) : NULL;
        return code && SvTYPE(code) == SVt_PVCV && son_root(aTHX_ code) && one_callee(aTHX_ s, code, shares);
    }
    if (SON_IS(c, OP_GV) || (in && SON_IS(in, OP_GV)))
        return one_callee(aTHX_ s, son_gv_cv(aTHX_ son_op_gv(aTHX_ cv, in ? in : c)), shares);
    /* A CODE REF in a lexical the sub stores once, with a sub it names. */
    if (SON_IS(c, OP_PADSV) || (in && SON_IS(in, OP_PADSV))) {
        got = son_ask_perl(aTHX_ "SoN::FromOptree::ModSets::_code_ref_of", cv, sv_2mortal(newSVuv((in ? in : c)->op_targ)), 0);
        return got && one_callee(aTHX_ s, (CV *)son_sv(aTHX_ got), shares);
    }
    return FALSE;
}

son_site *
son_site_of(pTHX_ CV *cv, OP *o)
{
    son_site *s = (son_site *)*son_map_at(aTHX_ sites, cv, o);
    if (s)
        return s;
    Newxz(s, 1, son_site);
    if (SON_IS(o, OP_GOTO)) {           /* goto &sub shares @_ */
        OP *k = kid(o, 0), *g = NULL;
        son_ops l = { NULL, 0, 0 };
        SSize_t i, n = 0;
        son_subtree_ops(aTHX_ k, &l);
        for (i = 0; i < l.n; i++)
            if (SON_IS(l.a[i], OP_GV)) { g = l.a[i]; n++; }
        Safefree(l.a);
        s->unknown  = !(n == 1 && one_callee(aTHX_ s, son_gv_cv(aTHX_ son_op_gv(aTHX_ cv, g)), TRUE));
    }
    else if (!SON_IS(o, OP_ENTERSUB) || !son_callees(aTHX_ cv, o, s))
        s->unknown = TRUE;
    else {
            call_args(aTHX_ o, &s->args);
    }
    *son_map_at(aTHX_ sites, cv, o) = s;
    return s;
}

/* a call whose subs are all known and none :lvalue: perl hands on copies */
bool
son_returns_copies(pTHX_ CV *cv, OP *o)
{
    son_site s;
    SSize_t i;
    bool copies;
    o = son_strip_null(o);
    if (!SON_IS(o, OP_ENTERSUB))
        return FALSE;
    Zero(&s, 1, son_site);
    copies = son_callees(aTHX_ cv, o, &s) && s.ncvs;
    for (i = 0; i < s.ncvs; i++)
        if (CvFLAGS(s.cvs[i]) & CVf_LVALUE) copies = FALSE;
    Safefree(s.cvs);
    return copies;
}

/* --- a sub's effects ------------------------------------------------------ */

typedef struct { son_stores effects; son_site **sites; SSize_t nsites, sites_cap; } direct_t;

/* (a set of locations; a sub stores few) */
typedef struct { int *a; SSize_t n, cap; } locs_t;
static bool
has_loc(const locs_t *s, int loc)
{
    SSize_t i;
    for (i = 0; i < s->n; i++) if (s->a[i] == loc) return TRUE;
    return FALSE;
}
static void
add_loc(pTHX_ locs_t *s, int loc)
{
    if (has_loc(s, loc)) return;
    if (s->n == s->cap) {
        s->cap = s->cap ? s->cap * 2 : 16;
        Renew(s->a, s->cap, int);
    }
    s->a[s->n++] = loc;
}

/* a foreach, map or grep whose iterator is stored: each element of its list is
 * the iterator in turn */
static void
alias_loops(pTHX_ CV *cv, const son_ops *loops, const locs_t *stored, son_stores *e)
{
    SSize_t i;
    for (i = 0; i < loops->n; i++) {
        OP *o = loops->a[i], *k, *list = NULL;
        int loc = TOPIC;
        bool own, skip = FALSE;
        if (SON_IS(o, OP_ENTERITER)) {
            if (o->op_targ) {
                if (!son_lex(aTHX_ cv, o->op_targ, &loc, &own)) loc = -1;
            }
            else
                EACH_KID(o, k)
                    if (SON_IS(son_strip_null(k), OP_GV)) {
                        loc = son_gv_loc(aTHX_ '$', son_op_gv(aTHX_ cv, son_strip_null(k)));
                        break;
                    }
            EACH_KID(o, k)
                if ((SON_IS(k, OP_NULL) && SON_HAS_KIDS(k)) || SON_IS(k, OP_LIST)) {
                    list = SON_HAS_KIDS(k) ? SON_FIRST(k) : NULL;
                    break;
                }
        }
        else {
            list = kid(o, 0);
            skip = TRUE;            /* (the first is the block) */
        }
        if (loc < 0 || !has_loc(stored, loc))
            continue;
        for (k = list; k; k = OpSIBLING(k)) {
            if (SON_IS(k, OP_PUSHMARK)) continue;
            if (skip) { skip = FALSE; continue; }
            if (!son_returns_copies(aTHX_ cv, k)) son_target_effects(aTHX_ cv, k, FALSE, e);
        }
    }
}

/* an op's own stores onto e, and what alias_loops asks of them */
static void
note_op(pTHX_ CV *cv, OP *o, son_stores *e, locs_t *stored, son_ops *loops)
{
    SSize_t i = e->n;
    son_stores_of(aTHX_ cv, o, e);
    for (; i < e->n; i++) add_loc(aTHX_ stored, e->a[i].loc);
    /* (an own lexical's store has no effect outside, but a loop it iterates may) */
    if ((SON_IS(o, OP_PADSV) || SON_IS(o, OP_PADSV_STORE)) && (o->op_flags & OPf_MOD)) {
        int loc;
        bool own;
        if (son_lex(aTHX_ cv, o->op_targ, &loc, &own)) add_loc(aTHX_ stored, loc);
    }
    if (SON_IS(o, OP_ENTERITER) || SON_IS(o, OP_MAPSTART) || SON_IS(o, OP_GREPSTART))
        son_push_op(aTHX_ loops, o);
}

/* what the sub's own ops store, and its calls */
static direct_t *
direct(pTHX_ CV *cv)
{
    direct_t *d = (direct_t *)*son_map_at(aTHX_ directs, cv, NULL);
    son_ops ops = { NULL, 0, 0 }, loops = { NULL, 0, 0 };
    locs_t stored = { NULL, 0, 0 };
    SSize_t i, j, k;
    if (d)
        return d;
    Newxz(d, 1, direct_t);
    WITHOUT_KEEP_OWN;                    /* (kept for every caller, whichever asks first) */
    son_subtree_ops(aTHX_ son_root(aTHX_ cv), &ops);
    for (i = 0; i < ops.n; i++) {
        OP *o = ops.a[i];
        son_site *s;
        note_op(aTHX_ cv, o, &d->effects, &stored, &loops);
        if (!son_is_call(o))
            continue;
        s = son_site_of(aTHX_ cv, o);
        if (d->nsites == d->sites_cap) {
            d->sites_cap = d->sites_cap ? d->sites_cap * 2 : 8;
            Renew(d->sites, d->sites_cap, son_site *);
        }
        d->sites[d->nsites++] = s;
        /* (an iterator handed to a call may be stored by it) */
        for (j = 0; j < s->args.n; j++) {
            OP *a = son_strip_null(s->args.a[j]);
            int loc;
            bool own;
            if (SON_IS(a, OP_PADSV)) {
                if (son_lex(aTHX_ cv, a->op_targ, &loc, &own)) add_loc(aTHX_ &stored, loc);
            }
            else if (SON_IS(a, OP_GVSV) || SON_IS(a, OP_RV2SV)) {
                son_stores e = { NULL, 0, 0, NULL };
                son_target_effects(aTHX_ cv, a, TRUE, &e);
                for (k = 0; k < e.n; k++) add_loc(aTHX_ &stored, e.a[k].loc);
                Safefree(e.a);
            }
        }
    }
    alias_loops(aTHX_ cv, &loops, &stored, &d->effects);
    LEAVE;
    Safefree(ops.a);
    Safefree(loops.a);
    Safefree(stored.a);
    *son_map_at(aTHX_ directs, cv, NULL) = d;
    return d;
}

/* An effect's number: a set of effects is a string of bits, joined with |. */
static son_store *effects;
static SV **effect_keys;          /* what a summary is sorted by */
static SV **effect_refs;          /* each as perl sees it: one hash, for good (its values read-only) */
static son_map *effect_of_hv;     /* that hash -> its number + 1 */
static int neffects, effects_cap;
static HV *effect_ids;

static SV *
effect_ref(pTHX_ const son_store *e)
{
    HV *hv = newHV();
    SV *ref = newRV_noinc((SV *)hv);
#define PUT(k, v) SvREADONLY_on(*hv_stores(hv, k, v))
    PUT("loc", newSVsv(son_name_sv(e->loc)));
    PUT("key", newSVsv(son_name_sv(e->key)));
    PUT("reshape", newSViv(e->reshape));
    if (e->grows) PUT("grows", newSViv(1));
    if (e->vivifies) PUT("vivifies", newSViv(1));
#undef PUT
    SvREADONLY_on(ref);
    return ref;
}

static int
effect_no(pTHX_ const son_store *e)
{
    struct { int loc, key, how; } k = { e->loc, e->key, e->reshape | e->grows << 1 | e->vivifies << 2 };
    SV *id;
    if (!effect_ids) {
        effect_ids   = newHV();
        effect_of_hv = son_map_new(aTHX);
    }
    id = *hv_fetch(effect_ids, (const char *)&k, sizeof k, 1);
    if (!SvOK(id)) {
        if (neffects == effects_cap) {
            effects_cap = effects_cap ? effects_cap * 2 : 1024;
            Renew(effects, effects_cap, son_store);
            Renew(effect_keys, effects_cap, SV *);
            Renew(effect_refs, effects_cap, SV *);
        }
        effects[neffects] = *e;
        effect_keys[neffects] = newSVpvf("%" SVf "\t%" SVf "\t%d\t%d\t%d", SVfARG(son_name_sv(e->loc)), SVfARG(son_name_sv(e->key)), e->reshape, e->grows, e->vivifies);
        effect_refs[neffects] = effect_ref(aTHX_ e);
        *son_map_at(aTHX_ effect_of_hv, SvRV(effect_refs[neffects]), NULL) = INT2PTR(void *, (IV)neffects + 1);
        sv_setiv(id, neffects++);
    }
    return (int)SvIVX(id);
}

typedef struct { UV *w; int n; } bits_t;       /* what a sub may store, transitively */
#define BITS ((int)(sizeof(UV) * 8))

static bool
add_bit(pTHX_ bits_t *b, int i)
{
    const UV bit = (UV)1 << (i % BITS);
    if (i / BITS >= b->n) {
        const int n = i / BITS + 8;
        Renew(b->w, n, UV);
        Zero(b->w + b->n, n - b->n, UV);
        b->n = n;
    }
    if (b->w[i / BITS] & bit) return FALSE;
    b->w[i / BITS] |= bit;
    return TRUE;
}

struct call;
typedef struct {
    CV *cv;
    bits_t set;                 /* its effects, but through its own arguments */
    bits_t args;                /* and those (P) */
    bool waiting;
    struct call *calls;         /* the calls of it */
} reach_t;
typedef struct call {
    reach_t *by;
    son_site *site;
    char *handed;               /* how far its arguments' effects are its caller's already, a to_args (one a call, not a callee) */
    struct call *next;
} call_t;

static bool
add_effects(pTHX_ reach_t *r, const son_stores *e)
{
    bool grew = FALSE;
    SSize_t i;
    for (i = 0; i < e->n; i++)
        if (add_bit(aTHX_ e->a[i].loc == ARGS ? &r->args : &r->set, effect_no(aTHX_ &e->a[i]))) grew = TRUE;
    return grew;
}

/* What an effect of a callee does to the call's arguments. (An invocant is
 * never undef, so no method makes a container of its $_[0].) */
enum { ARGS_KEPT, ARGS_VIVIFIED, ARGS_STORED } ;
static char
to_args(const son_site *site, const son_store *e)
{
    if (e->loc != ARGS || (e->vivifies && site->method && e->key == ZERO)) return ARGS_KEPT;
    return e->vivifies ? ARGS_VIVIFIED : ARGS_STORED;
}
static char
sub_to_args(pTHX_ const son_site *site, CV *cv)
{
    const son_stores *sum = son_summary(aTHX_ cv);
    char how = ARGS_KEPT, h;
    SSize_t j;
    for (j = 0; j < sum->n; j++)
        if ((h = to_args(site, &sum->a[j])) > how) how = h;
    return how;
}
/* the call's arguments stored so, in cv's terms */
static void
args_effects(pTHX_ CV *cv, const son_site *site, char how, son_stores *e)
{
    SSize_t j = e->n, i;
    for (i = 0; i < site->args.n; i++) son_target_effects(aTHX_ cv, site->args.a[i], FALSE, e);
    if (site->shares) push_store(aTHX_ e, ARGS, ANY_KEY, FALSE);
    if (how == ARGS_VIVIFIED)
        for (; j < e->n; j++) e->a[j].vivifies = TRUE;
}

/* A callee's effects go to its caller whole, but P: that is what the call's
 * arguments are, in the caller's terms, once a call. -> did the caller's grow? */
static bool
hand_on(pTHX_ reach_t *to, const son_site *site, char *handed, const reach_t *from)
{
    bool grew = FALSE;
    char how = ARGS_KEPT, h;
    int i;
    for (i = 0; i < from->set.n; i++) {
        UV w = from->set.w[i];
        if (i < to->set.n) w &= ~to->set.w[i];
        for (; w; w &= w - 1)
            if (add_bit(aTHX_ &to->set, i * BITS + (int)lsbit_pos(w))) grew = TRUE;
    }
    for (i = 0; i < from->args.n * BITS; i++)
        if ((from->args.w[i / BITS] >> (i % BITS) & 1) && (h = to_args(site, &effects[i])) > how) how = h;
    if (how > *handed) {
        son_stores e = { NULL, 0, 0, NULL };
        *handed = how;
        args_effects(aTHX_ to->cv, site, how, &e);
        if (add_effects(aTHX_ to, &e)) grew = TRUE;
        Safefree(e.a);
    }
    return grew;
}

/* what a call of cv may store, transitively: a fixpoint over every sub
 * reachable from it that is not known yet */
static reach_t *
reaches(pTHX_ CV *cv)
{
    reach_t *r = (reach_t *)*son_map_at(aTHX_ reached, cv, NULL), **subs = NULL, **grown = NULL;
    SSize_t n = 0, cap = 0, i, j, k, head, tail;
    son_map *here;
    call_t *made = NULL;
    if (r)
        return r;
    here = son_map_new(aTHX);
#define SEE(c) STMT_START { \
        if (!*son_map_at(aTHX_ reached, (c), NULL) && !*son_map_at(aTHX_ here, (c), NULL)) { \
            Newxz(r, 1, reach_t); \
            r->cv = (c); \
            *son_map_at(aTHX_ here, (c), NULL) = r; \
            if (n == cap) { cap = cap ? cap * 2 : 32; Renew(subs, cap, reach_t *); } \
            subs[n++] = r; \
        } } STMT_END
    SEE(cv);
    for (i = 0; i < n; i++) {
        const direct_t *d = direct(aTHX_ subs[i]->cv);
        for (j = 0; j < d->nsites; j++)
            for (k = 0; k < d->sites[j]->ncvs; k++) SEE(d->sites[j]->cvs[k]);
    }
#undef SEE
    for (i = 0; i < n; i++) add_effects(aTHX_ subs[i], &direct(aTHX_ subs[i]->cv)->effects);
    for (i = 0; i < n; i++) {
        const direct_t *d = direct(aTHX_ subs[i]->cv);
        for (j = 0; j < d->nsites; j++) {
            son_site *s = d->sites[j];
            char *handed;
            if (s->unknown) {
                son_store u = { UNKNOWN, ANY_KEY, FALSE, FALSE, FALSE };
                add_bit(aTHX_ &subs[i]->set, effect_no(aTHX_ &u));
                continue;
            }
            if (!s->ncvs) continue;
            handed = SvPVX(sv_2mortal(newSVpvs("")));   /* one zero byte, freed with the caller's temps */
            for (k = 0; k < s->ncvs; k++) {
                const reach_t *known = (reach_t *)*son_map_at(aTHX_ reached, s->cvs[k], NULL);
                call_t *c;
                if (known) {
                    hand_on(aTHX_ subs[i], s, handed, known);
                    continue;
                }
                r = (reach_t *)*son_map_at(aTHX_ here, s->cvs[k], NULL);
                Newx(c, 1, call_t);
                c->by     = subs[i];
                c->site   = s;
                c->handed = handed;
                c->next   = r->calls;
                r->calls  = c;
            }
        }
    }
    /* (a ring: each sub waits in it once at most) */
    Newx(grown, n + 1, reach_t *);
    for (i = 0; i < n; i++) {
        grown[i] = subs[i];
        subs[i]->waiting = TRUE;
    }
    for (head = 0, tail = n; head != tail; head = (head + 1) % (n + 1)) {
        reach_t *from = grown[head];
        call_t *c;
        from->waiting = FALSE;
        for (c = from->calls; c; c = c->next)
            if (hand_on(aTHX_ c->by, c->site, c->handed, from) && !c->by->waiting) {
                c->by->waiting = TRUE;
                grown[tail] = c->by;
                tail = (tail + 1) % (n + 1);
            }
    }
    for (i = 0; i < n; i++) {
        while ((made = subs[i]->calls)) {
            subs[i]->calls = made->next;
            Safefree(made);
        }
        *son_map_at(aTHX_ reached, subs[i]->cv, NULL) = subs[i];
    }
    Safefree(subs);
    Safefree(grown);
    son_map_free(aTHX_ here);
    return (reach_t *)*son_map_at(aTHX_ reached, cv, NULL);
}

static int
by_key(const void *a, const void *b)
{
    dTHX;
    return sv_cmp(effect_keys[*(const int *)a], effect_keys[*(const int *)b]);
}

/* what a call of cv may store, transitively, in the order of its spelling */
son_stores *
son_summary(pTHX_ CV *cv)
{
    son_stores *e = (son_stores *)*son_map_at(aTHX_ summaries, cv, NULL);
    const reach_t *r;
    int *nos, n = 0, i;
    if (e)
        return e;
    r = reaches(aTHX_ cv);
    Newx(nos, neffects + 1, int);
    for (i = 0; i < neffects; i++)
        if ((i / BITS < r->set.n && r->set.w[i / BITS] >> (i % BITS) & 1) || (i / BITS < r->args.n && r->args.w[i / BITS] >> (i % BITS) & 1))
            nos[n++] = i;
    qsort(nos, n, sizeof *nos, by_key);
    Newxz(e, 1, son_stores);
    Newx(e->a, n + 1, son_store);
    e->cap = n + 1;
    for (i = 0; i < n; i++) e->a[e->n++] = effects[nos[i]];
    Safefree(nos);
    *son_map_at(aTHX_ summaries, cv, NULL) = e;
    return e;
}

/* a call's effects in its caller's terms: what each callee may store, its
 * argument stores onto the arguments */
static void
site_effects(pTHX_ CV *cv, const son_site *s, son_stores *e)
{
    char how = ARGS_KEPT, h;
    SSize_t i, j;
    if (s->unknown) {
        push_store(aTHX_ e, UNKNOWN, ANY_KEY, FALSE);
        return;
    }
    for (i = 0; i < s->ncvs; i++) {
        const son_stores *sum = son_summary(aTHX_ s->cvs[i]);
        for (j = 0; j < sum->n; j++)
            if (sum->a[j].loc != ARGS) push_one(aTHX_ e, &sum->a[j]);
        if ((h = sub_to_args(aTHX_ s, s->cvs[i])) > how) how = h;
    }
    if (how) args_effects(aTHX_ cv, s, how, e);
}

/* the effects of the calls under o, in cv's terms (not the stores o makes
 * itself, nor a sub it only makes) */
son_stores *
son_op_effects(pTHX_ CV *cv, OP *o)
{
    son_map *m = KEEP_OWN() ? under_keep : under;
    son_stores *e = (son_stores *)*son_map_at(aTHX_ m, cv, o);
    son_ops ops = { NULL, 0, 0 };
    SSize_t i, j;
    if (e)
        return e;
    Newxz(e, 1, son_stores);
    son_subtree_ops(aTHX_ o, &ops);
    for (i = 0; i < ops.n; i++) {
        const son_site *s;
        if (!son_is_call(ops.a[i])) continue;
        s = son_site_of(aTHX_ cv, ops.a[i]);
        /* (the callees' own terms: before KEEP_OWN is set) */
        for (j = 0; j < s->ncvs; j++) son_summary(aTHX_ s->cvs[j]);
        WITH_KEEP_OWN;
        site_effects(aTHX_ cv, s, e);
        LEAVE;
    }
    Safefree(ops.a);
    *son_map_at(aTHX_ m, cv, o) = e;
    return e;
}

/* what the subs a call may run store but through the arguments it hands them */
/* callee_effects($cv, $call) -> what the subs $call may run store but through
 * the arguments it hands them (a store through @_ is into the place the call
 * passes: op_effects counts it, this does not). */
void
son_callee_effects(pTHX_ CV *cv, OP *o, son_stores *e)
{
    const son_site *s = son_site_of(aTHX_ cv, o);
    SSize_t i, j;
    if (s->unknown) push_store(aTHX_ e, UNKNOWN, ANY_KEY, FALSE);
    for (i = 0; i < s->ncvs; i++) {
        const son_stores *sum = son_summary(aTHX_ s->cvs[i]);
        for (j = 0; j < sum->n; j++)
            if (sum->a[j].loc != ARGS) push_one(aTHX_ e, &sum->a[j]);
    }
    if (s->shares) push_store(aTHX_ e, ARGS, ANY_KEY, FALSE);
}

/* what o's subtree may store, in cv's terms: its own ops' stores, a loop's
 * writes through its iterator into its list, and its calls' */
/* subtree_effects($cv, $op) -> what $op's subtree may store, in $cv's terms:
 * its own ops' stores, a foreach, map or grep's writes through its iterator
 * into its list, and its calls' (audit 2, K7). */
son_stores *
son_subtree_effects(pTHX_ CV *cv, OP *o)
{
    son_stores *e = (son_stores *)*son_map_at(aTHX_ under_all, cv, o);
    const son_stores *calls;
    son_ops ops = { NULL, 0, 0 }, loops = { NULL, 0, 0 };
    locs_t stored = { NULL, 0, 0 };
    SSize_t i;
    if (e)
        return e;
    Newxz(e, 1, son_stores);
    WITH_KEEP_OWN;
    son_subtree_ops(aTHX_ o, &ops);
    for (i = 0; i < ops.n; i++) note_op(aTHX_ cv, ops.a[i], e, &stored, &loops);
    alias_loops(aTHX_ cv, &loops, &stored, e);
    calls = son_op_effects(aTHX_ cv, o);
    for (i = 0; i < calls->n; i++) push_one(aTHX_ e, &calls->a[i]);
    LEAVE;
    Safefree(ops.a);
    Safefree(loops.a);
    Safefree(stored.a);
    *son_map_at(aTHX_ under_all, cv, o) = e;
    return e;
}

/* what o's subtree's own ops store, by name: no call's, no loop's through its iterator */
void
son_own_effects(pTHX_ CV *cv, OP *o, son_stores *e)
{
    son_ops ops = { NULL, 0, 0 };
    SSize_t i;
    WITH_KEEP_OWN;
    son_subtree_ops(aTHX_ o, &ops);
    for (i = 0; i < ops.n; i++) son_stores_of(aTHX_ cv, ops.a[i], e);
    LEAVE;
    Safefree(ops.a);
}

/* how many of o's own stores are into the variable key names: 'p<pad index>'
 * or 'g<sigil><stash>::<name>' */
/* stores_var($cv, $op, $key) -> true when $op itself stores the variable
 * $key names: 'p<pad index>' or 'g<sigil><stash>::<name>' (as
 * SoN::FromOptree::_reread_alias_operand_stored_later spells it). */
IV
son_stores_var(pTHX_ CV *cv, OP *o, SV *key)
{
    STRLEN len;
    const char *s = SvPV(key, len);
    const char *end = s + len;
    son_stores e = { NULL, 0, 0, NULL };
    IV n = 0;
    SSize_t i;
    UV targ;
    int loc;
    bool own;
    if (len > 1 && *s == 'p' && grok_atoUV(s + 1, &targ, &end) && end == s + len) {
        if (!son_lex(aTHX_ cv, targ, &loc, &own)) return 0;
    }
    else if (len > 1 && *s == 'g') {
        SV *name = newSVpvs_flags("N:", SVs_TEMP);
        cat_utf8(aTHX_ name, s + 1, len - 1, cBOOL(SvUTF8(key)));
        loc = son_name(aTHX_ name);
    }
    else return 0;
    WITH_KEEP_OWN;
    son_stores_of(aTHX_ cv, o, &e);
    LEAVE;
    for (i = 0; i < e.n; i++)
        if (e.a[i].loc == loc) n++;
    Safefree(e.a);
    return n;
}

/* how many subs the call reaches store through their arguments ($_[N], aliases) */
IV
son_call_stores_through_args(pTHX_ CV *cv, OP *o)
{
    son_site s;
    IV n = 0;
    SSize_t i;
    Zero(&s, 1, son_site);
    if (son_callees(aTHX_ cv, o, &s))
        for (i = 0; i < s.ncvs; i++) n += sub_to_args(aTHX_ &s, s.cvs[i]) != ARGS_KEPT;
    Safefree(s.cvs);
    return n;
}

/* a method call a sub of whose name may store its $_[0], a `my` scalar here,
 * which the wire passes as a value */
/* stores_invocant($cv, $call) -> true for a method call a sub of whose name
 * may store its $_[0] -- the caller's invocant variable, which the wire passes
 * as a value (final audit 2026-11-24, class H). (Moving @_, a shift, is no
 * store; nor is a store through the invocant, `$_[0]{k} = 1`.) */
bool
son_stores_invocant(pTHX_ CV *cv, OP *o)
{
    OP *k = call_items(o), *inv = NULL;
    son_site s;
    bool yes = FALSE;
    SSize_t i, j;
    for (; k && OpHAS_SIBLING(k); k = OpSIBLING(k))
        if (!inv && !SON_IS(k, OP_PUSHMARK)) inv = k;
    if (!k || !inv || !strnEQ(SON_NAME(son_strip_null(k)), "method", 6) || !SON_IS(son_strip_null(inv), OP_PADSV))
        return FALSE;
    Zero(&s, 1, son_site);
    if (son_callees(aTHX_ cv, o, &s))
        for (i = 0; i < s.ncvs && !yes; i++) {
            const son_stores *sum = son_summary(aTHX_ s.cvs[i]);
            for (j = 0; j < sum->n; j++)
                if (to_args(&s, &sum->a[j]) && !sum->a[j].reshape && (sum->a[j].key == ANY_KEY || sum->a[j].key == ZERO)) yes = TRUE;
        }
    Safefree(s.cvs);
    return yes;
}

/* --- places -------------------------------------------------------------- */

static void
push_level(pTHX_ son_place *p, int loc, int key, char kind)
{
    son_level *l;
    Renew(p->l, p->n + 1, son_level);
    l = &p->l[p->n++];
    l->loc  = loc < 0 ? UNKNOWN : loc;
    l->key  = key;
    l->kind = kind;
    l->refd = -1;
}

/* a lexical the sub declares is reached by a reference only if one is taken */
static signed char
is_refd(pTHX_ CV *cv, int loc)
{
    const UV targ = names[loc].targ;
    return names[loc].what != 'L' || names[loc].cv != PTR2UV(cv) || is_referenced(aTHX_ cv, targ);
}

static bool
element_place(pTHX_ CV *cv, OP *o, son_place *p)
{
    OP *h;
    int loc, key;
    bool own;
    o = son_strip_null(o);
    if (!o) return FALSE;
    switch (o->op_type) {
    case OP_MULTIDEREF:
        son_mderef(aTHX_ cv, o, p);
        p->has_holder = TRUE;
        return TRUE;
    case OP_AELEMFAST:
        push_level(aTHX_ p, son_gv_loc(aTHX_ '@', son_op_gv(aTHX_ cv, o)), iv_key(aTHX_ signed_byte(o)), 'a');
        return TRUE;
    case OP_AELEMFAST_LEX:
        if (!son_lex(aTHX_ cv, o->op_targ, &loc, &own)) loc = -1;
        push_level(aTHX_ p, loc, iv_key(aTHX_ signed_byte(o)), 'a');
        return TRUE;
    case OP_AELEM: case OP_HELEM:
        break;
    default:
        return FALSE;
    }
    son_container(aTHX_ cv, kid(o, 0), &loc, &h);
    key = son_const_key(aTHX_ cv, kid(o, 1));
    if (h)
        switch (h->op_type) {
        case OP_PADSV:
            p->has_holder = TRUE;
            if (!son_lex(aTHX_ cv, h->op_targ, &p->holder, &own)) p->holder = -1;
            break;
        case OP_RV2SV:
            if (!SON_IS(son_strip_null(SON_FIRST(h)), OP_GV)) break;
            /* FALLTHROUGH */
        case OP_GVSV: {
            son_stores e = { NULL, 0, 0, NULL };
            son_target_effects(aTHX_ cv, h, TRUE, &e);
            p->has_holder = TRUE;
            p->holder = e.n ? e.a[0].loc : UNKNOWN;
            Safefree(e.a);
            break;
        }
        case OP_AELEM: case OP_HELEM: case OP_MULTIDEREF: case OP_AELEMFAST: case OP_AELEMFAST_LEX:
            if (!element_place(aTHX_ cv, h, p)) p->holder = UNKNOWN;
            p->has_holder = TRUE;
            break;
        }
    push_level(aTHX_ p, loc, key, SON_IS(o, OP_AELEM) ? 'a' : 'h');
    return TRUE;
}

static const son_place no_place = { NULL, 0, -1, FALSE };

/* where an element operand lives (Safefree p->l) */
bool
son_place_of(pTHX_ CV *cv, OP *o, son_place *p)
{
    SSize_t i;
    *p = no_place;
    if (!element_place(aTHX_ cv, o, p))
        return FALSE;
    for (i = 0; i < p->n; i++) p->l[i].refd = is_refd(aTHX_ cv, p->l[i].loc);
    return TRUE;
}

/* where a lexical array lives, for any element of it (a foreach's list) */
bool
son_array_place(pTHX_ CV *cv, PADOFFSET targ, son_place *p)
{
    int loc;
    bool own;
    *p = no_place;
    if (!son_lex(aTHX_ cv, targ, &loc, &own))
        return FALSE;
    push_level(aTHX_ p, loc, ANY_KEY, 'a');
    p->l[0].refd = is_refd(aTHX_ cv, loc);
    return TRUE;
}

/* where a whole aggregate lives, for any element of it */
bool
son_aggregate_place(pTHX_ CV *cv, OP *o, son_place *p)
{
    son_stores e = { NULL, 0, 0, NULL };
    const char *name;
    char kind;
    bool found;
    *p = no_place;
    o = son_strip_null(o);
    name = SON_NAME(o);
    kind = strlen(name) > 1 && strEQ(name + strlen(name) - 2, "av") ? 'a' : 'h';
    if (SON_IS(o, OP_PADAV) || SON_IS(o, OP_PADHV)) {
        if (!son_array_place(aTHX_ cv, o->op_targ, p)) return FALSE;
        p->l[0].kind = kind;
        return TRUE;
    }
    WITH_KEEP_OWN;
    son_target_effects(aTHX_ cv, o, FALSE, &e);
    LEAVE;
    if ((found = e.n > 0)) {
        push_level(aTHX_ p, e.a[0].loc, ANY_KEY, kind);
        p->l[0].refd = 1;
    }
    Safefree(e.a);
    return found;
}

static bool
keys_meet(pTHX_ int a, int b, char kind)
{
    if (a == b || a == ANY_KEY || b == ANY_KEY)
        return TRUE;
    if (kind != 'a')
        return FALSE;
    /* (a negative index counts from the end) */
    return !names[a].index || !names[b].index || SvNV(names[a].sv) == SvNV(names[b].sv);
}

/* may an effect's location be this container? */
static bool
may_be(int e, const son_level *l)
{
    const name_t *en = &names[e], *cn = &names[l->loc];
    if (e == l->loc || e == UNKNOWN || l->loc == UNKNOWN)
        return TRUE;
    if (en->kind && cn->kind && en->kind != cn->kind)
        return FALSE;
    /* A REFERENCE may name a container of its kind that a reference can reach. */
    if (en->what == 'R' && cn->what && cn->what != 'P')
        return l->refd > 0;
    return cn->what == 'R' && en->what && en->what != 'P';
}

/* the worst the effects may do to the place: store into an element of the
 * container, reshape it (or replace what holds it), or no knowing */
/* conflict($place, \@effects) -> undef, or the worst of: 'store' (an element
 * of the container may be stored), 'reshape' (the container may be reshaped,
 * or what holds it replaced), 'unknown' (a call nothing can be said of). */
const char *
son_conflict(pTHX_ const son_place *p, const son_store *e, SSize_t n)
{
    static const char *const words[] = { NULL, "store", "reshape", "unknown" };
    enum { NONE, STORE, RESHAPE, NO_KNOWING } worst = NONE;
#define NOTE(w) (worst = worst > (w) ? worst : (w))
    const son_level *last = &p->l[p->n - 1], *l;
    SSize_t i;
    for (i = 0; i < n && worst != NO_KNOWING; i++, e++) {
        /* (code nothing can be said of cannot name a `my` of this sub that no
         * reference or closure reaches) */
        if (e->loc == UNKNOWN) {
            if (names[p->l[0].loc].what != 'L' || p->l[0].refd != 0 || p->holder >= 0) NOTE(NO_KNOWING);
            continue;
        }
        /* THE SCALAR HOLDING THE FIRST REFERENCE, replaced, frees the container.
         * (Not an undef one made a reference: it held none.) */
        if (p->holder >= 0 && !e->vivifies && (e->loc == p->holder || p->holder == UNKNOWN || (e->loc == R_SCALAR && names[p->holder].what != 'L'))) {
            NOTE(RESHAPE);
            continue;
        }
        /* AN ELEMENT HOLDING A REFERENCE further in, stored or removed. */
        for (l = p->l; l < last && !e->vivifies; l++)
            if (may_be(e->loc, l) && (e->reshape || keys_meet(aTHX_ e->key, l->key, l->kind))) NOTE(RESHAPE);
        /* A store through a scalar reference, or into an iterator aliasing
         * some element, may be into this one. */
        if (e->loc == R_SCALAR || e->loc == TOPIC) {
            NOTE(STORE);
            continue;
        }
        /* The sub's own arguments are other variables' aliases. */
        if (last->loc == ARGS) {
            if (e->loc != ARGS || keys_meet(aTHX_ e->key, last->key, 'a')) NOTE(e->reshape ? RESHAPE : STORE);
            continue;
        }
        if (!may_be(e->loc, last)) continue;
        if (e->reshape)                                      NOTE(RESHAPE);
        else if (keys_meet(aTHX_ e->key, last->key, last->kind)) NOTE(STORE);
    }
#undef NOTE
    return words[worst];
}

/* --- as perl sees them --------------------------------------------------- */

/* one effect: a reference to its one hash (not to be written) */
SV *
son_store_sv(pTHX_ const son_store *e)
{
    const int no = effect_no(aTHX_ e);      /* (first: a new one may move the table) */
    return effect_refs[no];
}

/* effects kept for good, as an array made once */
AV *
son_stores_av(pTHX_ son_stores *e)
{
    if (!e->perl) {
        AV *av = newAV();
        SSize_t i;
        av_extend(av, e->n);
        for (i = 0; i < e->n; i++) av_push(av, SvREFCNT_inc(son_store_sv(aTHX_ &e->a[i])));
        e->perl = (SV *)av;
    }
    return (AV *)e->perl;
}

/* an effect from its hash: one of ours by its address, or another's read */
void
son_store_from(pTHX_ SV *ref, son_store *e)
{
    HV *hv;
    SV **v;
    void **no;
    if (!SvROK(ref) || SvTYPE(SvRV(ref)) != SVt_PVHV)
        croak("not an effect");
    hv = (HV *)SvRV(ref);
    if (effect_of_hv && (no = son_map_find(effect_of_hv, hv, NULL))) {
        *e = effects[PTR2IV(*no) - 1];
        return;
    }
    v = hv_fetchs(hv, "loc", 0);
    if (!v) croak("not an effect");
    e->loc     = son_name(aTHX_ *v);
    v          = hv_fetchs(hv, "key", 0);
    e->key     = v ? son_name(aTHX_ *v) : ANY_KEY;
    v          = hv_fetchs(hv, "reshape", 0);
    e->reshape = v && SvTRUE(*v);
    v          = hv_fetchs(hv, "grows", 0);
    e->grows   = v && SvTRUE(*v);
    v          = hv_fetchs(hv, "vivifies", 0);
    e->vivifies = v && SvTRUE(*v);
}

SV *
son_place_sv(pTHX_ const son_place *p)
{
    HV *hv = newHV();
    AV *levels = newAV();
    SSize_t i;
    for (i = 0; i < p->n; i++) {
        HV *l = newHV();
        (void)hv_stores(l, "loc", newSVsv(son_name_sv(p->l[i].loc)));
        (void)hv_stores(l, "key", newSVsv(son_name_sv(p->l[i].key)));
        (void)hv_stores(l, "kind", p->l[i].kind == 'a' ? newSVpvs("array") : newSVpvs("hash"));
        if (p->l[i].refd >= 0) (void)hv_stores(l, "refd", newSViv(p->l[i].refd));
        av_push(levels, newRV_noinc((SV *)l));
    }
    (void)hv_stores(hv, "levels", newRV_noinc((SV *)levels));
    if (p->has_holder) (void)hv_stores(hv, "holder", p->holder < 0 ? newSV(0) : newSVsv(son_name_sv(p->holder)));
    return sv_2mortal(newRV_noinc((SV *)hv));
}

/* (Safefree p->l) */
void
son_place_from(pTHX_ SV *ref, son_place *p)
{
    HV *hv = SvROK(ref) && SvTYPE(SvRV(ref)) == SVt_PVHV ? (HV *)SvRV(ref) : NULL;
    SV **v = hv ? hv_fetchs(hv, "levels", 0) : NULL;
    AV *levels = v && SvROK(*v) && SvTYPE(SvRV(*v)) == SVt_PVAV ? (AV *)SvRV(*v) : NULL;
    SSize_t i;
    if (!levels || !av_count(levels))
        croak("not a place");
    *p = no_place;
    v = hv_fetchs(hv, "holder", 0);
    p->has_holder = cBOOL(v);
    if (v && SvOK(*v)) p->holder = son_name(aTHX_ *v);
    for (i = 0; i < (SSize_t)av_count(levels); i++) {
        HV *l = (HV *)SvRV(AvARRAY(levels)[i]);
        SV **loc = hv_fetchs(l, "loc", 0), **key = hv_fetchs(l, "key", 0), **kind = hv_fetchs(l, "kind", 0), **refd = hv_fetchs(l, "refd", 0);
        if (!loc || !key || !kind) croak("not a place");
        push_level(aTHX_ p, son_name(aTHX_ *loc), son_name(aTHX_ *key), *SvPV_nolen(*kind));
        if (refd && SvOK(*refd)) p->l[i].refd = SvTRUE(*refd);
    }
}

/* the subs a call reaches, as B's */
SV *
son_cvs_sv(pTHX_ const son_site *s)
{
    AV *av = newAV();
    SSize_t i;
    for (i = 0; i < s->ncvs; i++) av_push(av, newSVsv(son_b_sv(aTHX_ (SV *)s->cvs[i])));
    return newRV_noinc((SV *)av);
}

/* a site, as a hash made once */
SV *
son_site_sv(pTHX_ son_site *s)
{
    if (!s->perl) {
        HV *hv = newHV();
        if (s->unknown) (void)hv_stores(hv, "unknown", newSViv(1));
        else {
            AV *args = newAV();
            SSize_t i;
            for (i = 0; i < s->args.n; i++) av_push(args, newSVsv(son_b_op(aTHX_ s->args.a[i])));
            (void)hv_stores(hv, "cvs", son_cvs_sv(aTHX_ s));
            (void)hv_stores(hv, "shares", newSViv(s->shares));
            (void)hv_stores(hv, "args", newRV_noinc((SV *)args));
        }
        s->perl = newRV_noinc((SV *)hv);
    }
    return s->perl;
}

/* 2 when o's subtree may store loc by its name, 1 when it may store what it does not name */
int
son_stores_loc(pTHX_ CV *cv, OP *o, SV *loc)
{
    const int l = son_name(aTHX_ loc);
    const son_stores *e = son_subtree_effects(aTHX_ cv, o);
    int stored = 0;
    SSize_t i;
    for (i = 0; i < e->n; i++) {
        if (e->a[i].loc == l) return 2;
        if (e->a[i].loc == UNKNOWN || e->a[i].loc == ARGS || e->a[i].loc == R_SCALAR) stored = 1;
    }
    return stored;
}

/* What a sub's own ops localize: a variable or an element by name, an element's only,
 * and whether it takes a reference to an $_[N]. */
typedef struct { locs_t whole, elems; bool aliased; } local_t;
static son_map *localizes;

static const local_t *
localized(pTHX_ CV *cv)
{
    local_t *l;
    son_ops ops = { NULL, 0, 0 };
    SSize_t i, j;
    if (!localizes) localizes = son_map_new(aTHX);
    if ((l = (local_t *)*son_map_at(aTHX_ localizes, cv, NULL))) return l;
    Newxz(l, 1, local_t);
    son_subtree_ops(aTHX_ son_root(aTHX_ cv), &ops);
    for (i = 0; i < ops.n; i++) {
        OP *o = ops.a[i];
        switch (o->op_type) {
        case OP_GVSV: case OP_RV2SV: case OP_RV2AV: case OP_RV2HV: case OP_HELEM: case OP_AELEM: case OP_MULTIDEREF: {
            son_stores e = { NULL, 0, 0, NULL };
            if (!(o->op_private & OPpLVAL_INTRO)) break;
            WITH_KEEP_OWN;
            son_target_effects(aTHX_ cv, o, TRUE, &e);
            LEAVE;
            for (j = 0; j < e.n; j++) {
                if (!SON_IS(o, OP_MULTIDEREF)) add_loc(aTHX_ &l->whole, e.a[j].loc);
                if (SON_IS(o, OP_HELEM) || SON_IS(o, OP_AELEM) || SON_IS(o, OP_MULTIDEREF)) add_loc(aTHX_ &l->elems, e.a[j].loc);
            }
            Safefree(e.a);
            break;
        }
        case OP_REFGEN: case OP_SREFGEN: {
            son_ops in = { NULL, 0, 0 };
            if (l->aliased) break;
            son_subtree_ops(aTHX_ o, &in);
            for (j = 0; j < in.n && !l->aliased; j++) {
                son_place p;
                if (!strnEQ(SON_NAME(in.a[j]), "aelem", 5)) continue;
                l->aliased = son_place_of(aTHX_ cv, in.a[j], &p) && p.n && p.l[0].loc == ARGS;
                Safefree(p.l);
            }
            Safefree(in.a);
        }
        }
    }
    Safefree(ops.a);
    *son_map_at(aTHX_ localizes, cv, NULL) = l;
    return l;
}

/* arg_localized_by_call: arg_localized_by_call($cv, $call, $places) -> true when the call is passed a
 * variable or an element that a sub it reaches -- or one that sub calls --
 * localizes, and the argument is an alias there: passed as a place ($places),
 * or an $_[N] a reached sub takes a reference to (audit 2, K2). `local` gives
 * the NAME a new scalar; the caller's $_[N] still holds the old one, which
 * the place, a pointer to the name's storage, does not. A call this walk
 * cannot see into may do either. */

bool
son_arg_localized(pTHX_ CV *cv, OP *call, bool places, bool elems, SV *only)
{
    son_ops args = { NULL, 0, 0 };
    son_stores e = { NULL, 0, 0, NULL };
    locs_t locs = { NULL, 0, 0 };
    const son_site **todo = NULL;
    son_map *seen;
    bool is = FALSE, whole = FALSE, aliased = places;
    SSize_t i, j, n = 0, cap = 0;

    call_args(aTHX_ call, &args);
    for (i = 0; i < args.n; i++) {
        if (elems)
            switch (son_strip_null(args.a[i])->op_type) {
            case OP_AELEM: case OP_HELEM: case OP_MULTIDEREF: case OP_AELEMFAST: case OP_AELEMFAST_LEX: break;
            default: continue;
            }
        son_target_effects(aTHX_ cv, args.a[i], TRUE, &e);
    }
    Safefree(args.a);
    for (i = 0; i < e.n; i++) {
        const name_t *l = &names[e.a[i].loc];
        if (l->what != 'N' && l->what != 'L') continue;
        if (only) {
            if (SvROK(only)) {
                STRLEN len;
                char *s = SvPV(l->sv, len);
                REGEXP *re = SvRX(only);
                if (!re) croak("arg_localized_by_call: neither a location nor a pattern of them");
                if (!pregexec(re, s, s + len, s, 0, l->sv, 1)) continue;
            }
            else if (!sv_eq(l->sv, only)) continue;
        }
        add_loc(aTHX_ &locs, e.a[i].loc);
    }
    Safefree(e.a);
    if (!locs.n) return FALSE;

    seen = son_map_new(aTHX);
#define TODO(s) STMT_START { if (n == cap) { cap = cap ? cap * 2 : 32; Renew(todo, cap, const son_site *); } todo[n++] = (s); } STMT_END
    TODO(son_site_of(aTHX_ cv, call));
    for (i = 0; i < n && !is; i++) {
        const son_site *s = todo[i];
        if (s->unknown) {
            /* (any code the program runs that localizes it, or a package not read whole) */
            for (j = 0; j < locs.n && !is; j++) {
                SV *got = son_ask_perl(aTHX_ "SoN::FromOptree::_localized_anywhere", NULL, names[locs.a[j]].sv, 0);
                is = got && SvTRUE(got);
            }
            continue;
        }
        for (j = 0; j < s->ncvs; j++) {
            const local_t *l;
            const locs_t *by;
            const direct_t *d;
            SSize_t k;
            void **at = son_map_at(aTHX_ seen, s->cvs[j], NULL);
            if (*at) continue;
            *at = s->cvs[j];
            l  = localized(aTHX_ s->cvs[j]);
            by = elems ? &l->elems : &l->whole;
            for (k = 0; k < by->n && !whole; k++) whole = has_loc(&locs, by->a[k]);
            if (l->aliased) aliased = TRUE;
            d = direct(aTHX_ s->cvs[j]);
            for (k = 0; k < d->nsites; k++) TODO(d->sites[k]);
        }
        if (whole && aliased) is = TRUE;
    }
#undef TODO
    son_map_free(aTHX_ seen);
    Safefree(todo);
    Safefree(locs.a);
    return is;
}
