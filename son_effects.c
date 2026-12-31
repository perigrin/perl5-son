/* ABOUTME: B::SoN::EffectTable in C: what each perl builtin does to memory and the world,
 * ABOUTME: and what an op pushes or stores into. The Perl module says why, fact by fact. */

/* reads_at_version($name) -> true when the builtin's value is of state it
 * reads at a memory version: its Call (or RefType, for `ref`) takes the
 * current memory as its last input and is left to float. */
#include "son.h"

enum {
    ROW = 1, WRITES = 2, IS_VERSION = 4, FAULTS = 8, PURE = 16, OWN_HANDLER = 32, OWN_VERSION = 64,
    ELSEWHERE = 128, READS_ITS_OPERANDS = 256, NEW_VALUE = 512, READONLY = 1024
};
#define READS(what)   (SON_READS_##what << 16)
#define STORES(which) (SON_STORES_##which << 20)

/* Each builtin's facts, by perl's name for its op: what lib/B/SoN/EffectTable.pm says
 * of each and why. A later line adds to an earlier. */
static const struct { unsigned facts; const char *names; } facts[] = {
    { ROW | WRITES | IS_VERSION,
        "open close binmode prtf read sysread syswrite sysopen sysseek seek getc truncate flock "
        "opendir readdir closedir rewinddir seekdir open_dir chdir chroot mkdir rmdir unlink rename "
        "link symlink chmod chown utime umask system exec fork wait waitpid kill sleep alarm setpgrp "
        "setpriority syscall socket connect bind listen accept shutdown send recv pipe_op sockpair "
        "ssockopt dbmopen dbmclose fcntl ioctl " },
    { ROW | WRITES,
        "srand formline reset study lock weaken unweaken " },
    { ROW | WRITES,
        "rand backtick " },
    { ROW | WRITES | IS_VERSION,
        "bless " },
    { ROW | WRITES | IS_VERSION,
        "require dofile tie untie " },
    { ROW | WRITES | IS_VERSION,
        "open close " },
    { ROW | WRITES | IS_VERSION | READS(HANDLE),
        "readline eof " },
    { ROW | READS(HANDLE),
        "tell " },
    { ROW | WRITES,
        "select " },
    { ROW | WRITES | IS_VERSION,
        "overload_binop " },
    { ROW | WRITES | IS_VERSION,
        "warn " },
    { ROW | READS(STACK),
        "caller " },
    { ROW | READS(VARIABLE),
        "pos " },
    { ROW | READS(OBJECT_CLASS),
        "ref reftype blessed reftype_of_ref " },
    { ROW | READS(CLOCK),
        "time " },
    { ROW | READS(EXTERNAL),
        "sub_defined localtime gmtime glob tied tms getlogin stat lstat readlink fileno telldir ftis "
        "ftsize ftdir ftfile ftlink ftzero ftchr ftmtime fteread fteexec " },
    { ROW | READS(EXTERNAL),
        "ftatime ftbinary ftblk ftctime fteowned ftewrite ftpipe ftrexec ftrowned ftrread ftrwrite "
        "ftsgid ftsock ftsuid ftsvtx fttext fttty getsockname getpeername gsockopt " },
    { ROW | WRITES | IS_VERSION | READS(HANDLE),
        "rcatline " },
    { ROW | WRITES,
        "sselect " },
    { ROW | FAULTS,
        "log sqrt " },
    { PURE,
        "substr index rindex uc ucfirst lc lcfirst fc quotemeta sprintf join pack unpack reverse "
        "refaddr is_weak is_bool is_tainted abs int sin cos atan2 exp ceil floor chr ord hex oct crypt "
        "prototype runcv anonconst " },
    { OWN_HANDLER,
        "push pop shift unshift splice delete each undef local chomp chop print say die exit eval "
        "set_arylen vec write subst preinc predec postinc postdec i_preinc i_predec i_postinc "
        "i_postdec lvref lvavref lvrefslice substr_left " },
    { OWN_VERSION,
        "push pop shift unshift splice " },
    { ELSEWHERE,
        "keys values aeach akeys avalues sort split entersub arylen grepstart mapstart allstart "
        "anystart coreargs custom " },
    { READS_ITS_OPERANDS,
        "sprintf prtf is_bool blessed refaddr reftype is_weak ceil floor stringify is_tainted " },
    { NEW_VALUE,
        "const undef add subtract multiply divide modulo pow negate abs int sqrt sin cos exp log atan2 "
        "hex oct i_add i_subtract i_multiply i_divide i_modulo i_negate concat stringify length index "
        "rindex ord chr lc uc lcfirst ucfirst fc quotemeta sprintf join crypt lt gt le ge eq ne ncmp "
        "slt sgt sle sge seq sne scmp i_lt i_gt i_le i_ge i_eq i_ne i_ncmp not xor bit_and bit_or "
        "bit_xor nbit_and nbit_or nbit_xor sbit_and sbit_or sbit_xor complement ncomplement "
        "scomplement left_shift right_shift defined ref refaddr reftype blessed exists is_bool is_weak "
        "ceil floor srefgen refgen anonlist anonhash anoncode emptyavhv postinc postdec i_postinc "
        "i_postdec time localtime gmtime rand srand wantarray caller pack unpack match qr split "
        "readline schomp schop chomp chop trans transr range flop keys mapwhile push unshift subst gv "
        "rv2gv av2arylen stub entereval require dofile backtick readpipe print say prtf glob " },
    { READONLY,
        "defined not exists lt gt le ge eq ne slt sgt sle sge seq sne i_lt i_gt i_le i_ge i_eq i_ne "
        "xor isa wantarray ref match is_bool is_weak blessed eof " },
    { STORES(ALL),
        "chomp chop pipe_op sockpair " },
    { STORES(FIRST),
        "schomp schop open opendir socket accept " },
    { STORES(SECOND),
        "read sysread recv " },
};


static HV *by_name;                       /* name -> a son_effect, in its PV */
static son_effect of_type[MAXO + 1];      /* the same, by op type */
static const son_effect nothing;

static void
add(pTHX_ const char *name, STRLEN len, unsigned f)
{
    SV *sv = *hv_fetch(by_name, name, len, 1);
    son_effect *e;
    if (!SvPOK(sv))
        sv_setpvn(sv, (const char *)&nothing, sizeof nothing);
    e = (son_effect *)SvPVX(sv);
    e->row                |= !!(f & ROW);
    e->writes             |= !!(f & WRITES);
    e->version            |= !!(f & IS_VERSION);
    e->faults             |= !!(f & FAULTS);
    e->pure               |= !!(f & PURE);
    e->own_handler        |= !!(f & OWN_HANDLER);
    e->own_version        |= !!(f & OWN_VERSION);
    e->elsewhere          |= !!(f & ELSEWHERE);
    e->reads_its_operands |= !!(f & READS_ITS_OPERANDS);
    e->new_value          |= !!(f & NEW_VALUE);
    e->readonly           |= !!(f & READONLY);
    if ((f >> 16) & 15) e->reads           = (f >> 16) & 15;
    if ((f >> 20) & 15) e->stores_operands = (f >> 20) & 15;
}

void
son_effects_boot(pTHX)
{
    unsigned i;
    int t;
    by_name = newHV();
    for (i = 0; i < C_ARRAY_LENGTH(facts); i++) {
        const char *s = facts[i].names, *end;
        for (; *s; s = end + 1) {
            for (end = s; *end != ' '; end++)
                ;
            add(aTHX_ s, end - s, facts[i].facts);
        }
    }
    for (t = 0; t <= OP_max; t++) {
        SV **sv = hv_fetch(by_name, PL_op_name[t], strlen(PL_op_name[t]), 0);
        if (sv)
            of_type[t] = *(son_effect *)SvPVX(*sv);
    }
}

const son_effect *
son_effect_named(pTHX_ SV *name)
{
    HE *he = SvOK(name) ? hv_fetch_ent(by_name, name, 0, 0) : NULL;
    return he ? (const son_effect *)SvPVX(HeVAL(he)) : &nothing;
}

const son_effect *son_effect_of(const OP *o) { return &of_type[o->op_type]; }

const char *
son_reads_name(int reads)
{
    static const char *const names[] = { NULL, "handle", "stack", "variable", "object-class", "external", "clock" };
    return names[reads];
}

const char *
son_operands_name(int which)
{
    static const char *const names[] = { NULL, "all", "first", "second" };
    return names[which];
}

bool son_effect_known(const son_effect *e) { return e->row || e->pure || e->own_handler || e->elsewhere; }

/* (no row: may write) */
bool son_effect_writes(const son_effect *e) { return e->own_handler || !son_effect_known(e) || e->writes; }

bool
son_effect_on_chain(const son_effect *e, bool lvalue)
{
    if (e->writes || e->faults)
        return TRUE;
    switch (e->reads) {
    case SON_READS_HANDLE: case SON_READS_STACK: case SON_READS_CLOCK: return TRUE;
    case SON_READS_VARIABLE: return !lvalue;      /* `pos($s) = 0` is the store's target */
    default: return FALSE;
    }
}

AV *
son_effect_names(pTHX)
{
    AV *names = (AV *)newSV_type_mortal(SVt_PVAV);
    HE *he;
    hv_iterinit(by_name);
    while ((he = hv_iternext(by_name)))
        if (((son_effect *)SvPVX(HeVAL(he)))->row)
            av_push(names, newSVhek(HeKEY_hek(he)));
    sortsv(AvARRAY(names), av_count(names), Perl_sv_cmp);
    return names;
}

/* `%%` is a percent sign; a conversion runs to its letter:
 * /%[^a-zA-Z%]*(?:hh|ll|[hlqLVzjt])?n/ of the format less each `%%`. */
/* format_stores($format) -> true when a sprintf/printf format holds `%n`,
 * which stores the count of characters written so far into its argument:
 * sprintf is pure (%PURE) only for a format that does not. `%%` is a percent
 * sign; a conversion runs to its letter, `%ln` and `%2$n` included.
 * Missed, a dead `sprintf("abc%n", $x)` was dropped with its store (audit 15, Y1). */
bool
son_format_stores(const char *s, STRLEN len)
{
    const char *end = s + len, *p;
    char *less, *w;
    bool stores = FALSE;
    Newx(less, len + 1, char);
    for (p = s, w = less; p < end; ) {
        if (*p == '%' && p + 1 < end && p[1] == '%') p += 2;
        else *w++ = *p++;
    }
    end = w;
    *w = 0;
    for (p = less; p < end && !stores; p++) {
        const char *q = p;
        if (*q++ != '%')
            continue;
        while (q < end && !isALPHA_A(*q) && *q != '%')
            q++;
        if (end - q >= 2 && ((q[0] == 'h' && q[1] == 'h') || (q[0] == 'l' && q[1] == 'l')))
            q += 2;
        else if (q < end && memCHRs("hlqLVzjt", *q))
            q++;
        stores = q < end && *q == 'n';
    }
    Safefree(less);
    return stores;
}

/* replaces_first($op) -> true for a substr op that stores into its string
 * (its first operand): the 4-argument form (`substr($s, 0, 1, 'Q')`), or the
 * lvalue form the peephole folds into its assignment (`substr($s, 0, 1) =
 * 'Q'` is a 3-argument substr flagged REPL_FIRST). Unfolded, the lvalue
 * substr is the assignment's target. Any other substr is a pure read.
 * Missed, a foreach over `do { $x }` lowered the write as a copy's (audit 14, kf117). */
bool
son_replaces_first(const OP *o)
{
    return SON_IS(o, OP_SUBSTR) && ((o->op_private & 7) == 4 || (o->op_private & OPpSUBSTR_REPL_FIRST));
}

/* bound_target($op) -> the op a binding builtin (s///, tr///) STORES INTO when
 * `=~` names its target, or undef: none named (it stores `$_`, or a lexical
 * by its targ), or it stores nothing (s///r, tr///r, a counting tr///).
 * THE TWO SPELL IT APART: s/// takes its target as its first kid; tr/// has
 * no kids, and `$x =~ tr/a/z/` is null(STACKED)[target, trans], the target
 * its elder sibling (audit 3, risk 2: every scan that took a stacked store's
 * target from its first kid saw no store by tr///). */
OP *
son_bound_target(OP *o)
{
    OP *up;
    if (!(o->op_flags & OPf_STACKED))
        return NULL;
    if (SON_IS(o, OP_SUBST))
        return cPMOPx(o)->op_pmflags & PMf_NONDESTRUCT ? NULL : SON_FIRST(o);
    if (!SON_IS(o, OP_TRANS) || (o->op_private & OPpTRANS_IDENTICAL))
        return NULL;
    up = op_parent(o);
    return up && SON_HAS_KIDS(up) && SON_FIRST(up) != o ? SON_FIRST(up) : NULL;
}

/* subst_r_target($op) -> for an `s///r`, the op whose SV it pushes when
 * nothing matches: perl hands on its target itself, not a copy (seventh final
 * audit, V6). Its first kid where bound by =~, else `$_` -- returned as the
 * subst itself, a place no rule can name. Undef for any other op. */
OP *
son_subst_r_target(OP *o)
{
    if (!SON_IS(o, OP_SUBST) || !(cPMOPx(o)->op_pmflags & PMf_NONDESTRUCT))
        return NULL;
    return o->op_flags & OPf_STACKED ? SON_FIRST(o) : o;
}

bool
son_pushes_new_value(OP *o)
{
    const int want = o->op_flags & OPf_WANT;
    OP *t;
    switch (o->op_type) {
    case OP_SUBSTR: case OP_VEC: case OP_POS: case OP_AV2ARYLEN:
        if (o->op_flags & OPf_MOD) return FALSE;      /* a proxy of its operand */
        break;
    case OP_KEYS:
        if (want != OPf_WANT_LIST && (o->op_flags & OPf_MOD)) return FALSE;
        break;
    }
    /* (an `s///r` hands on its target where nothing matches: new only if that is) */
    if ((t = son_subst_r_target(o)))
        return t != o && son_pushes_new_value(son_strip_null(t));
    if (son_effect_of(o)->new_value)
        return TRUE;
    /* (bless hands on its first operand: a new reference where that one is new) */
    if (SON_IS(o, OP_BLESS) && SON_HAS_KIDS(o)) {
        OP *k = SON_FIRST(o);
        while (k && (SON_IS(k, OP_PUSHMARK) || (SON_IS(k, OP_NULL) && !SON_HAS_KIDS(k))))
            k = OpSIBLING(k);
        k = son_strip_null(k);
        return k && son_pushes_new_value(k);
    }
    /* (a string `x` is a new string; a list `x` repeats the SVs) */
    if (SON_IS(o, OP_REPEAT) && !(o->op_private & OPpREPEAT_DOLIST))
        return TRUE;
    if (want == OPf_WANT_SCALAR)
        switch (o->op_type) {
        case OP_REVERSE: case OP_SUBSTR: case OP_VALUES: case OP_VEC: case OP_POS: case OP_AASSIGN:
        case OP_PADAV: case OP_PADHV: case OP_RV2AV: case OP_RV2HV:
            return TRUE;
        }
    return SON_IS(o, OP_MULTICONCAT) && !(o->op_flags & OPf_STACKED) && !(o->op_private & OPpTARGET_MY);
}

bool
son_may_push_readonly(OP *o)
{
    if (son_effect_of(o)->readonly || strnEQ(SON_NAME(o), "ft", 2))      /* (a file test: yes, no or undef) */
        return TRUE;
    switch (o->op_type) {
    case OP_UNDEF:      return !SON_HAS_KIDS(o);
    case OP_SUBST:      return !son_subst_r_target(o);
    case OP_MULTIDEREF: return !!(o->op_private & OPpMULTIDEREF_EXISTS);   /* (a peeped `exists $h{a}`) */
    }
    return FALSE;
}
