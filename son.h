/* ABOUTME: What the C sources of the producer share: the optree as B shows it, and each
 * ABOUTME: module's functions. A function answers as the Perl sub of its name does. */
#ifndef SON_H
#define SON_H

#define PERL_NO_GET_CONTEXT
#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"

#define SON_NAME(o)      (PL_op_name[(o)->op_type])
#define SON_IS(o, t)     ((o)->op_type == (t))
#define SON_FIRST(o)     (cUNOPx(o)->op_first)
#define SON_HAS_KIDS(o)  ((o)->op_flags & OPf_KIDS)

/* son_optree.c */
OP  *son_op(pTHX_ SV *b);           /* the op a B::OP names, or NULL */
SV  *son_b_op(pTHX_ OP *o);         /* a new mortal B::OP (its class as B's) */
OP  *son_strip_null(OP *o);         /* under each null wrapping one op only */

/* son_effects.c: B::SoN::EffectTable */
enum son_reads   { SON_READS_NOTHING, SON_READS_HANDLE, SON_READS_STACK, SON_READS_VARIABLE,
                   SON_READS_OBJECT_CLASS, SON_READS_EXTERNAL, SON_READS_CLOCK };
enum son_operands { SON_STORES_NONE, SON_STORES_ALL, SON_STORES_FIRST, SON_STORES_SECOND };

typedef struct {
    unsigned row:1, writes:1, version:1, faults:1;     /* the row, and its facts */
    unsigned pure:1, own_handler:1, own_version:1, elsewhere:1;
    unsigned reads_its_operands:1, new_value:1, readonly:1;
    unsigned char reads, stores_operands;
} son_effect;

void              son_effects_boot(pTHX);
const son_effect *son_effect_named(pTHX_ SV *name);    /* never NULL */
const son_effect *son_effect_of(const OP *o);          /* by the op's own name */
const char       *son_reads_name(int reads);           /* NULL for nothing */
const char       *son_operands_name(int which);
bool son_effect_known(const son_effect *e);
bool son_effect_writes(const son_effect *e);
bool son_effect_on_chain(const son_effect *e, bool lvalue);
AV  *son_effect_names(pTHX);                           /* every one with a row, sorted */
bool son_format_stores(const char *s, STRLEN len);
bool son_replaces_first(const OP *o);
OP  *son_bound_target(OP *o);
OP  *son_subst_r_target(OP *o);
bool son_pushes_new_value(OP *o);
bool son_may_push_readonly(OP *o);

#endif
