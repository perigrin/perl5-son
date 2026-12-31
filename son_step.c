/* ABOUTME: SoN::FromOptree's per-op rules in C: which of the step's rare rules an op may need, by
 * ABOUTME: what the op alone says. */

/* _op_reads_through_ref($op) -> true for an rv2av or rv2hv of what is not a glob
 * (`@$r`, `%{ $h->{k} }`) that READS: not marked for a write, or marked
 * only by keys or values (which reset the iterator, and read), or by
 * sprintf or printf (which only read). Not each:
 * its hash is the one it walks, pass after pass, no read of it standing. */

/* _op_whole_deref_may_die($op) -> true for an rv2av or rv2hv of what is not
 * a glob that reads the WHOLE array or hash in an rvalue context -- neither
 * OPf_REF (an element's container, a slice's, $#) nor OPf_MOD (foreach,
 * map, grep, keys, values, each, a call's argument: perl makes the
 * aggregate there). Measured: `@$x > 0`, `"@$x"`, `my @c = @$x`, `%$h ?
 * 1 : 0`, `sort @$x`, `return @$x` die of an undef $x under strict refs
 * ("Can't use an undefined value as an ARRAY reference"), and of a string
 * ("Can't use string ("3") as an ARRAY ref while "strict refs" in use");
 * without strict an undef reads as empty and is left undef.
 * Not of what is never other than the aggregate: a glob (`@P`), a list
 * perl folded to a constant array (`("a" .. "c")`), a fresh [...] or {...},
 * a reference just taken.
 * (sprintf's and printf's operands are OPf_MOD and only read: perl makes
 * the array of an undef one, and dies of a string) */
#include "son.h"

/* A private flag's bits on each op, by B::Op_private's names: asked of perl once a flag. */
typedef struct { const char *name; U8 mask[MAXO + 1]; } flag_t;
static flag_t *flags;
static int nflags;
static int DEREF, LVAL_DEFER, MAYBE_LVSUB, LVAL_INTRO, SPLIT_LEX, TRUEBOOL, BOOLNEG, TARGET_MY;

static bool
is_flag(pTHX_ SV *v, const char *name)
{
    SV **def;
    if (!v || !SvOK(v)) return FALSE;
    if (!SvROK(v)) return strEQ(SvPV_nolen(v), name);
    def = hv_fetchs((HV *)SvRV(v), "mask_def", 0);
    return def && SvOK(*def) && strEQ(SvPV_nolen(*def), name);
}

static int
flag_no(pTHX_ const char *name)
{
    flag_t *f;
    HV *bits;
    int i;
    for (i = 0; i < nflags; i++)
        if (strEQ(flags[i].name, name)) return i;
    load_module(PERL_LOADMOD_NOIMPORT, newSVpvs("B::Op_private"), NULL);
    bits = get_hv("B::Op_private::bits", GV_ADD);
    Renew(flags, nflags + 1, flag_t);
    f = &flags[nflags];
    Zero(f, 1, flag_t);
    f->name = savepv(name);
    for (i = 0; i < MAXO; i++) {
        SV **of = hv_fetch(bits, PL_op_name[i], strlen(PL_op_name[i]), 0);
        HE *he;
        if (!of || !SvROK(*of)) continue;
        hv_iterinit((HV *)SvRV(*of));
        while ((he = hv_iternext((HV *)SvRV(*of)))) {
            SV *v = HeVAL(he);
            SV **mask;
            if (!is_flag(aTHX_ v, name)) continue;
            mask = SvROK(v) ? hv_fetchs((HV *)SvRV(v), "bitmask", 0) : NULL;
            f->mask[i] = mask ? (U8)SvIV(*mask) : (U8)(1 << SvIV(hv_iterkeysv(he)));
        }
    }
    return nflags++;
}

#define HAS(o, f)  ((o)->op_private & flags[f].mask[(o)->op_type])

bool
son_flag_on(pTHX_ OP *o, const char *name)
{
    const int f = flag_no(aTHX_ name);
    return cBOOL(HAS(o, f));
}

/* What an op's name alone says: worked out once a type. */
enum { REFUSED = 1, OPERAND = 2, NOT_CONSUMER = 4, KIND = 8, NOT_LOCAL = 16, PREINC = 32, NO_TARGET = 64, DECLARES = 128 };
static U8 by_type[MAXO + 1];

static bool
one_of(const char *n, const char *list)      /* " a b c " */
{
    const STRLEN len = strlen(n);
    const char *at = list;
    while ((at = strstr(at, n))) {
        if (at[-1] == ' ' && at[len] == ' ') return TRUE;
        at++;
    }
    return FALSE;
}

static bool
begins(const char *n, const char *const *with)
{
    for (; *with; with++) if (strnEQ(n, *with, strlen(*with))) return TRUE;
    return FALSE;
}

void
son_step_boot(pTHX)
{
    static const char *const holds[] = { "leave", "enter", "lineseq", "scope", "entersub", "pushmark", "refgen", "srefgen", "null", "list", NULL };
    int i;
    DEREF       = flag_no(aTHX_ "OPpDEREF");
    LVAL_DEFER  = flag_no(aTHX_ "OPpLVAL_DEFER");
    MAYBE_LVSUB = flag_no(aTHX_ "OPpMAYBE_LVSUB");
    LVAL_INTRO  = flag_no(aTHX_ "OPpLVAL_INTRO");
    SPLIT_LEX   = flag_no(aTHX_ "OPpSPLIT_LEX");
    TRUEBOOL    = flag_no(aTHX_ "OPpTRUEBOOL");
    BOOLNEG     = flag_no(aTHX_ "OPpINDEX_BOOLNEG");
    TARGET_MY   = flag_no(aTHX_ "OPpTARGET_MY");
    for (i = 0; i < MAXO; i++) {
        const char *n = PL_op_name[i];
        U8 is = 0;
        if (one_of(n, " aelemfast multideref sprintf prtf multiconcat enteriter ")) is |= REFUSED;
        if (one_of(n, " padsv gvsv rv2sv aslice hslice padav padhv rv2av rv2hv values aelem helem multideref aelemfast_lex ")) is |= OPERAND;
        if (begins(n, holds) || one_of(n, " subst trans transr chomp chop schomp schop undef pos vec local ")) is |= NOT_CONSUMER;
        if (one_of(n, " rv2av rv2hv rv2sv aelem helem aslice hslice exists av2arylen delete kvaslice kvhslice ")) is |= KIND;
        if (one_of(n, " pushmark entersub ")) is |= NOT_LOCAL;
        if (one_of(n, " preinc predec i_preinc i_predec ")) is |= PREINC;
        if (one_of(n, " sassign sort aassign ")) is |= NO_TARGET;
        if ((strnEQ(n, "pad", 3) || strEQ(n, "enteriter")) && flags[LVAL_INTRO].mask[i] == OPpLVAL_INTRO) is |= DECLARES;
        by_type[i] = is;
    }
}

/* a flag no handler of the op reads */
static bool
is_unread(OP *o)
{
    if (HAS(o, MAYBE_LVSUB)) return TRUE;
    if (HAS(o, LVAL_DEFER) && !SON_IS(o, OP_AELEM) && !SON_IS(o, OP_HELEM)) return TRUE;
    if (HAS(o, DEREF))
        switch (o->op_type) {
        case OP_PADSV: case OP_GVSV: case OP_RV2SV: case OP_AELEM: case OP_HELEM: case OP_ENTERSUB: case OP_RV2GV: break;
        default: return TRUE;
        }
    return FALSE;
}

bool
son_is_a_local(pTHX_ OP *o)
{
    const U8 is = by_type[o->op_type];
    if ((is & NOT_LOCAL) || ((is & DECLARES) && (o->op_private & OPpLVAL_INTRO)) || son_stores_its_targ(aTHX_ o)) return FALSE;
    if (SON_IS(o, OP_SPLIT) && HAS(o, SPLIT_LEX)) return FALSE;
    return cBOOL(HAS(o, LVAL_INTRO));
}

/* an operand of sprintf or printf (_op_formatted) */
static bool
op_formatted(OP *o)
{
    do o = op_parent(o);
    while (o && SON_ONE_OF(o, OP_NULL, OP_COND_EXPR, OP_AND, OP_OR, OP_DOR));
    return o && (SON_IS(o, OP_SPRINTF) || SON_IS(o, OP_PRTF));
}

bool
son_whole_deref_may_die(OP *o)
{
    OP *k = SON_HAS_KIDS(o) && (SON_IS(o, OP_RV2AV) || SON_IS(o, OP_RV2HV)) ? SON_FIRST(o) : NULL;
    if (!k || (o->op_flags & OPf_REF) || ((o->op_flags & OPf_MOD) && !op_formatted(o))) return FALSE;
    while ((SON_IS(k, OP_SCOPE) || SON_IS(k, OP_LEAVE)) && cLISTOPx(k)->op_last) k = cLISTOPx(k)->op_last;
    switch (k->op_type) {
    case OP_GV: case OP_CONST: case OP_ANONLIST: case OP_ANONHASH: case OP_REFGEN: case OP_SREFGEN: return FALSE;
    }
    return TRUE;
}

bool
son_reads_through_ref(OP *o)
{
    if (!(SON_IS(o, OP_RV2AV) || SON_IS(o, OP_RV2HV)) || !SON_HAS_KIDS(o) || !SON_FIRST(o) || SON_IS(SON_FIRST(o), OP_GV)) return FALSE;
    if (!(o->op_flags & OPf_MOD) || op_formatted(o)) return TRUE;
    o = op_parent(o);
    return o && (SON_IS(o, OP_KEYS) || SON_IS(o, OP_VALUES));
}

bool
son_readonly_off_wire(pTHX_ OP *o)
{
    return son_may_push_readonly(o) && !(SON_IS(o, OP_UNDEF) && !SON_HAS_KIDS(o));
}

/* _readonly_unmarked($op) -> true for such an op whose value is not marked
 * ReadOnly (_mark_readonly): its consumer does not alias it (it is under a
 * ?:, say), or it is a match in list context */
bool
son_readonly_unmarked(pTHX_ OP *o)
{
    if (!son_readonly_off_wire(aTHX_ o)) return FALSE;
    if (!son_aliasing_consumer(o)) return TRUE;
    return SON_IS(o, OP_MATCH) && (o->op_flags & OPf_WANT) != OPf_WANT_SCALAR;
}

/* a new scalar that what takes the op's value aliases */
static bool
is_aliased_copy(OP *o)
{
    OP *up = o, *c, *p;
    while ((p = op_parent(up)) && SON_IS(p, OP_SCALAR)) up = p;
    if (!son_aliasing_consumer(up)) return FALSE;
    for (c = op_parent(up); c && (SON_IS(c, OP_NULL) || SON_IS(c, OP_LIST)) && (p = op_parent(c)); ) c = p;
    /* (a foreach's own iterator is no item) */
    if (!c || (SON_IS(c, OP_ENTERITER) && op_parent(up) == c)) return FALSE;
    return !SON_IS(o, OP_GV) && !son_may_push_readonly(o) && son_pushes_new_value(o);
}

/* _step_cases($op) -> WHICH OF THE STEP'S RARE RULES THE OP MAY NEED, by what
 * the op alone says, as bits: nearly every op needs none.
 *     1  a refusal (_refuse_step)         2  a `local`
 *     4  stores its targ                  8  a storing op (_what_it_stores)
 *    16  a boolean index                 32  its result is its target (_alias_result_target)
 *    64  an operand read by alias (_note_alias_operand)
 *   128  a new scalar its consumer aliases (_mark_copy)
 *   256  perl's yes, no or undef, aliased (_mark_readonly)
 *   512  has operands to read again (_reread_alias_operand_stored_later)
 *  1024  may dereference a value of another kind (_deref_kind_dies)
 *  2048  _op_whole_deref_may_die       4096  _op_reads_through_ref */
U32
son_step_cases(pTHX_ OP *o)
{
    const U8 is = by_type[o->op_type];
    const bool kids = cBOOL(SON_HAS_KIDS(o)), value = (o->op_flags & OPf_WANT) != OPf_WANT_VOID;
    U32 cases = 0;
    if ((o->op_private & OPpLVAL_INTRO) || (is & REFUSED) || (SON_IS(o, OP_ENTERSUB) && HAS(o, DEREF)) || is_unread(o)) cases |= 1;
    if (son_is_a_local(aTHX_ o)) cases |= 2;
    if (o->op_targ && son_stores_its_targ(aTHX_ o)) cases |= 4;
    if (SON_IS(o, OP_MATCH) && (cPMOPx(o)->op_pmflags & PMf_GLOBAL)) cases |= 8;
    if ((SON_IS(o, OP_INDEX) || SON_IS(o, OP_RINDEX)) && (HAS(o, TRUEBOOL) || HAS(o, BOOLNEG))) cases |= 16;
    if (value) {
        if (SON_IS(o, OP_PADSV_STORE)
            || (SON_IS(o, OP_SASSIGN) && kids && !(o->op_private & OPpASSIGN_BACKWARDS))
            || (o->op_targ && HAS(o, TARGET_MY))
            || ((is & PREINC) && kids)
            || ((o->op_flags & OPf_STACKED)
                && ((op_class(o) == OPclass_BINOP && !(is & NO_TARGET)) || (SON_IS(o, OP_MULTICONCAT) && kids)))) cases |= 32;
        if (is & OPERAND) cases |= 64;
        if (is_aliased_copy(o)) cases |= 128;
    }
    if (son_readonly_off_wire(aTHX_ o) && !son_readonly_unmarked(aTHX_ o)) cases |= 256;
    if (kids && !(is & NOT_CONSUMER) && op_class(o) != OPclass_LOGOP) cases |= 512;
    if (kids && (is & KIND)) cases |= 1024;
    if (son_whole_deref_may_die(o)) cases |= 2048;
    if (son_reads_through_ref(o)) cases |= 4096;
    return cases;
}
