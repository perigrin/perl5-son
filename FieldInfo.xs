/* ABOUTME: Thin XS exposing PadnameFIELDINFO for feature class field metadata. */
/* ABOUTME: Provides is_field() and field_info() that B:: does not expose. */

#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"

/* Peephole-optimizer suppression. B::SoN reads the optree, and the peephole
 * pass fuses element access (aelemfast / multideref), list-intro (padrange),
 * and similar into opaque ops that obscure the canonical structure. Replacing
 * PL_rpeepp with a no-op while the target program compiles keeps the optree in
 * its canonical, unfused form. rpeep is an optimization, not a correctness
 * pass, so the optree still executes; we only walk it. */
static peep_t son_orig_rpeepp = NULL;

static void
son_noop_rpeep(pTHX_ OP *o)
{
    PERL_UNUSED_ARG(o);
}

/* Every op_next in the tree under o that was `from` is `to` (the fork
 * server's unit: the statements ran on to leaveeval, now to leave). */
static void
son_renext(pTHX_ OP *o, OP *from, OP *to)
{
    if (o->op_next == from)
        o->op_next = to;
    if (o->op_flags & OPf_KIDS) {
        OP *kid;
        for (kid = cUNOPo->op_first; kid; kid = OpSIBLING(kid))
            son_renext(aTHX_ kid, from, to);
    }
}

/* The first op op_linklist runs of the tree under o. */
static OP *
son_start(OP *o)
{
    while (o->op_flags & OPf_KIDS)
        o = cUNOPo->op_first;
    return o;
}

/* Extract PADNAME* from a B::PADNAME object (an RV to an IV holding the ptr) */
static PADNAME *
extract_padname(pTHX_ SV *sv)
{
    if (!SvROK(sv))
        croak("Not a reference");
    return INT2PTR(PADNAME *, SvIV(SvRV(sv)));
}

/* The class stash a reference names, or NULL if it is not a feature class's. */
static HV *
class_stash(pTHX_ SV *ref)
{
    if (!SvROK(ref) || SvTYPE(SvRV(ref)) != SVt_PVHV)
        return NULL;
    HV *stash = (HV *)SvRV(ref);
    return HvSTASH_IS_CLASS(stash) ? stash : NULL;
}

MODULE = SoN  PACKAGE = SoN::FieldInfo

PROTOTYPES: DISABLE

bool
is_field(sv)
    SV *sv
    CODE:
        PADNAME *pn = extract_padname(aTHX_ sv);
        RETVAL = pn && PadnameIsFIELD(pn);
    OUTPUT:
        RETVAL

void
field_info(sv)
    SV *sv
    PPCODE:
        PADNAME *pn = extract_padname(aTHX_ sv);
        if (!pn || !PadnameIsFIELD(pn))
            XSRETURN_EMPTY;
        struct padname_fieldinfo *info = PadnameFIELDINFO(pn);
        if (!info)
            XSRETURN_EMPTY;
        EXTEND(SP, 4);
        mPUSHu(info->fieldix);
        HV *fstash = info->fieldstash;
        PUSHs(fstash && HvNAME(fstash)
              ? sv_2mortal(newSVpvn(HvNAME(fstash), HvNAMELEN(fstash))) : &PL_sv_undef);
        PUSHs(info->paramname ? sv_mortalcopy(info->paramname) : &PL_sv_undef);
        mPUSHi(info->def_if_undef | (info->def_if_false << 1));

MODULE = SoN  PACKAGE = SoN::ClassAux

PROTOTYPES: DISABLE

# A feature-class stores its field initializers and ADJUST blocks as separate
# CVs on the class HvAUX struct (CORE/hv.h xpvhv_aux), not in the built-in `new`
# XSUB. These accessors expose them, plus the :isa superclass, so B::SoN can
# extract the full class structure from the compiled program.

bool
is_class(stashref)
    SV *stashref
    CODE:
        RETVAL = class_stash(aTHX_ stashref) != NULL;
    OUTPUT:
        RETVAL

SV *
initfields_cv(stashref)
    SV *stashref
    CODE:
        HV *stash = class_stash(aTHX_ stashref);
        if (!stash)
            XSRETURN_UNDEF;
        CV *cv = HvAUX(stash)->xhv_class_initfields_cv;
        if (!cv)
            XSRETURN_UNDEF;
        RETVAL = newRV_inc((SV *)cv);
    OUTPUT:
        RETVAL

void
adjust_cvs(stashref)
    SV *stashref
    PPCODE:
        HV *stash = class_stash(aTHX_ stashref);
        if (!stash)
            XSRETURN_EMPTY;
        AV *blocks = HvAUX(stash)->xhv_class_adjust_blocks;
        if (!blocks)
            XSRETURN_EMPTY;
        SSize_t n = av_count(blocks);
        EXTEND(SP, n);
        for (SSize_t i = 0; i < n; i++) {
            SV **el = av_fetch(blocks, i, 0);
            if (el && *el)
                mPUSHs(newRV_inc(*el));
        }

SV *
superclass_name(stashref)
    SV *stashref
    CODE:
        HV *stash = class_stash(aTHX_ stashref);
        if (!stash)
            XSRETURN_UNDEF;
        HV *super = HvAUX(stash)->xhv_class_superclass;
        if (!super || !HvNAME(super))
            XSRETURN_UNDEF;
        RETVAL = newSVpv(HvNAME(super), HvNAMELEN(super));
    OUTPUT:
        RETVAL

# The class's OWN field padnames, from HvAUX(stash)->xhv_class_fields (a
# PADNAMELIST of PadnameIsFIELD padnames). Returns a flat (name, fieldix) list in
# declaration order -- the authoritative source of a field's variable name,
# independent of whether any method/ADJUST body references the field. Inherited
# fields are NOT included (each class's list holds only its own fields), and
# fieldix stays continuous across the :isa chain.
void
class_field_names(stashref)
    SV *stashref
    PPCODE:
        HV *stash = class_stash(aTHX_ stashref);
        if (!stash)
            XSRETURN_EMPTY;
        PADNAMELIST *fields = HvAUX(stash)->xhv_class_fields;
        if (!fields)
            XSRETURN_EMPTY;
        SSize_t max = PadnamelistMAX(fields);
        PADNAME **arr = PadnamelistARRAY(fields);
        for (SSize_t i = 0; i <= max; i++) {
            PADNAME *pn = arr[i];
            if (!pn || pn == &PL_padname_undef)
                continue;
            mPUSHp(PadnamePV(pn), PadnameLEN(pn));                /* "$left" */
            mPUSHu(PadnameFIELDINFO(pn)->fieldix);               /* 0, 1, ... */
        }

MODULE = SoN  PACKAGE = SoN::OptSuppress

PROTOTYPES: DISABLE

void
suppress_peep()
    CODE:
        if (!son_orig_rpeepp) {
            son_orig_rpeepp = PL_rpeepp;
            PL_rpeepp = son_noop_rpeep;
        }

void
restore_peep()
    CODE:
        if (son_orig_rpeepp) {
            PL_rpeepp = son_orig_rpeepp;
            son_orig_rpeepp = NULL;
        }

MODULE = SoN  PACKAGE = SoN::ForkServer

PROTOTYPES: DISABLE

# tools/son-fork-server.pl compiles each file as a `do` unit in a forked child
# and hands B::SoN the unit as if it were the main program. These are the
# pieces of that hand-over perl has no Perl-level spelling for.

# Before the unit compiles: with PL_main_start set (the server is running),
# perl refuses a CHECK or INIT block as "Too late"; under -MO the program
# compiles before the main program exists and both are queued.
void
forget_main_start()
    CODE:
        PL_main_start = NULL;

# Called from the unit's own UNITCHECK: the innermost `do FILE` context is the
# unit (call_list's G_EVAL frames are eval blocks), and its CV holds the file
# lexicals. The unit ends in a sentinel statement, `();` under `#line 1
# "SENTINEL"`, so that perl's block_end voided every statement of the file as
# the main program's are (an eval's last statement is left uncontexted). It is
# cut out here (when the file has no statements, it stands in for what -MO's
# main has then: FILE and LINE are where the lexer stopped). Returns the sentinel's hints ($^H where the file ended); and
# returns nothing defined when the unit does not end in it (__END__
# mid-line, POD to the end...), in which case nothing was changed.
SV *
adopt_unit(sentinel, file, line)
    const char *sentinel
    const char *file
    int line
    CODE:
        I32 i;
        CV *unit = NULL;
        OP *root, *up, *o, *kid, *prev = NULL, *cop = NULL, *last = NULL;
        for (i = cxstack_ix; i >= 0; i--) {
            PERL_CONTEXT *cx = &cxstack[i];
            if (CxTYPE(cx) == CXt_EVAL && !CxEVALBLOCK(cx)) {
                unit = cx->blk_eval.cv;
                break;
            }
        }
        if (!unit || !PL_eval_start)
            croak("SoN::ForkServer::adopt_unit: not inside a unit's UNITCHECK");
        /* (not PL_eval_root: call_sv's G_EVAL, running this UNITCHECK,
         * pointed it at its own op; the unit's root is where its start op's
         * parents end) */
        root = PL_eval_start;
        while ((up = op_parent(root)))
            root = up;
        if (root->op_type != OP_LEAVEEVAL)
            croak("SoN::ForkServer::adopt_unit: the unit's root is %s", OP_NAME(root));
        o = cUNOPx(root)->op_first;
        if (o->op_type != OP_LINESEQ)
            XSRETURN_UNDEF;
        for (kid = cLISTOPo->op_first; kid; kid = OpSIBLING(kid)) {
            prev = cop;
            cop  = last;
            last = kid;
        }
        if (!cop || cop->op_type != OP_NEXTSTATE || !last || last->op_type != OP_STUB
            || strNE(CopFILE((COP *)cop), sentinel))
            XSRETURN_UNDEF;
        RETVAL = newSViv(CopHINTS_get((COP *)cop));
        PL_main_cv = unit;
        {
            /* newPROG builds an eval's tree as leaveeval(o) and the main
             * program's as op_scope(sawparens(scalarvoid(o))): leave(enter,
             * o's kids...). Rebuild the main shape from the same o. */
            OP *enter;
            if (prev) {
                op_sibling_splice(o, prev, 2, NULL);
            }
            else {
                /* Nothing at top level: -MO's main is then leave(enter,
                 * ex-stub, ex-nextstate), none of it run. */
                op_sibling_splice(o, NULL, 1, NULL);
                op_sibling_splice(o, last, 0, cop);
                /* (op_null without its op_clear: the cop keeps its file) */
                last->op_targ = last->op_type;
                OpTYPE_set(last, OP_NULL);
                cop->op_targ = cop->op_type;
                OpTYPE_set(cop, OP_NULL);
                last->op_flags &= ~OPf_PARENS;
                /* (and it stands where the lexer stopped, in the file:
                 * B::SoN's _compilation_file reads it) */
                CopFILE_free((COP *)cop);
                CopFILE_set((COP *)cop, file);
                CopLINE_set((COP *)cop, line);
                last->op_flags = (last->op_flags & ~OPf_WANT) | OPf_WANT_VOID;
            }
            op_sibling_splice(root, NULL, 1, NULL);
            o->op_flags = (o->op_flags & ~OPf_WANT) | OPf_WANT_VOID | OPf_PARENS;
            enter = newOP(OP_ENTER, (o->op_flags & OPf_WANT));
            o = op_prepend_elem(OP_LINESEQ, enter, o);
            OpTYPE_set(o, OP_LEAVE);
            o->op_private |= OPpREFCOUNTED;
            OpREFCNT_set(o, 1);
            son_renext(aTHX_ o, cop, o);    /* (the file's statements ran on to the sentinel) */
            if (prev)
                enter->op_next = son_start(OpSIBLING(enter));
            else {
                /* (unpeeped, the ex-ops stay on the chain) */
                enter->op_next = last;
                last->op_next = cop;
                cop->op_next = o;
            }
            o->op_next = NULL;
            PL_main_root  = o;
            PL_main_start = enter;
        }
        /* The UNITCHECK block that called us is the program's no more than
         * O's CHECK is: it was saved last (it was compiled first). */
        if (PL_unitcheckav_save && av_count(PL_unitcheckav_save))
            sv_2mortal(av_pop(PL_unitcheckav_save));   /* (it is running) */
    OUTPUT:
        RETVAL

# The program's CHECK blocks, which -MO runs before O's own (the compile).
void
run_check_blocks()
    CODE:
        if (PL_checkav && av_count(PL_checkav))
            call_list(PL_scopestack_ix, PL_checkav);

# Leave without running anything more of perl: no END blocks, no destruction,
# no flush of handles shared with the parent (the caller closes its own).
void
exit_now(status)
    int status
    CODE:
        _exit(status);
