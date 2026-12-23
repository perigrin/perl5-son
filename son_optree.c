/* ABOUTME: The optree as the producer reads it: B's objects to and from their ops, and the
 * ABOUTME: small questions every module asks of an op. */
#include "son.h"

OP *
son_op(pTHX_ SV *b)
{
    return SvROK(b) ? INT2PTR(OP *, SvIV(SvRV(b))) : NULL;
}

/* B's opclassnames, in the order of core's OPclass. */
static const char *const op_classes[] = {
    "B::NULL", "B::OP", "B::UNOP", "B::BINOP", "B::LOGOP", "B::LISTOP", "B::PMOP", "B::SVOP",
    "B::PADOP", "B::PVOP", "B::LOOP", "B::COP", "B::METHOP", "B::UNOP_AUX"
};

SV *
son_b_op(pTHX_ OP *o)
{
    SV *b = sv_newmortal();
    sv_setiv(newSVrv(b, op_classes[op_class(o)]), PTR2IV(o));
    return b;
}

OP *
son_strip_null(OP *o)
{
    while (o && SON_IS(o, OP_NULL) && SON_HAS_KIDS(o) && SON_FIRST(o) && !OpHAS_SIBLING(SON_FIRST(o)))
        o = SON_FIRST(o);
    return o;
}

/* B's svclassnames, by SvTYPE. */
static const char *const sv_classes[] = {
    "B::NULL", "B::IV", "B::NV", "B::PV", "B::INVLIST", "B::PVIV", "B::PVNV", "B::PVMG", "B::REGEXP",
    "B::GV", "B::PVLV", "B::AV", "B::HV", "B::CV", "B::FM", "B::IO", "B::OBJ"
};

static bool
is_special(pTHX_ const SV *sv)
{
    return !sv || SvIMMORTAL_INTERP(sv) || sv == (SV *)pWARN_ALL || sv == (SV *)pWARN_NONE || sv == (SV *)pWARN_STD;
}

SV *
son_sv(pTHX_ SV *b)
{
    if (!SvROK(b) || sv_derived_from(b, "B::SPECIAL"))
        return NULL;
    return INT2PTR(SV *, SvIV(SvRV(b)));
}

SV *
son_b_sv(pTHX_ SV *sv)
{
    SV *b = sv_newmortal();
    if (is_special(aTHX_ sv))
        croak("son_b_sv: a special SV");
    sv_setiv(newSVrv(b, sv_classes[SvTYPE(sv)]), PTR2IV(sv));
    return b;
}

OP *
son_root(pTHX_ CV *cv)
{
    if (cv == PL_main_cv)
        return PL_main_root;
    return CvISXSUB(cv) ? NULL : CvROOT(cv);
}

PADNAME *
son_padname(pTHX_ CV *cv, PADOFFSET targ)
{
    PADNAMELIST *names;
    if (CvISXSUB(cv) || !CvPADLIST(cv))
        return NULL;
    names = PadlistNAMES(CvPADLIST(cv));
    return targ <= (PADOFFSET)PadnamelistMAX(names) ? PadnamelistARRAY(names)[targ] : NULL;
}

SV *
son_pad_sv(pTHX_ CV *cv, PADOFFSET ix)
{
    PAD *pad;
    if (CvISXSUB(cv) || !CvPADLIST(cv) || PadlistMAX(CvPADLIST(cv)) < 1)
        return NULL;
    pad = PadlistARRAY(CvPADLIST(cv))[1];
    return pad && (SSize_t)ix <= AvFILLp(pad) ? AvARRAY(pad)[ix] : NULL;
}

GV *
son_op_gv(pTHX_ CV *cv, OP *o)
{
    SV *sv = NULL;
    if (op_class(o) == OPclass_SVOP)
        sv = cSVOPx(o)->op_sv;
    if (!sv) {
        const PADOFFSET ix = op_class(o) == OPclass_PADOP ? cPADOPx(o)->op_padix : o->op_targ;
        sv = ix ? son_pad_sv(aTHX_ cv, ix) : NULL;
    }
    if (!sv)
        return NULL;
    if (SvTYPE(sv) == SVt_PVGV || SvTYPE(sv) == SVt_PVLV)
        return (GV *)sv;
    /* (a direct call's callee: gv[IV \&main::foo]) */
    return SvROK(sv) && SvTYPE(SvRV(sv)) == SVt_PVCV ? CvGV((CV *)SvRV(sv)) : NULL;
}

CV *
son_gv_cv(pTHX_ GV *gv)
{
    CV *cv = gv && isGV_with_GP(gv) ? GvCV(gv) : NULL;
    return cv && son_root(aTHX_ cv) ? cv : NULL;
}

void
son_push_op(pTHX_ son_ops *l, OP *o)
{
    if (l->n == l->cap) {
        l->cap = l->cap ? l->cap * 2 : 16;
        Renew(l->a, l->cap, OP *);
    }
    l->a[l->n++] = o;
}

void
son_subtree_ops(pTHX_ OP *root, son_ops *l)
{
    SSize_t i = l->n;
    if (root)
        son_push_op(aTHX_ l, root);
    for (; i < l->n; i++)
        if (SON_HAS_KIDS(l->a[i])) {
            OP *k;
            for (k = SON_FIRST(l->a[i]); k; k = OpSIBLING(k))
                son_push_op(aTHX_ l, k);
        }
}

struct son_map { size_t n, cap; struct { const void *a, *b; void *v; } *e; };

#define HASH(a, b) ((PTR2UV(a) >> 3) * 0x9E3779B97F4A7C15u ^ (PTR2UV(b) >> 3) * 0xC2B2AE3D27D4EB4Fu)

son_map *
son_map_new(pTHX)
{
    son_map *m;
    Newxz(m, 1, son_map);
    m->cap = 256;
    Newxz(m->e, m->cap, __typeof__(*m->e));
    return m;
}

static size_t
map_slot(const son_map *m, const void *a, const void *b)
{
    UV h = HASH(a, b);
    size_t i = (h ^ h >> 32) & (m->cap - 1);
    while (m->e[i].a && (m->e[i].a != a || m->e[i].b != b))
        i = (i + 1) & (m->cap - 1);
    return i;
}

void
son_map_free(pTHX_ son_map *m)
{
    Safefree(m->e);
    Safefree(m);
}

void **
son_map_find(son_map *m, const void *a, const void *b)
{
    const size_t i = map_slot(m, a, b);
    return m->e[i].a ? &m->e[i].v : NULL;
}

/* (the place returned is good until the next call: another may move them all) */
void **
son_map_at(pTHX_ son_map *m, const void *a, const void *b)
{
    size_t i;
    if (m->n * 2 >= m->cap) {
        son_map old = *m;
        m->cap *= 2;
        Newxz(m->e, m->cap, __typeof__(*m->e));
        for (i = 0; i < old.cap; i++)
            if (old.e[i].a) {
                size_t j = map_slot(m, old.e[i].a, old.e[i].b);
                Copy(&old.e[i], &m->e[j], 1, __typeof__(*m->e));
            }
        Safefree(old.e);
    }
    i = map_slot(m, a, b);
    if (!m->e[i].a) {
        m->e[i].a = a;
        m->e[i].b = b;
        m->n++;
    }
    return &m->e[i].v;
}
