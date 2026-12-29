/* ABOUTME: SoN::FromOptree::_step in C: a table by the op's type of the handlers done whole here; an op
 * ABOUTME: with none, or a case its handler leaves, is the Perl step's. The Perl subs say why each rule is. */
#include "son.h"
#include "son_node.h"

typedef struct { CV *cv; OP *op; SV *sim, *factory; HV *ctx; U32 cases; } step_t;
typedef bool (*handler_t)(pTHX_ step_t *w);      /* false: not done, and nothing changed */
static handler_t handlers[MAXO + 1];

/* (_step_cases' bits a handler here looks at) */
enum { REFUSAL = 1, OPERAND_BY_ALIAS = 64, NEW_SCALAR = 128 };

static GV *current_package, *stmt_label, *site, *strict_refs, *seen_going, *opens_here, *tied_scalar, *iter_alias_ref, *alias_operand;
static SV *INT, *STR, *ARRAY, *s_integer, *s_string, *s_dollar, *k_value, *k_stamp, *k_const_type, *k_targ, *k_sigil, *k_symbol, *k_mem;

#define VAR(gv) GvSVn(gv)

/* whether $h{n} is true */
static bool
is_set(pTHX_ HV *h, UV n)
{
    SV **v;
    char key[TYPE_DIGITS(UV) + 1];
    if (!h || !HvUSEDKEYS(h)) return FALSE;
    v = hv_fetch(h, key, my_snprintf(key, sizeof key, "%" UVuf, n), 0);
    return v && SvTRUE(*v);
}

/* whether $ctx->{name}{n} is */
static bool
ctx_set(pTHX_ const step_t *w, const char *name, UV n)
{
    SV **h = hv_fetch(w->ctx, name, strlen(name), 0);
    return h && SvROK(*h) && is_set(aTHX_ (HV *)SvRV(*h), n);
}

static SV *
make(pTHX_ const step_t *w, const char *op, SV **k, SV **v, int n)
{
    son_args a = { k, v, n };
    return son_node_sv(aTHX_ son_factory_make(aTHX_ w->factory, op, &a));
}

static void
push_constant(pTHX_ step_t *w, SV *value, SV *stamp, SV *const_type)
{
    SV *k[SON_MAX_ARGS] = { k_value, k_stamp, k_const_type }, *v[SON_MAX_ARGS] = { value, stamp, const_type };
    son_sim_push(aTHX_ w->sim, make(aTHX_ w, "Constant", k, v, 3));
}

static bool
step_skip(pTHX_ step_t *w)
{
    return !w->cases;
}

static bool
step_pushmark(pTHX_ step_t *w)
{
    if (w->cases) return FALSE;
    son_sim_mark(aTHX_ w->sim);
    return TRUE;
}

static bool
step_nextstate(pTHX_ step_t *w)
{
    COP *const cop = cCOPx(w->op);
    HV *const stash = CopSTASH(cop);
    AV *at;
    if (w->cases) return FALSE;
    if (stash && SvTYPE(stash) == SVt_PVHV && HvNAME_HEK(stash) && HEK_LEN(HvNAME_HEK(stash)))
        sv_setsv(VAR(current_package), sv_2mortal(newSVhek(HvNAME_HEK(stash))));
    sv_setpv(VAR(stmt_label), CopLABEL(cop));
    at = newAV();
    av_push(at, newSVpv(CopFILE(cop), 0));
    av_push(at, newSVuv(CopLINE(cop)));
    av_push(at, newSVsv(VAR(current_package)));
    sv_setsv(VAR(site), sv_2mortal(newRV_noinc((SV *)at)));
    sv_setiv(VAR(strict_refs), CopHINTS_get(cop) & HINT_STRICT_REFS ? 1 : 0);
    return TRUE;
}

/* an integer or a string; what perl folded to another kind is Perl's, as is a scalar it made that a call may store */
static bool
step_const(pTHX_ step_t *w)
{
    SV *sv = w->cases & ~NEW_SCALAR ? NULL : son_sv_of(aTHX_ w->cv, w->op);
    if (sv && (w->cases & NEW_SCALAR) && SvPADTMP(sv)) sv = NULL;
    if (!sv || SvTYPE(sv) >= SVt_REGEXP || SvTYPE(sv) == SVt_INVLIST || SvROK(sv) || SvIMMORTAL_INTERP(sv)) return FALSE;
    if (SvIOK(sv)) push_constant(aTHX_ w, sv_2mortal(SvIsUV(sv) ? newSVuv(SvUVX(sv)) : newSViv(SvIVX(sv))), INT, s_integer);
    else if (SvPOK(sv) && !SvNOK(sv)) push_constant(aTHX_ w, newSVpvn_flags(SvPVX_const(sv), SvCUR(sv), SVs_TEMP | SvUTF8(sv)), STR, s_string);
    else return FALSE;
    return TRUE;
}

/* the name of a glob, or @_ itself; not %ENV's, nor one with no package */
static bool
step_gv(pTHX_ step_t *w)
{
    GV *const gv = w->cases ? NULL : son_op_gv(aTHX_ w->cv, w->op);
    HV *stash;
    if (!gv || !isGV_with_GP(gv) || !(stash = GvSTASH(gv)) || SvTYPE(stash) != SVt_PVHV || !HvNAME_HEK(stash)) return FALSE;
    if (stash == PL_defstash && memEQs(GvNAME(gv), GvNAMELEN(gv), "ENV")) return FALSE;
    if (stash == PL_defstash && memEQs(GvNAME(gv), GvNAMELEN(gv), "_")) {
        SV *k[SON_MAX_ARGS] = { k_stamp }, *v[SON_MAX_ARGS] = { ARRAY };
        son_sim_push(aTHX_ w->sim, make(aTHX_ w, "ArgsSource", k, v, 1));
        return TRUE;
    }
    push_constant(aTHX_ w, sv_2mortal(newSVhek(GvNAME_HEK(gv))), STR, s_string);
    return TRUE;
}

/* how what takes $x's value reads it again (_note_alias_operand) */
static void
note_variable(pTHX_ const step_t *w, SV *node, SV *targ)
{
    HV *note = newHV();
    char key[TYPE_DIGITS(UV) + 1];
    (void)hv_stores(note, "depth", newSViv(son_sim_depth(aTHX_ w->sim) - 1));
    (void)hv_stores(note, "node", newSVsv(node));
    (void)hv_stores(note, "mem", newSVsv(son_sim_memory(aTHX_ w->sim)));
    (void)hv_stores(note, "how", newSVpvs("target"));
    (void)hv_stores(note, "targ", newSVsv(targ));
    (void)hv_store(GvHVn(alias_operand), key, my_snprintf(key, sizeof key, "%" UVuf, PTR2UV(w->op)), newRV_noinc((SV *)note), 0);
}

/* whether an op perl flags as a store (OPf_MOD) only reads the variable: a comparison's operand, or that of an
 * op or call that stores none of them */
static bool
only_reads(pTHX_ OP *op)
{
    OP *o, *slow = op->op_next, *p, *up;
    bool half = FALSE;
    /* (by the order run: the op that takes what is pushed) */
    for (o = op->op_next; o; o = o->op_next) {
        if (SON_ONE_OF(o, OP_PADSV, OP_PADAV, OP_PADHV, OP_CONST, OP_GVSV, OP_NULL)) {
            if (half && (slow = slow->op_next) == o) break;    /* (round a loop) */
            half = !half;
            continue;
        }
        if (SON_ONE_OF(o, OP_EQ, OP_NE, OP_LT, OP_GT, OP_LE, OP_GE, OP_NCMP, OP_SCMP,
                       OP_I_EQ, OP_I_NE, OP_I_LT, OP_I_GT, OP_I_LE, OP_I_GE)
            || son_effect_of(o)->reads_its_operands
            || (SON_IS(o, OP_MULTICONCAT) && (o->op_private & OPpMULTICONCAT_FAKE))) return TRUE;
        break;
    }
    for (p = op_parent(op); p && SON_ONE_OF(p, OP_NULL, OP_COND_EXPR, OP_AND, OP_OR, OP_DOR, OP_SCALAR) && (up = op_parent(p)); ) p = up;
    if (p && SON_ONE_OF(p, OP_ENTERSUB, OP_SORT)) return TRUE;
    p = son_operand_consumer(op);
    return p && son_effect_of(p)->reads_its_operands;
}

/* whether a dereference of the value makes an undef one a new array or hash here (known undef, or a loop's list) */
static bool
may_vivify(pTHX_ const step_t *w, SV *value)
{
    OP *p;
    if (!value || !SvROK(value)) return FALSE;
    if (son_node_of(value)->kind == K_Constant || son_vivifies_foreach_list(w->op)) return TRUE;
    p = op_parent(w->op);
    if (!p || !SON_ONE_OF(p, OP_RV2AV, OP_RV2HV)) return FALSE;
    while ((p = op_parent(p)) && SON_ONE_OF(p, OP_NULL, OP_LIST)) ;
    return p && SON_ONE_OF(p, OP_ENTERITER, OP_MAPSTART, OP_GREPSTART);
}

/* the variable itself, at a memory version (NULL for none) */
static SV *
variable(pTHX_ const step_t *w, SV *targ, PADNAME *name, SV *mem)
{
    SV *symbol = newSVpvn_flags(PadnamePV(name) + 1, PadnameLEN(name) - 1, SVs_TEMP | (PadnameUTF8(name) ? SVf_UTF8 : 0));
    SV *k[SON_MAX_ARGS] = { k_targ, k_sigil, k_symbol }, *v[SON_MAX_ARGS] = { targ, s_dollar, symbol };
    int n = 3;
    if (mem)    { k[n] = k_mem;    v[n++] = mem; }
    return make(aTHX_ w, "LexicalAccess", k, v, n);
}

/* a `my` scalar: the value the walk holds of it, or the variable, for a store or where it lives in memory. Not
 * one tied, captured, a foreach's alias, a field or a `state`; nor a bare `my $x;` */
static bool
step_padsv(pTHX_ step_t *w)
{
    OP *const o = w->op;
    const PADOFFSET targ = o->op_targ;
    const bool intro = cBOOL(o->op_private & OPpLVAL_INTRO), mod = cBOOL(o->op_flags & OPf_MOD);
    const U8 deref = o->op_private & OPpDEREF;
    PADNAME *name;
    SV *key, *value;
    if ((w->cases & ~OPERAND_BY_ALIAS) || (intro && (o->op_flags & OPf_WANT) == OPf_WANT_VOID)) return FALSE;
    name = son_padname(aTHX_ w->cv, targ);
    if (!name || PadnameLEN(name) < 2 || PadnamePV(name)[0] != '$' || PadnameIsFIELD(name) || PadnameIsSTATE(name)) return FALSE;
    if (is_set(aTHX_ GvHV(tied_scalar), targ) || is_set(aTHX_ GvHV(iter_alias_ref), targ)
        || ctx_set(aTHX_ w, "cell_params", targ) || ctx_set(aTHX_ w, "cells", targ)) return FALSE;
    key   = sv_2mortal(newSVuv(targ));
    value = son_sim_lookup(aTHX_ w->sim, key);
    if (value && !SvOK(value)) value = NULL;
    if (ctx_set(aTHX_ w, "addr_taken", targ)) {
        SV *const mem = son_sim_memory(aTHX_ w->sim);
        /* (maybe just stored undef, of which a dereference makes a new hash, array or scalar: _undef_in_memory) */
        if (mod && deref && mem && SvROK(mem) && son_node_of(mem)->kind == K_Assign) return FALSE;
        value = variable(aTHX_ w, key, name, mem);
    }
    else {
        if (mod && (deref == OPpDEREF_AV || deref == OPpDEREF_HV) && may_vivify(aTHX_ w, value)) return FALSE;
        if (!value || (mod && !deref && !only_reads(aTHX_ o))) {
            SV *slot;
            slot = variable(aTHX_ w, key, name, NULL);
            if (!value) son_sim_define(aTHX_ w->sim, key, slot);
            value = slot;
        }
    }
    son_sim_push(aTHX_ w->sim, value);
    if ((w->cases & OPERAND_BY_ALIAS) && !intro) note_variable(aTHX_ w, value, key);
    return TRUE;
}

/* _step($cv, $op, $sim, $factory, $opmap, $ctx) -> ($next_op, $signal) */
XS(xs_step)
{
    static CV *perl;
    dXSARGS;
    step_t w;
    handler_t f;
    PERL_UNUSED_VAR(cv);
    if (items != 6) croak_xs_usage(cv, "cv, op, sim, factory, opmap, ctx");
    w.op = son_op(aTHX_ ST(1));
    /* (where a program can see a value go, Perl's step says where each does) */
    /* (Perl keeps where the `my` an open fills ends: FromOptree.pm, _my_begins) */
    f = w.op && !SvTRUE(GvSVn(seen_going))
        && !(w.op->op_type == OP_PADSV && (w.op->op_private & OPpLVAL_INTRO) && SvTRUE(GvSVn(opens_here))) ? handlers[w.op->op_type] : NULL;
    if (f) {
        w.cv      = (CV *)son_sv(aTHX_ ST(0));
        w.sim     = ST(2);
        w.factory = ST(3);
        w.ctx     = (HV *)SvRV(ST(5));
        w.cases   = son_step_cases(aTHX_ w.op);
        w.cases  &= ~REFUSAL;    /* (_refuse_step refuses none of the ops here) */
        if (w.cv && f(aTHX_ &w)) {
            ST(0) = son_b_op(aTHX_ w.op->op_next);
            ST(1) = sv_2mortal(newSVpvs("handled"));
            XSRETURN(2);
        }
    }
    if (!perl) {
        SV **of = hv_fetchs(get_hv("SoN::XS::PERL", GV_ADD), "SoN::FromOptree::_step", 0);
        if (!of || !SvROK(*of)) croak("no Perl step to hand an op to");
        perl = (CV *)SvREFCNT_inc_simple_NN(SvRV(*of));
    }
    /* (its arguments and answer are ours) */
    PUSHMARK(SP - items);
    call_sv((SV *)perl, GIMME_V);
}

void
son_steps_boot(pTHX)
{
#define SCALAR(gv, name) gv = gv_fetchpvs(name, GV_ADDMULTI, SVt_PV)
#define HASH(gv, name)   gv = gv_fetchpvs(name, GV_ADDMULTI, SVt_PVHV)
    static const U16 skipped[] = { OP_NULL, OP_STUB, OP_ENTER, OP_LEAVE, OP_UNSTACK, OP_SCOPE, OP_LINESEQ, OP_METHSTART, OP_ARGCHECK };   /* (OP_LIST is the Perl step's: an inner one has a mark) */
    unsigned i;
    SCALAR(current_package, "SoN::FromOptree::CURRENT_PACKAGE");
    SCALAR(stmt_label,      "SoN::FromOptree::STMT_LABEL");
    SCALAR(site,            "SoN::IR::NodeFactory::SITE");
    SCALAR(strict_refs,     "SoN::IR::NodeFactory::STRICT_REFS");
    SCALAR(seen_going,      "SoN::FromOptree::SEEN_GOING");
    SCALAR(opens_here,      "SoN::FromOptree::OPENS_HERE");
    HASH(tied_scalar,       "SoN::FromOptree::TIED_SCALAR");
    HASH(iter_alias_ref,    "SoN::FromOptree::ITER_ALIAS_REF");
    HASH(alias_operand,     "SoN::FromOptree::ALIAS_OPERAND");
#undef SCALAR
#undef HASH
    INT = son_stamp_sv(aTHX_ son_type_named(aTHX_ newSVpvs_flags("Int", SVs_TEMP)));
    STR = son_stamp_sv(aTHX_ son_type_named(aTHX_ newSVpvs_flags("Str", SVs_TEMP)));
    ARRAY = son_stamp_sv(aTHX_ son_type_named(aTHX_ newSVpvs_flags("Array", SVs_TEMP)));
    s_dollar     = newSVpvn_utf8("$", 1, 1);             /* (perl flags a pad's name so) */
    k_targ       = newSVpvs_share("targ");
    k_sigil      = newSVpvs_share("sigil");
    k_symbol     = newSVpvs_share("symbol");
    k_mem        = newSVpvs_share("mem");
    s_integer    = newSVpvs_share("integer");
    s_string     = newSVpvs_share("string");
    k_value      = newSVpvs_share("value");
    k_stamp      = newSVpvs_share("stamp");
    k_const_type = newSVpvs_share("const_type");
    for (i = 0; i < C_ARRAY_LENGTH(skipped); i++) handlers[skipped[i]] = step_skip;
    handlers[OP_PUSHMARK]  = step_pushmark;
    handlers[OP_NEXTSTATE] = handlers[OP_DBSTATE] = step_nextstate;
    handlers[OP_CONST]     = step_const;
    handlers[OP_GV]        = step_gv;
    handlers[OP_PADSV]     = step_padsv;
    newXS("SoN::XS::SoN::FromOptree::_step", xs_step, __FILE__);
}
