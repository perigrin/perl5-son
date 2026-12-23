/* ABOUTME: Thin XS exposing PadnameFIELDINFO for feature class field metadata. */
/* ABOUTME: Provides is_field() and field_info() that B:: does not expose, and the glue for
 * ABOUTME: the producer's C: SoN::XS::PKG::name stands in for the Perl sub PKG::name. */

#include "son.h"

typedef CV SonCv;    /* (a CV* from a B::CV) */
typedef OP SonOp;    /* (an OP* the typemap takes from a B::OP; B's own typemap says OP*) */

/* Peephole-optimizer suppression. B::SoN reads the optree, and the peephole
 * pass fuses element access (aelemfast / multideref), list-intro (padrange),
 * and similar into opaque ops that obscure the canonical structure. Replacing
 * PL_rpeepp while the target program compiles keeps the optree in its
 * canonical, unfused form. The optree is still run -- a BEGIN block, a used
 * module's file -- and rpeep does two things that code is wrong without (see
 * peep.c): son_needed_peep links a sort's block, and son_aassign has a list
 * assignment copy what it assigns. */
static peep_t son_orig_rpeepp = NULL;
static Perl_ppaddr_t son_real_aassign = NULL;

/* `($x, $y) = ($y, $x)` copies its right side first where rpeep marked it as
 * sharing variables with its left. Unmarked, each is run as if it were, from a
 * copy of the op: on the op itself the walk would read the mark, whose bit is
 * OPpTARGET_MY on others. */
static OP *
son_aassign(pTHX)
{
    BINOP marked = *cBINOPx(PL_op);
    marked.op_private |= OPpASSIGN_COMMON_SCALAR | OPpASSIGN_COMMON_AGG;
    PL_op = (OP *)&marked;
    return son_real_aassign(aTHX);
}

static void
son_needed_ops(pTHX_ OP *o)
{
    if (o->op_type == OP_SORT && (o->op_flags & OPf_SPECIAL)) {
        /* the ex-op over the block says where the block starts, by its
         * op_next: it is taken out of the way to the sort's items first.
         * Left there, the block pp_sort runs is the items and the sort
         * itself, from inside its own comparison, until the stack is gone */
        OP *mark = cLISTOPo->op_first;
        OP *nullop = OpSIBLING(mark);
        if (mark->op_next == nullop) {
            mark->op_next = nullop->op_next;
            nullop->op_next = cLISTOPx(cUNOPx(nullop)->op_first)->op_first->op_next;
        }
    }
    if (o->op_flags & OPf_KIDS) {
        OP *kid;
        for (kid = cUNOPo->op_first; kid; kid = OpSIBLING(kid))
            son_needed_ops(aTHX_ kid);
    }
}

static void
son_needed_peep(pTHX_ OP *o)
{
    OP *up;
    if (!o)
        return;
    while ((up = op_parent(o)))
        o = up;
    son_needed_ops(aTHX_ o);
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

/* A FILE'S MAIN LINE, KEPT. perl runs a required file once and frees its ops
 * as it leaves (leaveeval, or a `return` at the top of the file, which calls
 * pp_leaveeval itself). Each is wrapped: a reference to the ops and the CV is
 * taken first, and the CV given its root and start, which perl leaves unset on
 * a file's. An op copies its function from PL_ppaddr as it is made, so only
 * files compiled after keep() are kept. */
static Perl_ppaddr_t son_real_leaveeval = NULL;
static Perl_ppaddr_t son_real_return = NULL;
static AV *son_kept = NULL;

static OP *
son_keep_file(pTHX_ Perl_ppaddr_t real)
{
    I32 i = cxstack_ix, sub;
    CV *cv;
    OP *root, *up, *next;
    AV *one, *pad;
    PADOFFSET ix;

    while (i >= 0 && CxTYPE(&cxstack[i]) != CXt_EVAL && CxTYPE(&cxstack[i]) != CXt_SUB
           && CxTYPE(&cxstack[i]) != CXt_FORMAT)
        i--;
    if (i < 0 || CxTYPE(&cxstack[i]) != CXt_EVAL
        || (CxOLD_OP_TYPE(&cxstack[i]) != OP_REQUIRE && CxOLD_OP_TYPE(&cxstack[i]) != OP_DOFILE))
        return real(aTHX);

    cv = cxstack[i].blk_eval.cv;
    /* (not PL_eval_root: a call_sv under it may have pointed that at its own) */
    for (root = PL_op; (up = op_parent(root)); )
        root = up;
    one = newAV();
    av_push(one, newSVpv(CopFILE(PL_curcop), 0));
    av_push(one, newRV_inc((SV *)cv));
    /* the variables as the file has them: leaving, perl gives its pad a new
     * one for each a sub captured */
    pad = newAV();
    for (ix = 0; ix <= (PADOFFSET)PadMAX(PL_comppad); ix++)
        av_push(pad, newSVuv(PTR2UV(PL_curpad[ix])));
    av_push(one, newRV_noinc((SV *)pad));
    for (sub = i - 1; sub >= 0 && CxTYPE(&cxstack[sub]) != CXt_SUB; sub--)
        ;
    av_push(one, sub >= 0 ? newRV_inc((SV *)cxstack[sub].blk_sub.cv) : newSV(0));

    OP_REFCNT_LOCK;
    (void)OpREFCNT_inc(root);
    OP_REFCNT_UNLOCK;
    next = real(aTHX);
    CvROOT(cv)  = root;
    CvSTART(cv) = son_start(root);
    av_push(son_kept, newRV_noinc((SV *)one));
    return next;
}

static OP *son_leaveeval(pTHX) { return son_keep_file(aTHX_ son_real_leaveeval); }
static OP *son_return(pTHX)    { return son_keep_file(aTHX_ son_real_return); }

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

/* a Perl sub's `return @list` where one value is wanted is the list's length */
#define COUNT_IF_ONE(n, free) STMT_START { if (GIMME_V == G_SCALAR) { const IV count_ = (n); free; XSRETURN_IV(count_); } } STMT_END

/* the ops of an array of B's */
static void
ops_from(pTHX_ SV *ref, son_ops *l)
{
    SSize_t i;
    if (!SvROK(ref) || SvTYPE(SvRV(ref)) != SVt_PVAV) croak("not a list of ops");
    for (i = 0; i < av_count((AV *)SvRV(ref)); i++) {
        SV **b = av_fetch((AV *)SvRV(ref), i, 0);
        OP *o  = b ? son_op(aTHX_ *b) : NULL;
        if (!o) croak("not an op in a list of ops");
        son_push_op(aTHX_ l, o);
    }
}

/* the effects of an array of them */
static void
stores_from(pTHX_ SV *ref, son_stores *e)
{
    SSize_t i;
    if (!SvROK(ref) || SvTYPE(SvRV(ref)) != SVt_PVAV) croak("not a list of effects");
    e->n = e->cap = av_count((AV *)SvRV(ref));
    Newx(e->a, e->cap + 1, son_store);
    for (i = 0; i < e->n; i++) son_store_from(aTHX_ *av_fetch((AV *)SvRV(ref), i, 1), &e->a[i]);
}

MODULE = SoN  PACKAGE = SoN::FieldInfo

BOOT:
    son_effects_boot(aTHX);
    son_modsets_boot(aTHX);
    son_stamps_boot(aTHX);
    son_nodes_boot(aTHX);
    son_graphs_boot(aTHX);
    son_wire_boot(aTHX);
    son_step_boot(aTHX);
    son_steps_boot(aTHX);
    son_lists_boot(aTHX);
    son_types_boot(aTHX);
    son_sim_boot(aTHX);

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
            PL_rpeepp = son_needed_peep;
            son_real_aassign = PL_ppaddr[OP_AASSIGN];
            PL_ppaddr[OP_AASSIGN] = son_aassign;
        }

void
restore_peep()
    CODE:
        if (son_orig_rpeepp) {
            PL_rpeepp = son_orig_rpeepp;
            PL_ppaddr[OP_AASSIGN] = son_real_aassign;
            son_orig_rpeepp = NULL;
        }

MODULE = SoN  PACKAGE = SoN::FileMain

PROTOTYPES: DISABLE

# Keep the main line of each file required from here on.
void
keep()
    CODE:
        if (!son_kept) {
            son_kept = newAV();
            son_real_leaveeval = PL_ppaddr[OP_LEAVEEVAL];
            son_real_return    = PL_ppaddr[OP_RETURN];
            PL_ppaddr[OP_LEAVEEVAL] = son_leaveeval;
            PL_ppaddr[OP_RETURN]    = son_return;
        }

# Each file kept, in the order it finished: [ its name, its CV, the address of
# the variable in each slot of its pad, the CV whose `require` loaded it (a
# `use`'s BEGIN block) or undef ].
void
kept()
    PPCODE:
        if (son_kept) {
            SSize_t n = av_count(son_kept);
            EXTEND(SP, n);
            for (SSize_t i = 0; i < n; i++)
                PUSHs(sv_mortalcopy(*av_fetch(son_kept, i, 0)));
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

MODULE = SoN  PACKAGE = SoN::XS::B::SoN::EffectTable

PROTOTYPES: DISABLE

# The builtins' facts, by name.
int
known(name)
    SV *name
    ALIAS:
        faults             = 1
        writes             = 2
        reads_at_version   = 3
        is_version         = 4
        reads_its_operands = 5
    CODE:
        const son_effect *e = son_effect_named(aTHX_ name);
        switch (ix) {
        case 0:  RETVAL = son_effect_known(e); break;
        case 1:  RETVAL = e->faults; break;
        case 2:  RETVAL = son_effect_writes(e); break;
        case 3:  RETVAL = e->reads == SON_READS_OBJECT_CLASS; break;
        case 4:  RETVAL = e->own_version || e->version; break;
        default: RETVAL = e->reads_its_operands; break;
        }
    OUTPUT:
        RETVAL

int
on_chain(name, ...)
    SV *name
    CODE:
        bool lvalue = FALSE;
        for (I32 i = 1; i + 1 < items; i += 2)
            if (strEQ(SvPV_nolen(ST(i)), "lvalue"))
                lvalue = SvTRUE(ST(i + 1));
        RETVAL = son_effect_on_chain(son_effect_named(aTHX_ name), lvalue);
    OUTPUT:
        RETVAL

const char *
reads_state(name)
    SV *name
    ALIAS:
        stores_operands = 1
    CODE:
        const son_effect *e = son_effect_named(aTHX_ name);
        RETVAL = ix ? son_operands_name(e->stores_operands) : son_reads_name(e->reads);
    OUTPUT:
        RETVAL

SV *
effect(name)
    SV *name
    CODE:
        const son_effect *e = son_effect_named(aTHX_ name);
        if (!e->row)
            XSRETURN_UNDEF;
        HV *row = newHV();
        if (e->writes)  (void)hv_stores(row, "writes", newSViv(1));
        if (e->version) (void)hv_stores(row, "version", newSViv(1));
        if (e->faults)  (void)hv_stores(row, "faults", newSViv(1));
        if (e->reads)   (void)hv_stores(row, "reads", newSVpv(son_reads_name(e->reads), 0));
        RETVAL = newRV_noinc((SV *)row);
    OUTPUT:
        RETVAL

void
names()
    PPCODE:
        AV *names = son_effect_names(aTHX);
        SSize_t n = av_count(names);
        EXTEND(SP, n);
        for (SSize_t i = 0; i < n; i++)
            PUSHs(sv_mortalcopy(AvARRAY(names)[i]));

int
format_stores(format)
    SV *format
    CODE:
        STRLEN len;
        const char *s = SvPV(format, len);
        RETVAL = son_format_stores(s, len);
    OUTPUT:
        RETVAL

# What an op stores into or pushes.
int
replaces_first(op)
    SonOp *op
    ALIAS:
        pushes_new_value  = 1
        may_push_readonly = 2
    CODE:
        RETVAL = ix == 0 ? son_replaces_first(op) : ix == 1 ? son_pushes_new_value(op) : son_may_push_readonly(op);
    OUTPUT:
        RETVAL

void
bound_target(op)
    SonOp *op
    ALIAS:
        subst_r_target = 1
    PPCODE:
        OP *t = ix ? son_subst_r_target(op) : son_bound_target(op);
        PUSHs(t ? son_b_op(aTHX_ t) : &PL_sv_undef);

MODULE = SoN  PACKAGE = SoN::XS::SoN::FromOptree::ModSets

PROTOTYPES: DISABLE

# Each asks perl code what is still perl: the stack is handed over and taken back.
void
_lex(cv, targ)
    SonCv *cv
    UV targ
    PPCODE:
        int loc;
        bool own;
        if (son_lex(aTHX_ cv, targ, &loc, &own)) {
            EXTEND(SP, 2);
            PUSHs(sv_mortalcopy(son_name_sv(loc)));
            PUSHs(sv_2mortal(newSViv(own)));
        }

SV *
_gv_key(sigil, gv)
    SV *sigil
    SV *gv
    CODE:
        SV *g = SvOK(gv) ? son_sv(aTHX_ gv) : NULL;
        int loc = g && isGV_with_GP(g) ? son_gv_loc(aTHX_ *SvPV_nolen(sigil), (GV *)g) : -1;
        RETVAL = loc < 0 ? newSV(0) : newSVsv(son_name_sv(loc));
    OUTPUT:
        RETVAL

SV *
_const_key(cv, op)
    SonCv *cv
    SV *op
    CODE:
        RETVAL = newSVsv(son_name_sv(son_const_key(aTHX_ cv, son_op(aTHX_ op))));
    OUTPUT:
        RETVAL

void
_sv_of(cv, op)
    SonCv *cv
    SonOp *op
    PPCODE:
        SV *sv = son_sv_of(aTHX_ cv, op);
        PUSHs(sv ? son_b_sv(aTHX_ sv) : &PL_sv_undef);

void
_root(cv)
    SonCv *cv
    PPCODE:
        OP *o = son_root(aTHX_ cv);
        PUSHs(o ? son_b_op(aTHX_ o) : &PL_sv_undef);

void
_strip(op)
    SonOp *op
    PPCODE:
        PUSHs(son_b_op(aTHX_ son_strip_null(op)));

void
_container(cv, op)
    SonCv *cv
    SonOp *op
    PPCODE:
        int loc;
        OP *holder;
        if (son_container(aTHX_ cv, op, &loc, &holder)) {
            op = son_strip_null(op);
            EXTEND(SP, 2);
            PUSHs(loc < 0 ? &PL_sv_undef : sv_mortalcopy(son_name_sv(loc)));
            /* (a lexical of no name: its Perl says one undef) */
            if (loc >= 0 || !(SON_IS(op, OP_PADAV) || SON_IS(op, OP_PADHV)))
                PUSHs(holder ? son_b_op(aTHX_ holder) : &PL_sv_undef);
        }

void
_mderef(cv, op)
    SonCv *cv
    SonOp *op
    PPCODE:
        son_place p;
        SV *place;
        if (SON_IS(op, OP_MULTIDEREF)) {
            son_mderef(aTHX_ cv, op, &p);
            place = son_place_sv(aTHX_ &p);
            EXTEND(SP, 2);
            PUSHs(sv_mortalcopy(*hv_fetchs((HV *)SvRV(place), "levels", 0)));
            PUSHs(p.holder < 0 ? &PL_sv_undef : sv_mortalcopy(son_name_sv(p.holder)));
            Safefree(p.l);
        }

# Effects, a list of them.
void
_target_effects(cv, op, how = NULL)
    SonCv *cv
    SV *op
    SV *how
    ALIAS:
        _stores        = 1
        own_effects    = 2
        callee_effects = 3
    PPCODE:
        son_stores e = { NULL, 0, 0, NULL };
        OP *o = son_op(aTHX_ op);
        SSize_t i;
        PUTBACK;
        if (o || !ix)
            switch (ix) {
            case 0:  son_target_effects(aTHX_ cv, o, !how || strEQ(SvPV_nolen(how), "whole"), &e); break;
            case 1:  son_stores_of(aTHX_ cv, o, &e); break;
            case 2:  son_own_effects(aTHX_ cv, o, &e); break;
            default: son_callee_effects(aTHX_ cv, o, &e); break;
            }
        SPAGAIN;
        COUNT_IF_ONE(e.n, Safefree(e.a));
        EXTEND(SP, e.n);
        for (i = 0; i < e.n; i++) PUSHs(son_store_sv(aTHX_ &e.a[i]));
        Safefree(e.a);

void
op_effects(cv, op)
    SonCv *cv
    SonOp *op
    ALIAS:
        subtree_effects = 1
    PPCODE:
        AV *av;
        SSize_t i, n;
        PUTBACK;
        av = son_stores_av(aTHX_ ix ? son_subtree_effects(aTHX_ cv, op) : son_op_effects(aTHX_ cv, op));
        SPAGAIN;
        n = av_count(av);
        COUNT_IF_ONE(n, NOOP);
        EXTEND(SP, n);
        for (i = 0; i < n; i++) PUSHs(AvARRAY(av)[i]);

void
summary(cv)
    SonCv *cv
    PPCODE:
        AV *av;
        PUTBACK;
        av = son_stores_av(aTHX_ son_summary(aTHX_ cv));
        SPAGAIN;
        PUSHs(sv_2mortal(newRV_inc((SV *)av)));

# Calls.
void
_site(cv, op)
    SonCv *cv
    SonOp *op
    PPCODE:
        SV *s;
        PUTBACK;
        s = son_site_sv(aTHX_ son_site_of(aTHX_ cv, op));
        SPAGAIN;
        PUSHs(s);

void
_callees(cv, op)
    SonCv *cv
    SonOp *op
    PPCODE:
        son_site s;
        bool known;
        Zero(&s, 1, son_site);
        PUTBACK;
        known = son_callees(aTHX_ cv, op, &s);
        SPAGAIN;
        if (known) {
            EXTEND(SP, 2);
            PUSHs(sv_2mortal(son_cvs_sv(aTHX_ &s)));
            PUSHs(sv_2mortal(newSViv(s.shares)));
        }
        Safefree(s.cvs);

int
_is_call(op)
    SonOp *op
    ALIAS:
        _is_local = 1
    CODE:
        RETVAL = ix ? son_is_local(op) : son_is_call(op);
    OUTPUT:
        RETVAL

void
call_stores_through_args(cv, op, key = NULL)
    SonCv *cv
    SonOp *op
    SV *key
    ALIAS:
        stores_invocant = 1
        _returns_copies = 2
        stores_var      = 3
    PPCODE:
        IV n;
        if (ix == 3 && !key) croak("stores_var: no variable");
        PUTBACK;
        n = ix == 0 ? son_call_stores_through_args(aTHX_ cv, op) : ix == 1 ? (IV)son_stores_invocant(aTHX_ cv, op)
          : ix == 2 ? (IV)son_returns_copies(aTHX_ cv, op) : son_stores_var(aTHX_ cv, op, key);
        SPAGAIN;
        PUSHs(sv_2mortal(newSViv(n)));

void
stores_loc(cv, op, loc)
    SonCv *cv
    SonOp *op
    SV *loc
    PPCODE:
        int stored;
        PUTBACK;
        stored = son_stores_loc(aTHX_ cv, op, loc);
        SPAGAIN;
        PUSHs(sv_2mortal(newSViv(stored)));

void
arg_localized_by_call(cv, call, places, elems = NULL, only = NULL)
    SonCv *cv
    SonOp *call
    SV *places
    SV *elems
    SV *only
    PPCODE:
        bool is;
        PUTBACK;
        is = son_arg_localized(aTHX_ cv, call, cBOOL(SvTRUE(places)), elems && SvTRUE(elems), only && SvOK(only) ? only : NULL);
        SPAGAIN;
        PUSHs(sv_2mortal(newSViv(is)));

# Places.
void
place(cv, op)
    SonCv *cv
    SonOp *op
    ALIAS:
        aggregate_place = 1
    PPCODE:
        son_place p;
        bool is;
        PUTBACK;
        is = ix ? son_aggregate_place(aTHX_ cv, op, &p) : son_place_of(aTHX_ cv, op, &p);
        SPAGAIN;
        PUSHs(is ? son_place_sv(aTHX_ &p) : &PL_sv_undef);
        Safefree(p.l);

void
array_place(cv, targ)
    SonCv *cv
    UV targ
    PPCODE:
        son_place p;
        bool is;
        PUTBACK;
        is = son_array_place(aTHX_ cv, targ, &p);
        SPAGAIN;
        PUSHs(is ? son_place_sv(aTHX_ &p) : &PL_sv_undef);
        Safefree(p.l);

void
conflict(place, effects)
    SV *place
    SV *effects
    PPCODE:
        son_place p;
        son_store *e;
        const char *worst;
        AV *av;
        SSize_t i, n;
        if (!SvROK(effects) || SvTYPE(SvRV(effects)) != SVt_PVAV) croak("conflict: not a list of effects");
        av = (AV *)SvRV(effects);
        n = av_count(av);
        Newx(e, n + 1, son_store);
        SAVEFREEPV(e);
        for (i = 0; i < n; i++) son_store_from(aTHX_ AvARRAY(av)[i], &e[i]);
        son_place_from(aTHX_ place, &p);
        worst = son_conflict(aTHX_ &p, e, n);
        Safefree(p.l);
        PUSHs(worst ? sv_2mortal(newSVpv(worst, 0)) : &PL_sv_undef);

MODULE = SoN  PACKAGE = SoN::XS::SoN::FromOptree

void
_find_loop_cycle(start, all)
    SonOp *start
    bool all
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        SSize_t i;
        if (!start) croak("_find_loop_cycle: no op");
        son_loop_cycle(aTHX_ start, all, &l);
        COUNT_IF_ONE(l.n, Safefree(l.a));
        EXTEND(SP, l.n);
        for (i = 0; i < l.n; i++) PUSHs(son_b_op(aTHX_ l.a[i]));
        Safefree(l.a);

int
_runs_only_after(op, w)
    SonOp *op
    SonOp *w
    CODE:
        RETVAL = son_runs_only_after(op, w);
    OUTPUT:
        RETVAL

void
_conditional_intros(root, targ, main)
    SonOp *root
    UV targ
    bool main
    PPCODE:
        bool other, once;
        const SSize_t n = son_conditional_intros(aTHX_ root, targ, main, &other, &once);
        if (n) {
            EXTEND(SP, 3);
            mPUSHi(n);
            mPUSHi(other);
            mPUSHi(once);
        }

SV *
_strip_null(b)
    SV *b
    CODE:
        OP *o = son_op(aTHX_ b);
        OP *in = son_strip_null(o);
        if (in != o) b = son_b_op(aTHX_ in);
        RETVAL = SvREFCNT_inc_simple_NN(b);
    OUTPUT:
        RETVAL

SV *
_strip_null_up(b)
    SV *b
    CODE:
        OP *o = son_op(aTHX_ b);
        OP *up = o ? son_strip_null_up(o) : NULL;
        if (up != o) b = son_b_op(aTHX_ up);
        RETVAL = SvREFCNT_inc_simple_NN(b);
    OUTPUT:
        RETVAL

const char *
_aliasing_consumer(op)
    SonOp *op
    CODE:
        RETVAL = son_aliasing_consumer(op);
    OUTPUT:
        RETVAL

const char *
_operand_consumer(op)
    SonOp *op
    CODE:
        op = son_operand_consumer(op);
        RETVAL = op ? PL_op_name[op->op_type] : "";
    OUTPUT:
        RETVAL

int
_is_call_argument_op(op)
    SonOp *op
    CODE:
        RETVAL = son_is_call_argument(op);
    OUTPUT:
        RETVAL

int
_stores_its_targ(op)
    SonOp *op
    CODE:
        RETVAL = son_stores_its_targ(aTHX_ op);
    OUTPUT:
        RETVAL

UV
_step_cases(op)
    SonOp *op
    CODE:
        RETVAL = son_step_cases(aTHX_ op);
    OUTPUT:
        RETVAL

int
_flag_on(op, flag)
    SonOp *op
    const char *flag
    CODE:
        RETVAL = son_flag_on(aTHX_ op, flag);
    OUTPUT:
        RETVAL

int
_is_a_local(op)
    SonOp *op
    ALIAS:
        _op_whole_deref_may_die = 1
        _op_reads_through_ref   = 2
        _readonly_off_the_wire  = 3
        _readonly_unmarked      = 4
    CODE:
        RETVAL = ix == 0 ? son_is_a_local(aTHX_ op) : ix == 1 ? son_whole_deref_may_die(op) : ix == 2 ? son_reads_through_ref(op)
               : ix == 3 ? son_readonly_off_wire(aTHX_ op) : son_readonly_unmarked(aTHX_ op);
    OUTPUT:
        RETVAL

int
_vivifies_a_foreach_list(op)
    SonOp *op
    CODE:
        RETVAL = son_vivifies_foreach_list(op);
    OUTPUT:
        RETVAL

void
_walk_subtree(b, opaque = NULL)
    SV *b
    SV *opaque
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        OP *root = son_op(aTHX_ b), *k;
        SSize_t i;
        if (opaque && !SvOK(opaque)) opaque = NULL;
        if (!opaque) son_subtree_ops(aTHX_ root, &l);
        else if (root) {
            son_push_op(aTHX_ &l, root);
            for (i = 0; i < l.n; i++) {
                bool stop;
                PUSHMARK(SP);
                XPUSHs(son_b_op(aTHX_ l.a[i]));
                PUTBACK;
                call_sv(opaque, G_SCALAR);
                SPAGAIN;
                stop = SvTRUEx(POPs);
                if (!stop && SON_HAS_KIDS(l.a[i]))
                    for (k = SON_FIRST(l.a[i]); k; k = OpSIBLING(k)) son_push_op(aTHX_ &l, k);
            }
        }
        COUNT_IF_ONE(l.n, Safefree(l.a));
        EXTEND(SP, l.n);
        for (i = 0; i < l.n; i++) PUSHs(son_b_op(aTHX_ l.a[i]));
        Safefree(l.a);

void
_later_siblings(op)
    SonOp *op
    ALIAS:
        _operand_kids = 1
        _alias_list_item_ops = 2
        _entersub_args = 3
        _entersub_args_and_invocant = 4
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        SSize_t i;
        switch (ix) {
        case 0: while ((op = OpSIBLING(op))) son_push_op(aTHX_ &l, op); break;
        case 1: son_operand_kids(aTHX_ op, &l); break;
        case 2: son_alias_list_items(aTHX_ op, &l); break;
        default: son_entersub_args(aTHX_ op, ix == 4, &l);
        }
        /* (a map's items are a slice, whose one value is its last; no list, or no call, has none and not 0) */
        if (!(ix == 2 && (!l.n || !SON_IS(op, OP_ENTERITER))) && !(ix == 3 && !SON_IS(op, OP_ENTERSUB)))
            COUNT_IF_ONE(l.n, Safefree(l.a));
        EXTEND(SP, l.n);
        for (i = 0; i < l.n; i++) PUSHs(son_b_op(aTHX_ l.a[i]));
        Safefree(l.a);

void
_handed_on_leaves(op)
    SonOp *op
    ALIAS:
        _copied_leaves = 1
        _top_leaves    = 2
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        SSize_t i;
        if (ix == 0 ? son_handed_on_leaves(aTHX_ op, &l) : ix == 1 ? son_copied_leaves(aTHX_ op, &l) : son_top_leaves(aTHX_ op, &l))
            COUNT_IF_ONE(l.n, Safefree(l.a));
        EXTEND(SP, l.n);
        for (i = 0; i < l.n; i++) PUSHs(son_b_op(aTHX_ l.a[i]));
        Safefree(l.a);

void
_operands_read(op)
    SonOp *op
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        SSize_t i;
        son_operand_kids(aTHX_ op, &l);
        COUNT_IF_ONE(l.n, Safefree(l.a));
        EXTEND(SP, l.n);
        for (i = 0; i < l.n; i++) mPUSHi(son_operand_read(aTHX_ op, &l, i));
        Safefree(l.a);

void
_operand_kids_of_list(b)
    SV *b
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        SSize_t i;
        son_kids_of_list(aTHX_ son_op(aTHX_ b), &l);
        if (l.n) COUNT_IF_ONE(l.n, Safefree(l.a));
        EXTEND(SP, l.n);
        for (i = 0; i < l.n; i++) PUSHs(son_b_op(aTHX_ l.a[i]));
        Safefree(l.a);

SV *
_assign_target(op)
    SonOp *op
    ALIAS:
        _arg_place_target = 1
        _scalar_gv_op     = 2
    CODE:
        op = ix == 0 ? son_assign_target(aTHX_ op) : ix == 1 ? son_arg_place_target(aTHX_ op) : son_scalar_gv_op(op);
        RETVAL = op ? newSVsv(son_b_op(aTHX_ op)) : newSV(0);
    OUTPUT:
        RETVAL

int
_reread_by_consumer(op)
    SonOp *op
    ALIAS:
        _assigns_one_array = 1
    CODE:
        RETVAL = ix ? son_assigns_one_array(aTHX_ op) : son_reread_by_consumer(aTHX_ op);
    OUTPUT:
        RETVAL

# Each may ask perl code what is still perl.
void
_capture_var(cv, op)
    SonCv *cv
    SonOp *op
    ALIAS:
        _call_may_return_alias = 1
        _refuse_args_handed_on = 2
    PPCODE:
        IV is = 0;
        PUTBACK;
        if (ix == 2) son_refuse_args_handed_on(aTHX_ cv, op);
        else is = ix ? son_call_may_return_alias(aTHX_ cv, op) : son_capture_var(aTHX_ cv, op);
        SPAGAIN;
        if (ix != 2) mXPUSHi(is);

void
_sv_may_be_stored(cv, op, effects, matches)
    SonCv *cv
    SonOp *op
    SV *effects
    bool matches
    PPCODE:
        son_stores e = { NULL, 0, 0, NULL };
        IV n;
        stores_from(aTHX_ effects, &e);
        PUTBACK;
        n = son_sv_may_be_stored(aTHX_ cv, op, &e, matches);
        SPAGAIN;
        Safefree(e.a);
        mXPUSHi(n);

void
_later_may_store_sv(cv, op, later)
    SonCv *cv
    SonOp *op
    SV *later
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        IV n;
        ops_from(aTHX_ later, &l);
        PUTBACK;
        n = son_later_may_store_sv(aTHX_ cv, op, &l);
        SPAGAIN;
        Safefree(l.a);
        mXPUSHi(n);

# skip: { op address => 1 }
void
_refuse_list_stored_later(cv, ops, skip = NULL)
    SonCv *cv
    SV *ops
    SV *skip
    PPCODE:
        son_ops l = { NULL, 0, 0 }, s = { NULL, 0, 0 };
        ops_from(aTHX_ ops, &l);
        if (skip && SvROK(skip)) {
            HE *he;
            hv_iterinit((HV *)SvRV(skip));
            while ((he = hv_iternext((HV *)SvRV(skip)))) son_push_op(aTHX_ &s, INT2PTR(OP *, SvUV(hv_iterkeysv(he))));
        }
        PUTBACK;
        son_refuse_list_stored_later(aTHX_ cv, &l, &s);
        SPAGAIN;
        Safefree(l.a);
        Safefree(s.a);

# arrays, report, snap, hash_cells => 0|1, after => \@effects
void
_refuse_moved_handed_on(cv, list, ...)
    SonCv *cv
    SV *list
    PPCODE:
        son_ops l = { NULL, 0, 0 }, moved = { NULL, 0, 0 };
        son_stores after = { NULL, 0, 0, NULL };
        SSize_t i;
        int how = 0;
        for (i = 2; i + 1 < items; i += 2) {
            const char *n = SvPV_nolen(ST(i));
            SV *v = ST(i + 1);
            if (strEQ(n, "after")) { if (SvROK(v)) { Safefree(after.a); stores_from(aTHX_ v, &after); } }
            else if (SvTRUE(v))
                how |= strEQ(n, "arrays") ? SON_ARRAYS : strEQ(n, "report") ? SON_REPORT : strEQ(n, "snap") ? SON_SNAP
                     : strEQ(n, "hash_cells") ? SON_HASH_CELLS : 0;
        }
        ops_from(aTHX_ list, &l);
        PUTBACK;
        son_refuse_moved_handed_on(aTHX_ cv, &l, how, &after, &moved);
        SPAGAIN;
        Safefree(l.a);
        Safefree(after.a);
        COUNT_IF_ONE(moved.n, Safefree(moved.a));
        EXTEND(SP, moved.n);
        for (i = 0; i < moved.n; i++) mPUSHi(PTR2IV(moved.a[i]));
        Safefree(moved.a);

void
_refuse_hash_values_stored(cv, list, callee = NULL, sim = NULL)
    SonCv *cv
    SV *list
    SV *callee
    SV *sim
    PPCODE:
        son_ops l = { NULL, 0, 0 };
        son_stores e = { NULL, 0, 0, NULL };
        ops_from(aTHX_ list, &l);
        if (callee && SvROK(callee)) stores_from(aTHX_ callee, &e);
        PUTBACK;
        son_refuse_hash_values_stored(aTHX_ cv, &l, &e, sim && SvROK(sim) ? sim : NULL);
        SPAGAIN;
        Safefree(l.a);
        Safefree(e.a);

int
_op_writes_key(op, key)
    SonOp *op
    SV *key
    CODE:
        RETVAL = son_op_writes_key(aTHX_ op, key);
    OUTPUT:
        RETVAL

int
_body_writes(start, key, all = TRUE, values = FALSE, stores = FALSE)
    SonOp *start
    SV *key
    bool all
    bool values
    bool stores
    CODE:
        RETVAL = son_body_writes(aTHX_ start, key, all, values, stores);
    OUTPUT:
        RETVAL

int
_demoted_rebinds(op, values = FALSE)
    SonOp *op
    bool values
    CODE:
        RETVAL = son_demoted_rebinds(op, values);
    OUTPUT:
        RETVAL

SV *
_gvsv_key(op)
    SonOp *op
    ALIAS:
        _enteriter_key = 1
    CODE:
        RETVAL = ix ? son_enteriter_key(aTHX_ op) : son_gvsv_key(aTHX_ op);
        RETVAL = RETVAL ? SvREFCNT_inc_simple_NN(RETVAL) : newSV(0);
    OUTPUT:
        RETVAL

SV *
_may_write_targs(start)
    SonOp *start
    CODE:
        RETVAL = newRV_inc((SV *)son_may_write_targs(aTHX_ start));
    OUTPUT:
        RETVAL

int
_is_args_array(cv, op)
    SonCv *cv
    SonOp *op
    ALIAS:
        _removes_array_elements = 1
    CODE:
        RETVAL = ix ? son_removes_elements(aTHX_ cv, op) : son_is_args_array(aTHX_ cv, op);
    OUTPUT:
        RETVAL

SV *
_array_key(cv, op)
    SonCv *cv
    SV *op
    CODE:
        RETVAL = son_array_key(aTHX_ cv, son_op(aTHX_ op));
        RETVAL = RETVAL ? SvREFCNT_inc_simple_NN(RETVAL) : newSV(0);
    OUTPUT:
        RETVAL

int
_args_read_after_removal(cv, k, key, calls)
    SonCv *cv
    IV k
    SV *key
    bool calls
    CODE:
        RETVAL = son_args_after_removal(aTHX_ cv, k, key, calls);
    OUTPUT:
        RETVAL

int
_kind_only_ref(op)
    SonOp *op
    ALIAS:
        _in_straight_line = 1
    CODE:
        RETVAL = ix ? son_in_straight_line(op) : son_kind_only_ref(op);
    OUTPUT:
        RETVAL

SV *
_mutated_aggregate_slots(cv, root = NULL)
    SonCv *cv
    SV *root
    CODE:
        RETVAL = newRV_inc((SV *)son_mutated_slots(aTHX_ root && SvOK(root) ? son_op(aTHX_ root) : son_root(aTHX_ cv)));
    OUTPUT:
        RETVAL

IV
_exec_cycle(op)
    SonOp *op
    CODE:
        RETVAL = son_exec_cycle(aTHX_ op);
    OUTPUT:
        RETVAL

void
_ops_named(b, ...)
    SV *b
    PPCODE:
        static HV *types;            /* name -> its type */
        bool want[MAXO + 1] = { FALSE };
        son_ops l = { NULL, 0, 0 };
        SSize_t i, n = 0;
        if (!types) {
            types = newHV();
            for (i = 0; i < MAXO; i++) (void)hv_store(types, PL_op_name[i], strlen(PL_op_name[i]), newSViv(i), 0);
        }
        for (i = 1; i < items; i++) {
            HE *he = hv_fetch_ent(types, ST(i), 0, 0);
            if (he) want[SvIVX(HeVAL(he))] = TRUE;
        }
        son_subtree_ops(aTHX_ son_op(aTHX_ b), &l);
        for (i = 0; i < l.n; i++)
            if (want[l.a[i]->op_type]) l.a[n++] = l.a[i];
        COUNT_IF_ONE(n, Safefree(l.a));
        EXTEND(SP, n);
        for (i = 0; i < n; i++) PUSHs(son_b_op(aTHX_ l.a[i]));
        Safefree(l.a);

MODULE = SoN  PACKAGE = SoN::XS::SoN::Serialize::JSON

SV *
_serialize_graph(graph)
    SV *graph
    CODE:
        RETVAL = son_wire_graph(aTHX_ graph);
        SvREFCNT_inc(RETVAL);
    OUTPUT:
        RETVAL

SV *
_extract_fields(node, places)
    SV *node
    SV *places
    CODE:
        RETVAL = son_wire_fields(aTHX_ node, places);
        SvREFCNT_inc(RETVAL);
    OUTPUT:
        RETVAL

SV *
_perl_booleans(data)
    SV *data
    CODE:
        RETVAL = son_perl_booleans(aTHX_ data);
    OUTPUT:
        RETVAL
