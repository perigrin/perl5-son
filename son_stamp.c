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
    NTYPES, MAYBE = 64,         /* Maybe[T]: T | MAYBE */
    FIRST_MADE = 2 * MAYBE };   /* from here on: a class's object, or a union with one, as they are met */

static const struct { const char *name; int parent; } types[] = {
#define T(t, p) { #t, T_##p },
    TYPES(T)
#undef T
};
static SV *type_names[FIRST_MADE], **stamps;
static int *plains, ntypes = FIRST_MADE, room;      /* a made type's plain one */
static son_map *number_of;                          /* the object -> its number + 1 */
static HV *answers;                                 /* what Perl said of two types */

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

/* What SoN::MOP::Type's `method` answers of two types, when one is made as
 * the program is read: its number, or whether it is true. Asked once, on a
 * stack of its own (a caller may hold the other's top). */
static int
ask_perl(const char *method, int l, int r, bool is_type)
{
    dTHX;
    char key[64];
    const int len = my_snprintf(key, sizeof key, "%s %d %d", method, l, r);
    SV **kept = hv_fetch(answers, key, len, 0);
    int is;
    if (kept) return (int)SvIV(*kept);
    {
        dSP;
        PUSHSTACKi(PERLSI_REQUIRE);
        ENTER;
        SAVETMPS;
        PUSHMARK(SP);
        EXTEND(SP, 2);
        PUSHs(son_stamp_sv(aTHX_ l));
        PUSHs(son_stamp_sv(aTHX_ r));
        PUTBACK;
        call_method(method, G_SCALAR);
        SPAGAIN;
        is = is_type ? son_stamp_type(aTHX_ TOPs) : SvTRUE(TOPs) ? 1 : 0;
        (void)POPs;
        PUTBACK;
        FREETMPS;
        LEAVE;
        POPSTACK;
    }
    (void)hv_store(answers, key, len, newSViv(is), 0);
    return is;
}
#define MADE(l, r) ((l) >= FIRST_MADE || (r) >= FIRST_MADE)

bool
son_type_below(int l, int r)
{
    if (l == r || l == T_None) return TRUE;
    if (MADE(l, r)) return ask_perl("is_subtype", l, r, FALSE);
    return r != T_None && below(l, r);
}

int
son_stamp_meet(int l, int r)
{
    int m, o, d;
    if (l == r)               return l;
    if (l == T_None || r == T_None) return T_None;
    if (MADE(l, r)) return ask_perl("meet", l, r, TRUE);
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
    if (MADE(l, r)) return ask_perl("join", l, r, TRUE);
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

int
son_type_plain(int t)
{
    if (t >= FIRST_MADE) return plains[t - FIRST_MADE];
    /* (a scalar or none is a scalar still; an array, say, or none is what holds both: List) */
    return (t & MAYBE) && !below(t & ~MAYBE, T_Scalar) ? son_stamp_join(t & ~MAYBE, T_Undef) : t;
}

SV *
son_type_name(pTHX_ int t)
{
    if (t >= FIRST_MADE) t = son_type_plain(t);
    if (!type_names[t]) {
        type_names[t] = t & MAYBE ? newSVpvf("Maybe[%s]", types[t & ~MAYBE].name) : newSVpv_share(types[t].name, 0);
        SvREADONLY_on(type_names[t]);
    }
    return type_names[t];
}

static void
keep(pTHX_ int t, SV *type)
{
    stamps[t] = newSVsv(type);
    *(IV *)son_map_at(aTHX_ number_of, SvRV(type), NULL) = t + 1;
}

/* The types themselves are SoN::MOP::Type's objects, one a name (SoN.pm loads
 * it before this library). */
static void
stamps_load(pTHX)
{
    int t;
    room = FIRST_MADE + 64;
    Newxz(stamps, room, SV *);
    Newxz(plains, room - FIRST_MADE, int);
    number_of = son_map_new(aTHX);
    answers   = newHV();
    for (t = 0; t < FIRST_MADE; t++) {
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
        keep(aTHX_ t, POPs);
        PUTBACK;
        FREETMPS;
        LEAVE;
    }
}

SV *
son_stamp_sv(pTHX_ int t)
{
    if (!stamps) stamps_load(aTHX);
    return stamps[t];
}

/* a type met for the first time: the next number */
static int
number(pTHX_ SV *sv)
{
    SV *plain;
    int is;
    dSP;
    PUSHSTACKi(PERLSI_REQUIRE);
    ENTER;
    SAVETMPS;
    PUSHMARK(SP);
    XPUSHs(sv);
    PUTBACK;
    call_method("plain", G_SCALAR);
    SPAGAIN;
    plain = POPs;
    is    = son_stamp_type(aTHX_ plain);
    PUTBACK;
    FREETMPS;
    LEAVE;
    POPSTACK;
    if (ntypes == room) {
        const int more = room * 2;
        Renew(stamps, more, SV *);
        Renew(plains, more - FIRST_MADE, int);
        room = more;
    }
    plains[ntypes - FIRST_MADE] = is;
    keep(aTHX_ ntypes, sv);
    return ntypes++;
}

int
son_stamp_type(pTHX_ SV *sv)
{
    if (!stamps) stamps_load(aTHX);
    if (sv && SvROK(sv)) {
        void **at = son_map_find(number_of, SvRV(sv), NULL);
        if (at) return (int)*(IV *)at - 1;
        if (sv_derived_from(sv, "SoN::MOP::Type")) return number(aTHX_ sv);
    }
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
