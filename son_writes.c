/* ABOUTME: SoN::FromOptree's questions of what a loop's body, or any op, may write: a variable by
 * ABOUTME: its pad slot or its name, and an array it takes elements from. */
#include "son.h"

/* What the walk has set: whose ops these are, the slots whose address is taken, and whether a list a loop
 * makes is no write. */
typedef struct { CV *cv; HV *taken; bool viv; } env_t;

static env_t
env_now(pTHX)
{
    env_t e;
    SV *cv    = get_sv("SoN::FromOptree::OPS_CV", GV_ADD);
    SV *taken = get_sv("SoN::FromOptree::ADDR_TAKEN", GV_ADD);
    e.cv    = SvROK(cv) ? (CV *)son_sv(aTHX_ cv) : NULL;
    e.taken = SvROK(taken) ? (HV *)SvRV(taken) : NULL;
    e.viv   = !SvTRUE(get_sv("SoN::FromOptree::NO_LOOP_VIV", GV_ADD));
    return e;
}

/* A VARIABLE: a pad slot, or a package scalar's name ("$main::x") */
typedef struct { SV *sv; PADOFFSET targ; bool dflt; } var_t;      /* targ: 0 for a name; dflt: $main::_ */

static var_t
var_of(pTHX_ SV *sv)
{
    var_t v = { sv, 0, FALSE };
    STRLEN len;
    const char *s = SvPV(sv, len);
    UV n;
    if (len && isDIGIT(*s) && grok_number(s, len, &n) == IS_NUMBER_IN_UV) v.targ = n;
    else v.dflt = strEQ(s, "$main::_");
    return v;
}
#define DFLT var_of(aTHX_ newSVpvs_flags("$main::_", SVs_TEMP))

/* before . the glob's package . '::' . its name */
static SV *
gv_name(pTHX_ const char *before, GV *gv)
{
    HV *stash = GvSTASH(gv);
    const char *in = stash ? HvNAME(stash) : NULL;
    SV *sv = newSVpvf("%s%s::", before, in ? in : "main");
    sv_catsv(sv, sv_2mortal(newSVhek(GvNAME_HEK(gv))));
    return sv_2mortal(sv);
}

static SV *
gvsv_key(pTHX_ const env_t *e, OP *o)
{
    GV *gv = NULL;
    if (e->cv) gv = son_op_gv(aTHX_ e->cv, o);
    else if (op_class(o) == OPclass_SVOP) gv = (GV *)cSVOPx(o)->op_sv;
    return gv && isGV_with_GP(gv) ? gv_name(aTHX_ "$", gv) : NULL;
}

SV *
son_gvsv_key(pTHX_ OP *o)
{
    const env_t e = env_now(aTHX);
    return gvsv_key(aTHX_ &e, o);
}

/* the variable a foreach binds, or NULL */
/* _enteriter_key($op) -> the scope key a foreach's enteriter binds: its
 * pad slot; `$_` (OPpITER_DEF); else the package scalar whose glob is its
 * last kid. */
static SV *
enteriter_key(pTHX_ const env_t *e, OP *o)
{
    son_ops l = { NULL, 0, 0 };
    SV *key = NULL;
    SSize_t i;
    if (o->op_targ) return sv_2mortal(newSVuv(o->op_targ));
    if (o->op_private & OPpITER_DEF) return DFLT.sv;
    son_subtree_ops(aTHX_ o, &l);
    for (i = 0; i < l.n; i++)
        if (SON_IS(l.a[i], OP_GV)) {
            key = gvsv_key(aTHX_ e, l.a[i]);
            break;
        }
    Safefree(l.a);
    return key;
}

SV *
son_enteriter_key(pTHX_ OP *o)
{
    const env_t e = env_now(aTHX);
    return enteriter_key(aTHX_ &e, o);
}

/* a foreach's body, from its enteriter; or NULL */
static OP *
foreach_body(const OP *o)
{
    const OP *and = o->op_next ? o->op_next->op_next : NULL;
    return and && SON_IS(and, OP_AND) ? cLOGOPx(and)->op_other : NULL;
}

/* o's parent, through the nulls around it */
static OP *
real_parent(OP *o)
{
    while ((o = op_parent(o)) && SON_IS(o, OP_NULL)) ;
    return o;
}

static bool
has_last(pTHX_ const OP *o)
{
    const OPclass c = op_class(o);
    return c == OPclass_BINOP || c == OPclass_LISTOP || c == OPclass_PMOP || c == OPclass_LOOP;
}
#define LAST(o) (cBINOPx(o)->op_last)

/* under each null on o but `but` */
static OP *
under_nulls(OP *o, const OP *but)
{
    while (o && SON_IS(o, OP_NULL) && SON_HAS_KIDS(o) && o != but) o = SON_FIRST(o);
    return o;
}

static bool
vivifies_a_loop_list(OP *o)
{
    OP *p = op_parent(o);
    if (!p || !SON_ONE_OF(p, OP_RV2AV, OP_RV2HV)) return FALSE;
    p = op_parent(p);
    while (p && SON_ONE_OF(p, OP_NULL, OP_LIST)) p = op_parent(p);
    return p && SON_ONE_OF(p, OP_ENTERITER, OP_MAPSTART, OP_GREPSTART);
}

#define DEREFS(o)  (((o)->op_private & OPpDEREF) == OPpDEREF_AV || ((o)->op_private & OPpDEREF) == OPpDEREF_HV)
#define NEW_VALUE(o) (SON_IS(o, OP_SUBST) && (cPMOPx(o)->op_pmflags & PMf_NONDESTRUCT))      /* s///r */

static bool body_writes(pTHX_ const env_t *e, OP *start, const var_t *key, bool all, bool values, bool stores);

static bool
writes(pTHX_ const env_t *e, OP *op, const var_t *key)
{
    OP *place = op, *up, *p, *t, *sib;
    if (key->targ) {
        if (op->op_targ != key->targ) return FALSE;
        if (SON_IS(op, OP_PADSV_STORE) || ((op->op_private & OPpTARGET_MY) && !strnEQ(SON_NAME(op), "pad", 3))) return TRUE;
        if (SON_ONE_OF(op, OP_SUBST, OP_TRANS) && !NEW_VALUE(op)) return TRUE;
        if (!SON_ONE_OF(op, OP_PADSV, OP_PADANY)) return FALSE;
    }
    else {
        OP *gvop = NULL;
        SV *name;
        if (key->dflt && SON_ONE_OF(op, OP_SUBST, OP_TRANS) && !(op->op_flags & OPf_STACKED) && !op->op_targ && !NEW_VALUE(op))
            return TRUE;
        if (SON_IS(op, OP_GVSV)) gvop = op;
        else if (SON_IS(op, OP_RV2SV) && SON_HAS_KIDS(op)) gvop = SON_FIRST(op);
        if (!gvop || !SON_ONE_OF(gvop, OP_GV, OP_GVSV)) return FALSE;
        name = gvsv_key(aTHX_ e, gvop);
        if (!name || !sv_eq(name, key->sv)) return FALSE;
    }
    up = op_parent(op);
    if (SON_IS(op, OP_GVSV) && up && SON_IS(up, OP_NULL) && up->op_targ == OP_RV2SV) place = up;
    sib = OpSIBLING(place);
    if (sib && SON_IS(sib, OP_TRANS) && son_bound_target(sib) == place) return TRUE;
    up = real_parent(place);
    while (up && SON_IS(up, OP_SCOPE) && (p = op_parent(up)) && SON_ONE_OF(p, OP_RV2AV, OP_RV2SV, OP_RV2HV)) up = p;
    if (!up) return FALSE;
    if (SON_ONE_OF(up, OP_CHOMP, OP_CHOP, OP_SCHOMP, OP_SCHOP)) return TRUE;
    if (!(place->op_flags & OPf_MOD)) return FALSE;
    /* (an item of a foreach, map or grep: written when its body writes the alias) */
    for (p = op_parent(place); p; p = op_parent(p)) {
        if (SON_IS(p, OP_ENTERITER)) {
            OP *body = foreach_body(p);
            SV *iter = body ? enteriter_key(aTHX_ e, p) : NULL;
            var_t v;
            if (!body) return FALSE;
            if (!iter) return TRUE;
            v = var_of(aTHX_ iter);
            return body_writes(aTHX_ e, body, &v, TRUE, FALSE, FALSE);
        }
        if (SON_ONE_OF(p, OP_GREPSTART, OP_MAPSTART)) {
            const var_t dflt = DFLT;
            son_ops l = { NULL, 0, 0 };
            SSize_t i;
            bool any = FALSE;
            son_subtree_ops(aTHX_ OpSIBLING(SON_FIRST(p)), &l);
            for (i = 0; i < l.n && !any; i++) any = writes(aTHX_ e, l.a[i], &dflt);
            Safefree(l.a);
            return any;
        }
        if (!SON_ONE_OF(p, OP_NULL, OP_LIST, OP_COND_EXPR)) break;
    }
    switch (up->op_type) {
    case OP_SASSIGN:
        return has_last(aTHX_ up) && under_nulls(LAST(up), place) == place;
    case OP_PREINC: case OP_PREDEC: case OP_POSTINC: case OP_POSTDEC:
    case OP_I_PREINC: case OP_I_PREDEC: case OP_I_POSTINC: case OP_I_POSTDEC:
    case OP_ORASSIGN: case OP_ANDASSIGN: case OP_DORASSIGN:
        return TRUE;
    case OP_CONCAT: case OP_MULTICONCAT: case OP_STRINGIFY: case OP_REPEAT: case OP_ADD: case OP_SUBTRACT: case OP_MULTIPLY:
    case OP_DIVIDE: case OP_MODULO: case OP_POW: case OP_LEFT_SHIFT: case OP_RIGHT_SHIFT: case OP_BIT_AND: case OP_BIT_OR:
    case OP_BIT_XOR: case OP_SBIT_AND: case OP_SBIT_OR: case OP_SBIT_XOR: case OP_NBIT_AND: case OP_NBIT_OR: case OP_NBIT_XOR:
    case OP_I_ADD: case OP_I_SUBTRACT: case OP_I_MULTIPLY: case OP_I_DIVIDE: case OP_I_MODULO:
        if (!(up->op_flags & OPf_STACKED)) return FALSE;
        t = SON_FIRST(up);
        if (SON_IS(up, OP_MULTICONCAT) && !(up->op_private & OPpMULTICONCAT_APPEND))
            while (OpHAS_SIBLING(t)) t = OpSIBLING(t);
        return under_nulls(t, place) == place;
    case OP_RV2AV: case OP_RV2HV:
        return e->viv && key->targ && DEREFS(place) && vivifies_a_loop_list(place);
    case OP_ENTERSUB: case OP_REFGEN: case OP_SREFGEN: case OP_ENTERITER: case OP_GREPSTART: case OP_MAPSTART: case OP_AELEM:
    case OP_HELEM: case OP_MULTIDEREF: case OP_ASLICE: case OP_HSLICE: case OP_KVASLICE: case OP_KVHSLICE: case OP_RV2SV:
    case OP_RV2CV: case OP_JOIN: case OP_EXISTS: case OP_DELETE: case OP_LOCK: case OP_TIED: case OP_WEAKEN: case OP_UNWEAKEN:
    case OP_POS: case OP_SORT: case OP_REVERSE:
        return FALSE;
    }
    return !son_effect_of(up)->reads_its_operands && !son_is_call_argument(place);
}

/* _op_writes_key($op, $key) -> whether $op may write $key (a pad targ, or
 * a package scalar's `$main::x`): a pad op of the slot, or the scalar's gv,
 * in an lvalue place; or an op that writes `$_` naming no operand.
 * CONSERVATIVE: a place perl flags as modified is a write unless it is one
 * of the places that change memory and not the binding -- a call's
 * argument, a reference taken, an element's container or a reference's
 * target, an aliasing list (a guess of "written" where the body does not
 * write costs a refusal or a store of what was read, never a wrong value).
 * A PACKAGE SCALAR'S PLACE IS ITS ex-rv2sv: the gvsv under it carries no
 * lvalue flag (`$_ = 0`, `$_++` were read as no write). chomp's and chop's
 * carries none either. */
bool
son_op_writes_key(pTHX_ OP *o, SV *key)
{
    const env_t e = env_now(aTHX);
    const var_t v = var_of(aTHX_ key);
    return writes(aTHX_ &e, o, &v);
}

/* whether a write of a slot whose address is taken rebinds it */
/* _demoted_rebinds($op) -> whether a write _op_writes_key found rebinds a
 * demoted slot as well as storing it: an op= but `.=`, an s/// or tr///.
 * Measured on `eval { for my $x (@a) { WRITE } die }` (probes f/n03,
 * f/n20, al/g03) over `my @a` and `our @a`. A form this misses is
 * refused where the walk finds it (_check_writes).
 * ($values: over a list of temporaries the slot is read through its
 * binding, and an increment stores and rebinds it -- the increment's
 * "slot in memory read through a binding") */
bool
son_demoted_rebinds(OP *op, bool values)
{
    OP *up;
    if (SON_ONE_OF(op, OP_SUBST, OP_TRANS)) {
        OP *c = op, *p;
        for (; (p = op_parent(c)); c = p) {
            if (!SON_ONE_OF(p, OP_COND_EXPR, OP_AND, OP_OR, OP_DOR, OP_XOR, OP_ANDASSIGN, OP_ORASSIGN, OP_DORASSIGN)) continue;
            if (SON_IS(p, OP_AND) && SON_IS(under_nulls(SON_FIRST(p), NULL), OP_ITER)) return TRUE;    /* (the pass itself) */
            if (SON_FIRST(p) != c) return FALSE;
        }
        return TRUE;
    }
    if (SON_IS(op, OP_PADSV_STORE) || !strnEQ(SON_NAME(op), "pad", 3)) return FALSE;    /* (TARGMY: an assignment) */
    up = real_parent(op);
    if (!up) return FALSE;
    if (SON_ONE_OF(up, OP_SUBST, OP_TRANS)) return TRUE;
    if (values && SON_ONE_OF(up, OP_PREINC, OP_PREDEC, OP_POSTINC, OP_POSTDEC, OP_I_PREINC, OP_I_PREDEC, OP_I_POSTINC, OP_I_POSTDEC))
        return TRUE;
    return (up->op_flags & OPf_STACKED) && !SON_ONE_OF(up, OP_SASSIGN, OP_AASSIGN, OP_CONCAT, OP_MULTICONCAT);
}

static bool
is_under(OP *o, const OP *root)
{
    for (; o; o = op_parent(o))
        if (o == root) return TRUE;
    return FALSE;
}

/* _body_writes($start, $key) -> whether the loop body may write $key (its
 * iterator), read off its ops before the walk: an op _op_writes_key says
 * writes it. The walk never guesses it (clause 3); a write the ops do not
 * show is refused where the walk finds it (_check_writes).
 * A DEMOTED ITERATOR'S slot lives in memory: an assignment, `.=`, `++`,
 * chop, `||=`, undef or a list assign stores it and leaves its binding,
 * and only the rest rebind it (_demoted_rebinds). NOR A WRITE
 * UNDER AN INNER foreach, map or grep that aliases the same name: that
 * loop binds it, and puts it back where it ends.
 * ($all: the whole body; else the ops on its way round, as the header's
 * Phis ask)
 * ($values: the iterator runs over a list of temporaries, _list_of_temporaries)
 * ($stores: every write, a demoted slot's stores too -- whether the body
 * writes it at all) */
static bool
body_writes(pTHX_ const env_t *e, OP *start, const var_t *key, bool all, bool values, bool stores)
{
    son_ops ops = { NULL, 0, 0 }, in = { NULL, 0, 0 };
    son_map *inner = NULL;                  /* the ops of a loop that binds the variable anew */
    HE *he = !stores && key->targ && e->taken ? hv_fetch_ent(e->taken, key->sv, 0, 0) : NULL;
    const bool demoted = he && SvTRUE(HeVAL(he));
    bool any = FALSE;
    SSize_t i, j;
    son_loop_cycle(aTHX_ start, all, &ops);
    for (i = 0; i < ops.n; i++) {
        OP *o = ops.a[i], *body = NULL;
        const bool loop = SON_IS(o, OP_ENTERITER);
        SV *iter = loop ? enteriter_key(aTHX_ e, o) : NULL;
        if (iter && sv_eq(iter, key->sv)) body = foreach_body(o);
        else if (key->dflt && SON_ONE_OF(o, OP_GREPSTART, OP_MAPSTART)) body = OpSIBLING(SON_FIRST(o));
        if (!body || is_under(start, body)) continue;
        if (!inner) inner = son_map_new(aTHX);
        in.n = 0;
        if (loop) son_loop_cycle(aTHX_ body, TRUE, &in);
        else son_subtree_ops(aTHX_ body, &in);
        for (j = 0; j < in.n; j++) *son_map_at(aTHX_ inner, in.a[j], NULL) = in.a[j];
    }
    for (i = 0; i < ops.n && !any; i++)
        any = !(inner && son_map_find(inner, ops.a[i], NULL)) && writes(aTHX_ e, ops.a[i], key)
           && (!demoted || son_demoted_rebinds(ops.a[i], values));
    if (inner) son_map_free(aTHX_ inner);
    Safefree(ops.a);
    Safefree(in.a);
    return any;
}

bool
son_body_writes(pTHX_ OP *start, SV *key, bool all, bool values, bool stores)
{
    const env_t e = env_now(aTHX);
    const var_t v = var_of(aTHX_ key);
    return body_writes(aTHX_ &e, start, &v, all, values, stores);
}

static void
set_targ(pTHX_ HV *w, PADOFFSET targ)
{
    (void)hv_store_ent(w, sv_2mortal(newSVuv(targ)), newSViv(1), 0);
}

#define IS_PAD(o) SON_ONE_OF(o, OP_PADSV, OP_PADAV, OP_PADHV, OP_PADANY)

/* the pad variables o assigns to, those an element is of apart */
static void
pads_under(pTHX_ OP *o, HV *w)
{
    OP *k;
    if (!o || SON_ONE_OF(o, OP_AELEM, OP_HELEM, OP_MULTIDEREF, OP_AELEMFAST_LEX, OP_ASLICE, OP_HSLICE, OP_KVASLICE, OP_KVHSLICE,
                         OP_RV2AV, OP_RV2SV, OP_RV2HV)) return;
    if (IS_PAD(o)) set_targ(aTHX_ w, o->op_targ);
    if (SON_HAS_KIDS(o))
        for (k = SON_FIRST(o); k; k = OpSIBLING(k)) pads_under(aTHX_ k, w);
}

/* whether what o is in changes it where it stands, by up: so its own MOD flag does not say */
static bool
changed_in_place(OP *o, const OP *up)
{
    return (up && SON_ONE_OF(up, OP_PUSH, OP_UNSHIFT, OP_POP, OP_SHIFT, OP_SPLICE, OP_KEYS, OP_VALUES, OP_EACH, OP_DELETE, OP_EXISTS,
                             OP_AELEM, OP_HELEM, OP_ASLICE, OP_HSLICE, OP_KVASLICE, OP_KVHSLICE, OP_MULTIDEREF, OP_RV2AV, OP_RV2HV))
        || son_is_call_argument(o);
}

/* _may_write_targs($start) -> { targ => 1 } -- the pad slots a loop body MAY
 * rebind, read off its ops with no node built (wire v2 plan, 5.2: the set W
 * a Braun header makes its Phis for). An over-approximation where it can
 * be: a slot the body never rebinds costs a trivial Phi, forwarded at
 * sealing -- but the walk reads a binding's class (a literal's element
 * stamp, a sub known by its binding), so the scan leaves out what changes
 * memory and not the binding. A slot it misses is refused at sealing, by
 * name (_braun_seal); over the corpus and the probes it misses none. */
HV *
son_may_write_targs(pTHX_ OP *start)
{
    const env_t e = env_now(aTHX);
    HV *w = (HV *)sv_2mortal((SV *)newHV()), *pkg = (HV *)sv_2mortal((SV *)newHV());
    son_ops ops = { NULL, 0, 0 };
    SSize_t i;
    HE *he;
    son_loop_cycle(aTHX_ start, FALSE, &ops);
    for (i = 0; i < ops.n; i++) {
        OP *o = ops.a[i], *up = op_parent(o), *upup;
        const bool mod = cBOOL(o->op_flags & OPf_MOD), intro = cBOOL(o->op_private & OPpLVAL_INTRO), kids = cBOOL(SON_HAS_KIDS(o));
        const char *name = SON_NAME(o);
        const STRLEN len = strlen(name);
        const bool sa = SON_ONE_OF(o, OP_SASSIGN, OP_AASSIGN), subst = SON_ONE_OF(o, OP_SUBST, OP_TRANS);
        const bool in_list = up && (SON_ONE_OF(up, OP_ENTERITER, OP_GREPSTART, OP_MAPSTART)
                                    || (SON_IS(up, OP_NULL) && (upup = op_parent(up)) && SON_IS(upup, OP_ENTERITER)));
        SV *key;
        if (IS_PAD(o) && (intro ? !SON_ONE_OF(o, OP_PADAV, OP_PADHV)
                                : mod && !in_list && !(up && SON_IS(up, OP_RV2SV)) && !changed_in_place(o, up)))
            set_targ(aTHX_ w, o->op_targ);
        if (o->op_targ) {
            if (SON_IS(o, OP_PADSV) && in_list) {
                const var_t v = var_of(aTHX_ sv_2mortal(newSVuv(o->op_targ)));
                if (writes(aTHX_ &e, o, &v)) set_targ(aTHX_ w, o->op_targ);
            }
            if (SON_IS(o, OP_PADSV_STORE) || subst || SON_IS(o, OP_TRANSR) || son_vivifies_foreach_list(o)
                || ((o->op_private & OPpTARGET_MY) && !strnEQ(name, "pad", 3))
                || (SON_ONE_OF(o, OP_FLIP, OP_FLOP, OP_RANGE) && (o->op_flags & OPf_WANT) != OPf_WANT_LIST))
                set_targ(aTHX_ w, o->op_targ);
        }
        if (SON_IS(o, OP_PADRANGE) && intro) {
            const int n = o->op_private & OPpPADRANGE_COUNTMASK;
            int j;
            for (j = 0; j < n; j++) set_targ(aTHX_ w, o->op_targ + j);
        }
        if (sa && has_last(aTHX_ o) && kids && !SON_ONE_OF(LAST(o), OP_AELEM, OP_HELEM, OP_MULTIDEREF)) pads_under(aTHX_ LAST(o), w);
        if (kids && (SON_ONE_OF(o, OP_PREINC, OP_PREDEC, OP_POSTINC, OP_POSTDEC, OP_I_PREINC, OP_I_PREDEC, OP_I_POSTINC, OP_I_POSTDEC)
                     || (!sa && len > 6 && strEQ(name + len - 6, "assign"))) && strnEQ(SON_NAME(SON_FIRST(o)), "pad", 3))
            pads_under(aTHX_ SON_FIRST(o), w);
        if ((SON_IS(o, OP_GVSV) || (SON_IS(o, OP_RV2SV) && kids && SON_IS(SON_FIRST(o), OP_GV)))
            && (key = gvsv_key(aTHX_ &e, SON_IS(o, OP_GVSV) ? o : SON_FIRST(o)))) (void)hv_store_ent(pkg, key, newSViv(1), 0);
        if (subst) (void)hv_stores(pkg, "$main::_", newSViv(1));
        if (SON_ONE_OF(o, OP_RV2AV, OP_RV2HV) && kids && SON_IS(SON_FIRST(o), OP_GV) && (key = gvsv_key(aTHX_ &e, SON_FIRST(o)))
            && (intro || (mod && !in_list && !(up && SON_ONE_OF(up, OP_REFGEN, OP_SREFGEN, OP_RV2SV)) && !changed_in_place(o, up)))) {
            *SvPV_force_nolen(key) = SON_IS(o, OP_RV2AV) ? '@' : '%';
            (void)hv_store_ent(w, key, newSViv(1), 0);
        }
    }
    Safefree(ops.a);
    hv_iterinit(pkg);
    while ((he = hv_iternext(pkg))) {
        SV *key = hv_iterkeysv(he);
        const var_t v = var_of(aTHX_ key);
        if (body_writes(aTHX_ &e, start, &v, FALSE, FALSE, FALSE)) (void)hv_store_ent(w, key, newSViv(1), 0);
    }
    return w;
}

/* AN ARRAY ELEMENTS ARE TAKEN FROM */

bool
son_is_args_array(pTHX_ CV *cv, OP *o)
{
    OP *g = SON_IS(o, OP_AELEMFAST) ? o : SON_IS(o, OP_RV2AV) && SON_HAS_KIDS(o) ? son_strip_null(SON_FIRST(o)) : NULL;
    GV *gv = g && SON_ONE_OF(g, OP_GV, OP_AELEMFAST) ? son_op_gv(aTHX_ cv, g) : NULL;
    return gv && isGV_with_GP(gv) && GvNAMELEN(gv) == 1 && *GvNAME(gv) == '_' && GvSTASH(gv) == PL_defstash;
}

/* "my:@a", "our:main::a", or NULL for no array named */
/* _array_key($cv, $op) -> 'my:@a' or 'our:main::a' for an array op naming
 * one (a padav, an rv2av of a gv), else undef: what a shift names in a
 * callee (a closure's padav carries the same name). */
SV *
son_array_key(pTHX_ CV *cv, OP *o)
{
    GV *gv;
    o = son_strip_null(o);
    if (!o) return NULL;
    if (SON_IS(o, OP_PADAV)) {
        PADNAME *pn = son_padname(aTHX_ cv, o->op_targ);
        SV *key;
        if (!pn || !PadnamePV(pn)) return sv_2mortal(newSVpvf("my:$?%" UVuf, (UV)o->op_targ));
        key = newSVpvs_flags("my:", SVs_TEMP | SVf_UTF8);
        sv_catpvn_flags(key, PadnamePV(pn), PadnameLEN(pn), SV_CATUTF8);
        return key;
    }
    if (!SON_IS(o, OP_RV2AV) || !SON_HAS_KIDS(o)) return NULL;
    o  = son_strip_null(SON_FIRST(o));
    gv = o && SON_IS(o, OP_GV) ? son_op_gv(aTHX_ cv, o) : NULL;
    return gv ? gv_name(aTHX_ "our:", gv) : NULL;
}

static bool
is_old_array(pTHX_ CV *cv, OP *o)
{
    o = son_strip_null(o);
    return o && !(o->op_private & OPpLVAL_INTRO) && (SON_IS(o, OP_PADAV) || (SON_IS(o, OP_RV2AV) && !son_is_args_array(aTHX_ cv, o)));
}

bool
son_removes_elements(pTHX_ CV *cv, OP *o)
{
    OP *k;
    if (SON_ONE_OF(o, OP_SHIFT, OP_POP, OP_SPLICE, OP_UNDEF)) return SON_HAS_KIDS(o) && is_old_array(aTHX_ cv, SON_FIRST(o));
    if (!SON_IS(o, OP_AASSIGN)) return FALSE;
    o = LAST(o);
    if (is_old_array(aTHX_ cv, o)) return TRUE;
    for (k = SON_HAS_KIDS(o) ? SON_FIRST(o) : NULL; k; k = OpSIBLING(k))
        if (is_old_array(aTHX_ cv, k)) return TRUE;
    return FALSE;
}

bool
son_args_after_removal(pTHX_ CV *cv, IV k, SV *key, bool calls)
{
    enum { FREED = -1 };
    typedef struct { OP *o; IV n; } at_t;         /* an op, and the shifts before it; FREED once what @_ holds may be */
    at_t *work;
    SSize_t from = 0, n = 0, cap = 64;
    son_map *seen = son_map_new(aTHX);
    bool found = FALSE;
    Newx(work, cap, at_t);
    work[n++] = (at_t){ cv == PL_main_cv ? PL_main_start : CvISXSUB(cv) ? NULL : CvSTART(cv), 0 };
    while (from < n && !found) {
        at_t w = work[from++];
        void **met;
        if (!w.o) continue;
        met = son_map_at(aTHX_ seen, w.o, INT2PTR(void *, (w.n + 2) << 3));
        if (*met) continue;
        *met = w.o;
        if (w.n == FREED) found = son_is_args_array(aTHX_ cv, w.o);
        else if (son_removes_elements(aTHX_ cv, w.o)) {
            SV *of = k && SON_IS(w.o, OP_SHIFT) ? son_array_key(aTHX_ cv, SON_FIRST(w.o)) : NULL;
            w.n = k && SON_IS(w.o, OP_SHIFT) && (of ? sv_eq(of, key) : !SvCUR(key)) && w.n < k ? w.n + 1 : FREED;
        }
        if (calls && SON_IS(w.o, OP_ENTERSUB)) w.n = FREED;
        if (n + 2 > cap) {
            cap *= 2;
            Renew(work, cap, at_t);
        }
        work[n++] = (at_t){ w.o->op_next, w.n };
        if (op_class(w.o) == OPclass_LOGOP) work[n++] = (at_t){ cLOGOPx(w.o)->op_other, w.n };
    }
    son_map_free(aTHX_ seen);
    Safefree(work);
    return found;
}

/* THE ARRAYS AND HASHES A BODY CHANGES */

/* whether a reference is taken only for `ref` to name its kind */
/* _iterator_references($cv, $root, $key) -> the `\` ops under $root whose
 * operand reads the foreach iterator $key anywhere in it: `\$x`, `\($x)`,
 * and `\substr($x, 0, 1)`, an lvalue into the same scalar. Not into a call:
 * `\f($x)` is a reference to what f returns, a copy -- whether that copy
 * is itself a reference is the call rule's question. Only a
 * reference: _address_taken also counts a /g match subject and a pos()
 * operand, which alias nothing.
 * _kind_only_ref($srefgen) -> true for `ref \$x`: a reference only `ref`
 * reads, which asks what kind of thing $x is (reftype_of_ref) and makes
 * none -- nothing can outlive a pass or reach the variable through it. */
bool
son_kind_only_ref(OP *o)
{
    OP *k, *p;
    if (!SON_IS(o, OP_SREFGEN)) return FALSE;
    k = under_nulls(SON_FIRST(o), NULL);
    if (!k || !SON_ONE_OF(k, OP_PADSV, OP_GVSV, OP_RV2SV)) return FALSE;
    p = real_parent(o);
    return p && SON_IS(p, OP_REF);
}

bool
son_in_straight_line(OP *o)
{
    while ((o = op_parent(o)))
        if (!SON_ONE_OF(o, OP_LINESEQ, OP_NEXTSTATE, OP_NULL, OP_LEAVE, OP_ENTER, OP_SCOPE, OP_LEAVESUB, OP_SASSIGN, OP_AASSIGN, OP_LIST,
                        OP_PUSHMARK, OP_SREFGEN, OP_REFGEN, OP_ENTERSUB, OP_PRINT, OP_SAY, OP_RETURN, OP_ANONHASH, OP_ANONLIST))
            return FALSE;
    return TRUE;
}

/* a slot's mark: 1 where none is, or how a reference to it is taken ('ref-branch' stays) */
static void
mark_slot(pTHX_ HV *slot, const OP *agg, const char *ref)
{
    HE *he;
    SV *sv;
    if (!agg || !SON_ONE_OF(agg, OP_PADAV, OP_PADHV) || !agg->op_targ) return;
    he = hv_fetch_ent(slot, sv_2mortal(newSVuv(agg->op_targ)), 1, 0);
    sv = HeVAL(he);
    if (!ref) {
        if (!SvOK(sv)) sv_setiv(sv, 1);
    }
    else if (!SvPOK(sv) || strNE(SvPVX(sv), "ref-branch")) sv_setpv(sv, ref);
}

HV *
son_mutated_slots(pTHX_ OP *root)
{
    HV *slot = (HV *)sv_2mortal((SV *)newHV());
    son_ops all = { NULL, 0, 0 }, l = { NULL, 0, 0 }, args = { NULL, 0, 0 };
    SSize_t i, j, k;
    son_subtree_ops(aTHX_ root, &all);
    for (i = 0; i < all.n; i++) {
        OP *op = all.a[i], *kid = SON_HAS_KIDS(op) ? SON_FIRST(op) : NULL;
        if (!kid) continue;
        if (SON_ONE_OF(op, OP_SHIFT, OP_POP, OP_PUSH, OP_UNSHIFT, OP_SPLICE, OP_DELETE)
            || (SON_ONE_OF(op, OP_AELEM, OP_HELEM) && (op->op_flags & OPf_MOD))
            || (SON_IS(op, OP_AV2ARYLEN) && (op->op_flags & (OPf_MOD | OPf_REF)))) {
            OP *agg = SON_IS(kid, OP_PUSHMARK) && OpHAS_SIBLING(kid) ? OpSIBLING(kid) : kid;
            const OPCODE was = SON_IS(agg, OP_NULL) ? agg->op_targ : agg->op_type;
            if ((was == OP_AELEM || was == OP_HELEM) && SON_HAS_KIDS(agg)) agg = SON_FIRST(agg);
            mark_slot(aTHX_ slot, agg, NULL);
        }
        if (SON_ONE_OF(op, OP_SREFGEN, OP_REFGEN) && !son_kind_only_ref(op)) {
            const char *ref = son_in_straight_line(op) ? "ref" : "ref-branch";
            l.n = 0;
            son_push_op(aTHX_ &l, kid);
            for (j = 0; j < l.n; j++) {
                OP *u = l.a[j];
                if (SON_ONE_OF(u, OP_PADAV, OP_PADHV)) mark_slot(aTHX_ slot, u, ref);
                else if (SON_ONE_OF(u, OP_NULL, OP_PUSHMARK)) {
                    if (SON_HAS_KIDS(u) && SON_FIRST(u)) son_push_op(aTHX_ &l, SON_FIRST(u));
                }
                else if (SON_ONE_OF(u, OP_AELEM, OP_HELEM) && SON_HAS_KIDS(u)) mark_slot(aTHX_ slot, under_nulls(SON_FIRST(u), NULL), NULL);
                if (OpHAS_SIBLING(u)) son_push_op(aTHX_ &l, OpSIBLING(u));
            }
        }
        if (SON_IS(op, OP_LEAVELOOP) && SON_IS(kid, OP_ENTERITER) && kid->op_targ) {
            OP *list = NULL;
            bool handed = FALSE;
            l.n = 0;
            son_subtree_ops(aTHX_ kid, &l);
            for (j = 0; j < l.n && !list; j++)
                if (SON_IS(l.a[j], OP_PADAV) && l.a[j]->op_targ) list = l.a[j];
            if (!list) continue;
            l.n = 0;
            son_subtree_ops(aTHX_ op, &l);
            for (j = 0; j < l.n && !handed; j++) {
                if (!SON_IS(l.a[j], OP_ENTERSUB)) continue;
                args.n = 0;
                son_entersub_args(aTHX_ l.a[j], FALSE, &args);
                for (k = 0; k < args.n && !handed; k++) handed = SON_IS(args.a[k], OP_PADSV) && args.a[k]->op_targ == kid->op_targ;
            }
            if (handed) mark_slot(aTHX_ slot, list, NULL);
        }
    }
    Safefree(all.a);
    Safefree(l.a);
    Safefree(args.a);
    return slot;
}

/* THE CYCLES OF THE EXEC ORDER: which one op is on, 0 for none (Tarjan's components, each op visited once a program) */
IV
son_exec_cycle(pTHX_ OP *op)
{
    static son_map *on;                     /* op -> its cycle, from 1 for none */
    static IV cycles;
    typedef struct { OP *o; SSize_t low; int next; bool to_itself; } visit_t;
    visit_t *met = NULL;                    /* in the order they are met */
    SSize_t *open = NULL, *path = NULL, n = 0, nopen = 0, npath = 0, cap = 0;
    son_map *at;
    void **had;
    OP *enter = op;
    if (!on) on = son_map_new(aTHX);
    if ((had = son_map_find(on, op, NULL))) return PTR2IV(*had) - 1;
    at = son_map_new(aTHX);
    for (;;) {
        visit_t *v;
        OP *to;
        SSize_t me, size = 0;
        if (enter) {
            if (n == cap) {
                cap = cap ? cap * 2 : 256;
                Renew(met, cap, visit_t);
                Renew(open, cap, SSize_t);
                Renew(path, cap, SSize_t);
            }
            met[n] = (visit_t){ enter, n, 0, FALSE };
            *son_map_at(aTHX_ at, enter, NULL) = INT2PTR(void *, n + 1);
            open[nopen++] = path[npath++] = n++;
            enter = NULL;
        }
        if (!npath) break;
        me = path[npath - 1];
        v  = &met[me];
        if (v->next < 3) {
            const int way = v->next++;
            OP *loop = way == 2 && SON_IS(v->o, OP_REDO) ? son_jump_loop(aTHX_ v->o, NULL) : NULL;
            to = way == 0 ? v->o->op_next
                : way == 1 ? (op_class(v->o) == OPclass_LOGOP ? cLOGOPx(v->o)->op_other : NULL)
                /* a redo goes back to its loop's body, a bare block's too */
                : loop && op_class(SON_FIRST(loop)) == OPclass_LOOP ? cLOOPx(SON_FIRST(loop))->op_redoop : NULL;
            if (!to) continue;
            if (to == v->o) v->to_itself = TRUE;
            if (son_map_find(on, to, NULL)) continue;         /* (its component is whole) */
            if (!(had = son_map_find(at, to, NULL))) enter = to;
            else if (PTR2IV(*had) - 1 < v->low) v->low = PTR2IV(*had) - 1;
            continue;
        }
        npath--;
        if (npath && v->low < met[path[npath - 1]].low) met[path[npath - 1]].low = v->low;
        if (v->low != me) continue;
        while (open[nopen - 1 - size] != me) size++;
        {
            const IV id = size || v->to_itself ? ++cycles : 0;
            for (; size >= 0; size--) *son_map_at(aTHX_ on, met[open[--nopen]].o, NULL) = INT2PTR(void *, id + 1);
        }
    }
    son_map_free(aTHX_ at);
    Safefree(met);
    Safefree(open);
    Safefree(path);
    return PTR2IV(*son_map_find(on, op, NULL)) - 1;
}
