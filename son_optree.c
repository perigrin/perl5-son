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
