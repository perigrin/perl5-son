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
/* whether o's type is one of these */
static inline bool
son_one_of(const OP *o, const U16 *types)
{
    for (; *types != OP_max; types++)
        if (SON_IS(o, *types)) return TRUE;
    return FALSE;
}
#define SON_ONE_OF(o, ...) son_one_of((o), (const U16[]){ __VA_ARGS__, OP_max })

/* son_optree.c */
OP  *son_op(pTHX_ SV *b);           /* the op a B::OP names, or NULL */
SV  *son_b_op(pTHX_ OP *o);         /* a new mortal B::OP (its class as B's) */
OP  *son_strip_null(OP *o);         /* under each null wrapping one op only */
SV  *son_sv(pTHX_ SV *b);           /* the SV a B::SV names; NULL for none or a B::SPECIAL */
SV  *son_b_sv(pTHX_ SV *sv);        /* a new mortal B::SV (its class as B's) */
OP  *son_root(pTHX_ CV *cv);        /* its body, or NULL (an XS sub) */
PADNAME *son_padname(pTHX_ CV *cv, PADOFFSET targ);   /* or NULL */
SV  *son_pad_sv(pTHX_ CV *cv, PADOFFSET ix);          /* the first pad's, or NULL */
GV  *son_op_gv(pTHX_ CV *cv, OP *o);                  /* the glob a gv op names, or NULL */
CV  *son_gv_cv(pTHX_ GV *gv);                         /* a sub with a body, or NULL */

typedef struct { OP **a; SSize_t n, cap; } son_ops;   /* (Safefree a) */
void son_push_op(pTHX_ son_ops *l, OP *o);
void son_subtree_ops(pTHX_ OP *root, son_ops *l);     /* breadth first, as _walk_subtree */

/* A map from a pair of pointers, for what is worked out once of an op or a sub. */
typedef struct son_map son_map;
son_map *son_map_new(pTHX);
void     son_map_free(pTHX_ son_map *m);
void   **son_map_at(pTHX_ son_map *m, const void *a, const void *b);   /* its place (NULL in it when new), good until the next */
void   **son_map_find(son_map *m, const void *a, const void *b);       /* or NULL */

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

/* son_modsets.c: SoN::FromOptree::ModSets */
typedef struct { int loc, key; bool reshape, grows, vivifies; } son_store;
typedef struct { son_store *a; SSize_t n, cap; SV *perl; } son_stores;    /* perl: its answer as an array, made once */
typedef struct { int loc, key; char kind; signed char refd; } son_level;  /* kind: a h; refd: -1 not known */
typedef struct { son_level *l; SSize_t n; int holder; bool has_holder; } son_place;    /* holder: a loc, or -1 */
typedef struct { bool unknown, shares, method; CV **cvs; SSize_t ncvs; son_ops args; SV *perl; } son_site;

void son_modsets_boot(pTHX);
int  son_name(pTHX_ SV *sv);                /* a location or key as a number */
SV  *son_name_sv(int id);
bool son_name_is_index(int id);             /* all digits */
SV  *son_ask_perl(pTHX_ const char *name, CV *cv, SV *arg, I32 flags);     /* PKG::name($cv, ARG); NULL when undef */
bool son_lex(pTHX_ CV *cv, PADOFFSET targ, int *loc, bool *own);
int  son_gv_loc(pTHX_ char sigil, GV *gv);  /* -1 for none */
SV  *son_sv_of(pTHX_ CV *cv, OP *o);
int  son_const_key(pTHX_ CV *cv, OP *o);
bool son_container(pTHX_ CV *cv, OP *o, int *loc, OP **holder);
void son_target_effects(pTHX_ CV *cv, OP *o, bool whole, son_stores *e);
void son_stores_of(pTHX_ CV *cv, OP *o, son_stores *e);
son_site   *son_site_of(pTHX_ CV *cv, OP *o);
bool        son_callees(pTHX_ CV *cv, OP *o, son_site *s);
bool        son_returns_copies(pTHX_ CV *cv, OP *o);
son_stores *son_summary(pTHX_ CV *cv);
son_stores *son_op_effects(pTHX_ CV *cv, OP *o);
son_stores *son_subtree_effects(pTHX_ CV *cv, OP *o);
void son_own_effects(pTHX_ CV *cv, OP *o, son_stores *e);
void son_callee_effects(pTHX_ CV *cv, OP *o, son_stores *e);
bool son_is_call(const OP *o);
bool son_is_local(OP *o);
IV   son_stores_var(pTHX_ CV *cv, OP *o, SV *key);
bool son_stores_invocant(pTHX_ CV *cv, OP *o);
IV   son_call_stores_through_args(pTHX_ CV *cv, OP *o);
bool son_place_of(pTHX_ CV *cv, OP *o, son_place *p);
bool son_array_place(pTHX_ CV *cv, PADOFFSET targ, son_place *p);
bool son_aggregate_place(pTHX_ CV *cv, OP *o, son_place *p);
const char *son_conflict(pTHX_ const son_place *p, const son_store *e, SSize_t n);   /* NULL for none */
int  son_stores_loc(pTHX_ CV *cv, OP *o, SV *loc);
bool son_arg_localized(pTHX_ CV *cv, OP *call, bool places, bool elems, SV *only);
void son_mderef(pTHX_ CV *cv, OP *o, son_place *p);   /* a multideref's levels (Safefree p->l) */
/* as perl sees them */
SV  *son_store_sv(pTHX_ const son_store *e);          /* one hash an effect, for good */
AV  *son_stores_av(pTHX_ son_stores *e);              /* kept with e */
void son_store_from(pTHX_ SV *ref, son_store *e);
SV  *son_place_sv(pTHX_ const son_place *p);
void son_place_from(pTHX_ SV *ref, son_place *p);     /* (Safefree p->l) */
SV  *son_cvs_sv(pTHX_ const son_site *s);
SV  *son_site_sv(pTHX_ son_site *s);                  /* kept with s */

/* son_scan.c: SoN::FromOptree, what it asks of the optree alone */
void    son_loop_cycle(pTHX_ OP *start, bool all, son_ops *l);
bool    son_runs_only_after(OP *op, OP *w);
OP     *son_strip_null_up(OP *o);
const char *son_aliasing_consumer(OP *o);
OP     *son_operand_consumer(OP *o);
void    son_operand_kids(pTHX_ OP *op, son_ops *l);
bool    son_operand_read(pTHX_ OP *op, const son_ops *kids, SSize_t i);   /* kids: op's operand kids */
void    son_alias_list_items(pTHX_ OP *op, son_ops *l);
bool    son_is_call_argument(OP *o);
bool    son_stores_its_targ(pTHX_ OP *o);
bool    son_vivifies_foreach_list(OP *o);
void    son_entersub_args(pTHX_ OP *op, bool invocant, son_ops *l);
SSize_t son_conditional_intros(pTHX_ OP *root, PADOFFSET targ, bool main, bool *other, bool *once);

/* son_writes.c: SoN::FromOptree, what an op or a loop's body may write (a variable: its pad slot, or "$main::x") */
SV  *son_gvsv_key(pTHX_ OP *o);                       /* mortal, or NULL */
SV  *son_enteriter_key(pTHX_ OP *o);
bool son_op_writes_key(pTHX_ OP *o, SV *key);
bool son_demoted_rebinds(OP *op, bool values);
bool son_body_writes(pTHX_ OP *start, SV *key, bool all, bool values, bool stores);
HV  *son_may_write_targs(pTHX_ OP *start);            /* mortal */
bool son_is_args_array(pTHX_ CV *cv, OP *o);
SV  *son_array_key(pTHX_ CV *cv, OP *o);              /* mortal, or NULL */
bool son_removes_elements(pTHX_ CV *cv, OP *o);
bool son_args_after_removal(pTHX_ CV *cv, IV k, SV *key, bool calls);
bool son_kind_only_ref(OP *o);
bool son_in_straight_line(OP *o);
HV  *son_mutated_slots(pTHX_ OP *root);               /* mortal */
IV   son_exec_cycle(pTHX_ OP *op);
OP  *son_jump_loop(pTHX_ OP *op, OP *own);

/* son_lists.c: SoN::FromOptree's list rules (what perl hands on as an SV is read when its list is used) */
enum { SON_ARRAYS = 1, SON_REPORT = 2, SON_SNAP = 4, SON_HASH_CELLS = 8 };
void son_lists_boot(pTHX);
void son_kids_of_list(pTHX_ OP *o, son_ops *l);
bool son_handed_on_leaves(pTHX_ OP *o, son_ops *l);   /* whether they are a list's */
bool son_copied_leaves(pTHX_ OP *o, son_ops *l);
bool son_top_leaves(pTHX_ OP *o, son_ops *l);
bool son_reread_by_consumer(pTHX_ OP *o);
OP  *son_assign_target(pTHX_ OP *o);                  /* or NULL */
OP  *son_scalar_gv_op(OP *o);
OP  *son_arg_place_target(pTHX_ OP *o);
bool son_assigns_one_array(pTHX_ OP *o);
bool son_capture_var(pTHX_ CV *cv, OP *o);
IV   son_call_may_return_alias(pTHX_ CV *cv, OP *o);
IV   son_sv_may_be_stored(pTHX_ CV *cv, OP *p, const son_stores *e, bool matches);
IV   son_later_may_store_sv(pTHX_ CV *cv, OP *p, const son_ops *later);
void son_refuse_list_stored_later(pTHX_ CV *cv, const son_ops *ops, const son_ops *skip);
void son_refuse_moved_handed_on(pTHX_ CV *cv, const son_ops *items, int how, const son_stores *after, son_ops *moved);
void son_refuse_hash_values_stored(pTHX_ CV *cv, const son_ops *items, const son_stores *callee, SV *sim);
void son_refuse_args_handed_on(pTHX_ CV *cv, OP *call);

/* son_step.c: SoN::FromOptree, what the walk asks of each op */
void son_step_boot(pTHX);
void son_steps_boot(pTHX);                            /* son_steps.c: the step itself */
U32  son_step_cases(pTHX_ OP *o);
bool son_flag_on(pTHX_ OP *o, const char *name);
bool son_is_a_local(pTHX_ OP *o);
bool son_whole_deref_may_die(OP *o);
bool son_reads_through_ref(OP *o);
bool son_readonly_off_wire(pTHX_ OP *o);
bool son_readonly_unmarked(pTHX_ OP *o);

/* the nodes, their stamps, factory and graphs */
#include "son_node.h"

/* son_types.c: B::SoN, the passes that type a graph's nodes */
void son_types_boot(pTHX);

#endif
