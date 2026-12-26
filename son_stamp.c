/* ABOUTME: The type lattice by number, for the passes in C: each number stands for one object of
 * ABOUTME: SoN::MOP::Type, which says why each type is where it is. */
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

/* The types themselves are SoN::MOP::Type's objects, one a name (SoN.pm loads
 * it before this library). */
static void
stamps_load(pTHX)
{
    int t;
    for (t = 0; t < 2 * MAYBE; t++) {
        dSP;
        const int plain = t & ~MAYBE;
        if (plain >= NTYPES || ((t & MAYBE) && (plain == T_None || plain == T_Unknown || below(T_Undef, plain)))) continue;
        ENTER;
        SAVETMPS;
        PUSHMARK(SP);
        EXTEND(SP, 2);
        PUSHs(newSVpvs_flags("SoN::MOP::Type", SVs_TEMP));
        PUSHs(son_type_name(aTHX_ t));
        PUTBACK;
        call_method("named", G_SCALAR);
        SPAGAIN;
        stamps[t] = newSVsv(POPs);
        PUTBACK;
        FREETMPS;
        LEAVE;
    }
}

SV *
son_stamp_sv(pTHX_ int t)
{
    if (!stamps[T_Unknown]) stamps_load(aTHX);
    return stamps[t];
}

int
son_stamp_type(pTHX_ SV *sv)
{
    int t;
    if (!stamps[T_Unknown]) stamps_load(aTHX);
    if (sv && SvROK(sv))
        for (t = 0; t < MAYBE + NTYPES; t++)
            if (stamps[t] && SvRV(stamps[t]) == SvRV(sv)) return t;
    croak("not a type");
}

/* is_subtype, join, meet: what the C passes ask, for the test that sets it
 * beside SoN::MOP::Type's own answers */
XS(xs_type_two)
{
    dXSARGS;
    dXSI32;
    int l, r;
    if (items != 2) croak("two types are asked");
    l = son_stamp_type(aTHX_ ST(0));
    r = son_stamp_type(aTHX_ ST(1));
    ST(0) = ix == 0 ? boolSV(son_type_below(l, r)) : sv_mortalcopy(son_stamp_sv(aTHX_ ix == 1 ? son_stamp_join(l, r) : son_stamp_meet(l, r)));
    XSRETURN(1);
}

void
son_stamps_boot(pTHX)
{
    CV *cv;
    cv = newXS("SoN::XS::type_is_subtype", xs_type_two, __FILE__);
    XSANY.any_i32 = 0;
    cv = newXS("SoN::XS::type_join", xs_type_two, __FILE__);
    XSANY.any_i32 = 1;
    cv = newXS("SoN::XS::type_meet", xs_type_two, __FILE__);
    XSANY.any_i32 = 2;
}
