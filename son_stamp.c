/* ABOUTME: SoN::IR::Stamp in C: the type lattice by number, one object a type. The Perl class
 * ABOUTME: says why each type is where it is. */
#include "son.h"

/* T(type, parent): a tree, each parent's number its place here (-1: a top) */
#define TYPES(T) \
    T(Unknown, NONE) T(None, NONE) T(List, Unknown) T(Scalar, List) T(Void, List) T(Undef, Scalar) T(Str, Scalar) T(Num, Str) T(Int, Num) \
    T(Boolean, Scalar) T(VString, Str) T(DualVar, Scalar) T(Ref, Scalar) T(BlessedRef, Ref) T(Object, BlessedRef) T(Regex, BlessedRef) \
    T(ScalarRef, Ref) T(LValueRef, ScalarRef) T(ArrayRef, Ref) T(HashRef, Ref) T(CodeRef, Ref) T(GlobRef, Ref) \
    T(Array, List) T(Hash, List) T(Code, Unknown) T(Glob, Unknown) T(IO, Unknown) T(Format, Unknown)
enum { T_NONE = -1,
#define T(t, p) T_##t,
    TYPES(T)
#undef T
    NTYPES, MAYBE = 64 };       /* Maybe[T]: T | MAYBE */

static const struct { const char *name; int parent; } types[] = {
#define T(t, p) { #t, T_##p },
    TYPES(T)
#undef T
};
static SV *type_names[2 * MAYBE], *stamps[2 * MAYBE];

/* t is p, or below it by the tree alone */
static bool
under(int t, int p)
{
    for (; t >= 0; t = types[t].parent)
        if (t == p) return TRUE;
    return FALSE;
}

/* _below: c <: p by name, Maybe included */
static bool
below(int c, int p)
{
    if (c == p || c == T_None) return TRUE;
    if (p & MAYBE)             return c == T_Undef || below(c & ~MAYBE, p & ~MAYBE);
    if (c & MAYBE)             return below(T_Undef, p) && below(c & ~MAYBE, p);
    return under(c, p);
}

/* T|Undef: a type already holding undef is itself */
static int
maybe(int t)
{
    if (t == T_Unknown)                return T_Unknown;
    if (t == T_None || t == T_Undef)   return T_Undef;
    return (t & MAYBE) || below(T_Undef, t) ? t : t | MAYBE;
}

bool
son_type_below(int l, int r)
{
    if (l == r || l == T_None) return TRUE;
    return r != T_None && below(l, r);
}

int
son_stamp_meet(int l, int r)
{
    int m, o, d;
    if (l == r)               return l;
    if (l == T_None || r == T_None) return T_None;
    if (son_type_below(l, r)) return l;
    if (son_type_below(r, l)) return r;
    if (!((l | r) & MAYBE))   return T_None;    /* (a tree: nothing is below two that are not each other's) */
    /* Maybe[A] meets B in two parts: A with B, and Undef with B. */
    m = l & MAYBE ? l : r;
    o = l & MAYBE ? r : l;
    d = son_stamp_meet(m & ~MAYBE, o);
    return d == T_None ? son_stamp_meet(T_Undef, o) : d;    /* (never both: they would be each other's) */
}

int
son_stamp_join(int l, int r)
{
    int t;
    if (l == r)      return l;
    if (l == T_None) return r;
    if (r == T_None) return l;
    if (l == T_Undef && r != T_Unknown && below(r, T_Scalar)) return maybe(r);
    if (r == T_Undef && l != T_Unknown && below(l, T_Scalar)) return maybe(l);
    if ((l | r) & MAYBE) {
        l &= ~MAYBE;
        r &= ~MAYBE;
        return maybe(r == T_Undef ? l : l == T_Undef ? r : son_stamp_join(l, r));
    }
    for (t = l; t >= 0; t = types[t].parent)
        if (under(r, t)) return t;
    return T_Unknown;
}

int
son_type_named(pTHX_ SV *name)
{
    STRLEN len;
    const char *s;
    int t, flag = 0;
    if (!SvOK(name)) return -1;
    s = SvPV(name, len);
    if (len > 7 && memEQ(s, "Maybe[", 6) && s[len - 1] == ']') {
        flag = MAYBE;
        s   += 6;
        len -= 7;
    }
    for (t = 0; t < NTYPES; t++)
        if (strlen(types[t].name) == len && memEQ(types[t].name, s, len))
            return !flag ? t : t == T_None || t == T_Unknown || below(T_Undef, t) ? -1 : t | MAYBE;
    return -1;
}

SV *
son_type_name(pTHX_ int t)
{
    if (!type_names[t]) {
        type_names[t] = t & MAYBE ? newSVpvf("Maybe[%s]", types[t & ~MAYBE].name) : newSVpv_share(types[t].name, 0);
        SvREADONLY_on(type_names[t]);
    }
    return type_names[t];
}

SV *
son_stamp_sv(pTHX_ int t)
{
    if (!stamps[t]) {
        SV *body = newSViv(t);
        SvUPGRADE(body, SVt_PVMG);
        SvREADONLY_on(body);
        SvOBJECT_on(body);
        SvSTASH_set(body, (HV *)SvREFCNT_inc(gv_stashpvs("SoN::IR::Stamp", GV_ADD)));
        stamps[t] = newRV_noinc(body);
    }
    return stamps[t];
}

int
son_stamp_type(pTHX_ SV *sv)
{
    IV t;
    if (sv && SvROK(sv) && SvTYPE(SvRV(sv)) == SVt_PVMG && SvIOK(SvRV(sv)) && (t = SvIVX(SvRV(sv))) >= 0 && t < 2 * MAYBE
        && stamps[t] && SvRV(stamps[t]) == SvRV(sv))
        return (int)t;
    croak("not a stamp");
}

XS(xs_stamp_new)
{
    dXSARGS;
    SV *type = NULL;
    int i, t;
    for (i = 1; i + 1 < items; i += 2) {
        if (strNE(SvPV_nolen(ST(i)), "type"))
            croak("Unrecognized parameters for \"SoN::IR::Stamp\" constructor: %" SVf, SVfARG(ST(i)));
        type = ST(i + 1);
    }
    if (!type) croak("Required parameter 'type' is missing for \"SoN::IR::Stamp\" constructor");
    if ((t = son_type_named(aTHX_ type)) < 0) croak("Unknown stamp type: %" SVf, SVfARG(type));
    ST(0) = sv_mortalcopy(son_stamp_sv(aTHX_ t));
    XSRETURN(1);
}

XS(xs_stamp_type)
{
    dXSARGS;
    if (items != 1) croak("type: a stamp is asked");
    ST(0) = sv_mortalcopy(son_type_name(aTHX_ son_stamp_type(aTHX_ ST(0))));
    XSRETURN(1);
}

/* is_subtype_of, join, meet */
XS(xs_stamp_two)
{
    dXSARGS;
    dXSI32;
    int l, r;
    if (items != 2) croak("two stamps are asked");
    l = son_stamp_type(aTHX_ ST(0));
    r = son_stamp_type(aTHX_ ST(1));
    ST(0) = ix == 0 ? boolSV(son_type_below(l, r)) : sv_mortalcopy(son_stamp_sv(aTHX_ ix == 1 ? son_stamp_join(l, r) : son_stamp_meet(l, r)));
    XSRETURN(1);
}

void
son_stamps_boot(pTHX)
{
    CV *cv;
    newXS("SoN::XS::SoN::IR::Stamp::new", xs_stamp_new, __FILE__);
    newXS("SoN::XS::SoN::IR::Stamp::type", xs_stamp_type, __FILE__);
    cv = newXS("SoN::XS::SoN::IR::Stamp::is_subtype_of", xs_stamp_two, __FILE__);
    XSANY.any_i32 = 0;
    cv = newXS("SoN::XS::SoN::IR::Stamp::join", xs_stamp_two, __FILE__);
    XSANY.any_i32 = 1;
    cv = newXS("SoN::XS::SoN::IR::Stamp::meet", xs_stamp_two, __FILE__);
    XSANY.any_i32 = 2;
}
