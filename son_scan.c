/* ABOUTME: SoN::FromOptree's questions of the optree alone, in C: a loop's cycle of ops, and
 * ABOUTME: the `my`s under a condition. */

/* _args_read_after_removal($cv, $k, $key, $calls) -> whether $cv may read @_
 * once what it holds may be freed: after an op that removes an array's
 * elements (the first $k shifts of the array $key free none), or, $calls,
 * after a call. */

/* _removes_array_elements($cv, $op) -> $op removes elements from an array that
 * is not @_: shift, pop or splice of it, `undef @a`, a list assignment to
 * it (not a `my` it declares). Perl's @_ does not own its elements, and
 * one removed from the array it came from reads undef there after. */
#include "son.h"

#define IS_ONE SON_ONE_OF
#define IS_BRANCH(o)   IS_ONE(o, OP_AND, OP_OR, OP_DOR, OP_COND_EXPR)

/* the leaveloop of the loop a next, last or redo leaves; NULL for own's, or none */
/* _jump_loop($op, $own) -> the leaveloop of the loop a next/last/redo
 * $op jumps in, when it is a loop inside $own (else undef: $own's own, or
 * one outside it). Unlabelled, the innermost; labelled, the one whose
 * statement carries the label. */
OP *
son_jump_loop(pTHX_ OP *op, OP *own)
{
    const char *label = op_class(op) == OPclass_PVOP ? cPVOPx(op)->op_pv : NULL;
    OP *p, *k, *prev;
    for (p = op_parent(op); p; p = op_parent(p)) {
        const char *has;
        if (p == own) return NULL;
        if (!SON_IS(p, OP_LEAVELOOP)) continue;
        if (!label || !*label) return p;
        if (!op_parent(p)) continue;
        for (prev = NULL, k = SON_FIRST(op_parent(p)); k && k != p; k = OpSIBLING(k)) prev = k;
        if (k && prev && op_class(prev) == OPclass_COP && strEQ((has = CopLABEL(cCOPx(prev))) ? has : "", label)) return p;
    }
    return NULL;
}

/* The ops of the loop whose body begins at start: those that reach it again,
 * or all it reaches (all, or when none does). In the order they are met. */
void
son_loop_cycle(pTHX_ OP *start, bool all, son_ops *l)
{
    typedef struct { SSize_t from, next; } edge_t;       /* into an op: from another, and the edge before */
    son_ops met = { NULL, 0, 0 }, inside = { NULL, 0, 0 };
    son_map *at = son_map_new(aTHX), *in = NULL;         /* op -> its place in met, from 1 */
    edge_t *edge;
    SSize_t *into, *stack, i, edges = 0, cap = 256, n;
    bool *back, any = FALSE;
    OP *own = start, *next_to = NULL;

    while (own && !IS_ONE(own, OP_LEAVELOOP, OP_GREPWHILE, OP_MAPWHILE)) own = op_parent(own);
    if (own && SON_IS(own, OP_LEAVELOOP) && op_class(SON_FIRST(own)) == OPclass_LOOP) next_to = cLOOPx(SON_FIRST(own))->op_nextop;
    if (!next_to) next_to = start;

#define MEET(o) do { void **p_ = son_map_at(aTHX_ at, (o), NULL); \
        if (!*p_) { son_push_op(aTHX_ &met, (o)); *p_ = INT2PTR(void *, met.n); } to = PTR2IV(*p_) - 1; } while (0)
    Newx(edge, cap, edge_t);
    {
        SSize_t to;
        SSize_t from, *head, heads = 256;
        Newxz(head, heads, SSize_t);
        MEET(start);
        for (from = 0; from < met.n; from++) {
            OP *op = met.a[from], *succ[3], *inner = NULL;
            int ns = 0;
            if (IS_ONE(op, OP_NEXT, OP_LAST, OP_REDO) && (inner = son_jump_loop(aTHX_ op, own))) {
                OP *first = SON_FIRST(inner);
                const bool loop = op_class(first) == OPclass_LOOP;
                succ[ns++] = SON_IS(op, OP_LAST) || !loop ? inner->op_next
                    : SON_IS(op, OP_NEXT) ? cLOOPx(first)->op_nextop : cLOOPx(first)->op_redoop;
            }
            else if (SON_IS(op, OP_NEXT)) succ[ns++] = next_to;
            else if (!IS_ONE(op, OP_LAST, OP_RETURN, OP_DIE)) {
                succ[ns++] = op->op_next;
                if (op_class(op) == OPclass_LOGOP) succ[ns++] = cLOGOPx(op)->op_other;
                if (SON_IS(op, OP_REDO)) succ[ns++] = start;
            }
            for (i = 0; i < ns; i++) {
                if (!succ[i]) continue;
                MEET(succ[i]);
                if (to >= heads) {
                    const SSize_t was = heads;
                    while (to >= heads) heads *= 2;
                    Renew(head, heads, SSize_t);
                    Zero(head + was, heads - was, SSize_t);
                }
                if (edges + 1 >= cap) {
                    cap *= 2;
                    Renew(edge, cap, edge_t);
                }
                edge[++edges] = (edge_t){ from, head[to] };       /* (from 1: 0 ends a list) */
                head[to] = edges;
            }
        }
        into = head;
    }
#undef MEET
    Newxz(back, met.n, bool);
    Newx(stack, met.n, SSize_t);
    n = 0;
    stack[n++] = 0;
    back[0] = TRUE;
    while (n) {
        SSize_t e;
        for (e = into[stack[--n]]; e; e = edge[e].next)
            if (!back[edge[e].from]) {
                back[edge[e].from] = any = TRUE;
                stack[n++] = edge[e].from;
            }
    }
    if (!any) all = TRUE;
    if (own) {
        in = son_map_new(aTHX);
        son_subtree_ops(aTHX_ own, &inside);
        for (i = 0; i < inside.n; i++) *son_map_at(aTHX_ in, inside.a[i], NULL) = own;
    }
    for (i = 0; i < met.n; i++)
        if ((all || back[i]) && (!in || son_map_find(in, met.a[i], NULL))) son_push_op(aTHX_ l, met.a[i]);
    son_map_free(aTHX_ at);
    if (in) son_map_free(aTHX_ in);
    Safefree(met.a);
    Safefree(inside.a);
    Safefree(edge);
    Safefree(into);
    Safefree(stack);
    Safefree(back);
}

/* p's child that holds w, or NULL */
static OP *
child_holding(const OP *p, OP *w)
{
    OP *up;
    for (; (up = op_parent(w)); w = up)
        if (up == p) return w;
    return NULL;
}

/* _arm_intro_skip_value($factory, $targ) -> what a `my` the arm declared
 * holds where the arm was skipped, or undef when $targ is no `my` of this
 * CV (a first read of an outer slot binds in the arm too).
 * 
 * `my @e = (7, 8) if $c` (sixth final audit, U3, 29 probes): the arm's
 * `my` was bound only in the arm's snapshot and the void merge keeps
 * what both sides bound, so the store was dropped with no GAP. Skipped,
 * the variable is what its pad holds: perl clears a `my` at scope exit
 * only where its introduction ran, so the pad is empty -- unless its
 * scope is re-entered (a sub, a loop) and something else writes it, the
 * `my $x if 0` static: then the old value is the answer, refused here.
 * _runs_only_after($op, $w) -> true when $w can run only where $op has, in
 * one entry of the scope they share. Climbed from $op: `$c` having run
 * (or, $true, having come out true) says $op ran. */
bool
son_runs_only_after(OP *op, OP *w)
{
    OP *c = op, *p, *k, *wc;
    bool must = FALSE;                   /* the truth of c is what it ran */
    for (; (p = op_parent(c)); c = p) {
        const bool first  = SON_HAS_KIDS(p) && SON_FIRST(p) == c;
        const bool branch = IS_BRANCH(p) || IS_ONE(p, OP_ANDASSIGN, OP_ORASSIGN, OP_DORASSIGN);
        const bool is_and = IS_ONE(p, OP_AND, OP_ANDASSIGN);
        if ((wc = child_holding(p, w))) {
            if (branch) {
                if (!first) return FALSE;
                return !must || is_and || (SON_IS(p, OP_COND_EXPR) && OpSIBLING(SON_FIRST(p)) == wc);
            }
            if (must) return FALSE;
            for (k = OpSIBLING(c); k; k = OpSIBLING(k))
                if (k == wc) return TRUE;
            return FALSE;
        }
        if (branch) {
            if (is_and) must = must || !first;
            else if (!first || must) return FALSE;
        }
        else if (IS_ONE(p, OP_GREPWHILE, OP_MAPWHILE, OP_LEAVETRY, OP_LEAVEEVAL, OP_LEAVETRYCATCH, OP_SUBST, OP_SUBSTCONT, OP_ONCE,
                        OP_RANGE, OP_FLIP, OP_FLOP)
                 /* (an elsif's own statement is worth its last op) */
                 || (must && !SON_IS(p, OP_NULL) && !(SON_IS(p, OP_LINESEQ) && !OpHAS_SIBLING(c))))
            return FALSE;
    }
    return FALSE;
}

/* whether o, a `my`, is in a branch of its own statement or block */
static bool
is_conditional(OP *c)
{
    OP *p;
    for (; (p = op_parent(c)); c = p) {
        if (IS_BRANCH(p) && SON_FIRST(p) != c) return TRUE;
        if (IS_ONE(p, OP_LEAVE, OP_SCOPE, OP_LINESEQ, OP_LEAVELOOP, OP_LEAVESUB, OP_LEAVETRY, OP_LEAVEEVAL, OP_GREPWHILE, OP_MAPWHILE))
            return FALSE;
    }
    return FALSE;
}

/* whether nothing o is in can run it twice */
static bool
runs_once(OP *o)
{
    while ((o = op_parent(o)))
        if (!IS_ONE(o, OP_LINESEQ, OP_NEXTSTATE, OP_NULL, OP_LEAVE, OP_ENTER, OP_SCOPE, OP_AND, OP_OR, OP_DOR, OP_ANDASSIGN, OP_ORASSIGN,
                    OP_DORASSIGN, OP_COND_EXPR, OP_AASSIGN, OP_SASSIGN, OP_PADSV_STORE, OP_LIST, OP_PUSHMARK))
            return FALSE;
    return TRUE;
}

/* how many `my`s of targ under root are under a condition; and, when any is,
 * whether a write runs where none has, and whether each runs once at most */
/* _conditional_intros($root, $targ, $main) -> of the `my`s of $targ under a
 * condition: how many, whether a write can run where none of them has, and
 * whether each runs once at most (in the main program, in no loop). Nothing
 * when there is none. */
SSize_t
son_conditional_intros(pTHX_ OP *root, PADOFFSET targ, bool main, bool *other, bool *once)
{
    son_ops ops = { NULL, 0, 0 }, intro = { NULL, 0, 0 }, write = { NULL, 0, 0 };
    SSize_t i, j;
    const U8 split_lex = OPpSPLIT_LEX | OPpSPLIT_ASSIGN;
    son_subtree_ops(aTHX_ root, &ops);
    for (i = 0; i < ops.n; i++) {
        OP *o = ops.a[i];
        const bool pad = IS_ONE(o, OP_PADSV, OP_PADAV, OP_PADHV);
        if (SON_IS(o, OP_SPLIT)) {
            if ((o->op_private & split_lex) != split_lex || cPMOPx(o)->op_pmreplrootu.op_pmtargetoff != targ) continue;
        }
        else if (SON_IS(o, OP_PADRANGE)) {
            if (targ < o->op_targ || targ >= o->op_targ + (o->op_private & OPpPADRANGE_COUNTMASK)) continue;
        }
        else if (o->op_targ != targ || !(pad || IS_ONE(o, OP_PADSV_STORE, OP_AELEMFAST_LEX) || son_stores_its_targ(aTHX_ o))) continue;
        if (o->op_private & OPpLVAL_INTRO) {
            if (is_conditional(o)) son_push_op(aTHX_ &intro, o);
        }
        /* (an element of it stored: the MOD is the element's) */
        else if (!pad || (o->op_flags & OPf_MOD)
                 || (!SON_IS(o, OP_PADSV) && (o->op_flags & OPf_REF) && op_parent(o) && (op_parent(o)->op_flags & OPf_MOD))) {
            OP *p = op_parent(o);
            if (!(IS_ONE(o, OP_PADAV, OP_PADHV) && p && !(p->op_flags & OPf_MOD)
                  && ((SON_IS(o, OP_PADHV) && (o->op_private & OPpPADHV_ISKEYS)) || IS_ONE(p, OP_KEYS, OP_VALUES, OP_EACH))))
                son_push_op(aTHX_ &write, o);
        }
    }
    *other = FALSE;
    for (i = 0; intro.n && i < write.n && !*other; i++) {
        for (j = 0; j < intro.n && !son_runs_only_after(intro.a[j], write.a[i]); j++) ;
        *other = j == intro.n;
    }
    *once = main;
    for (i = 0; i < intro.n && *once; i++) *once = runs_once(intro.a[i]);
    i = intro.n;
    Safefree(ops.a);
    Safefree(intro.a);
    Safefree(write.a);
    return i;
}

/* o's first kid, where B's op object has one to give */
static OP *
first_kid(pTHX_ OP *o)
{
    switch (op_class(o)) {
    case OPclass_BASEOP: case OPclass_SVOP: case OPclass_PADOP: case OPclass_PVOP: case OPclass_COP:
        croak("%s has no kids", PL_op_name[o->op_type]);
    case OPclass_METHOP:
        return SON_HAS_KIDS(o) ? SON_FIRST(o) : NULL;
    default:
        return SON_FIRST(o);
    }
}

OP *
son_strip_null_up(OP *o)
{
    OP *p;
    while (SON_IS(o, OP_NULL) && (p = op_parent(o))) o = p;
    return o;
}

/* what aliases the value o hands on: a call, a foreach, a map or a grep; or NULL */
const char *
son_aliasing_consumer(OP *o)
{
    OP *p = op_parent(o), *up;
    while (p && IS_ONE(p, OP_NULL, OP_LIST) && (up = op_parent(p))) p = up;
    if (!p) return NULL;
    switch (p->op_type) {
    case OP_ENTERSUB:  return "call";
    case OP_ENTERITER: return "foreach";
    case OP_MAPSTART:  return "map";
    case OP_GREPSTART: return "grep";
    default:           return NULL;
    }
}

/* the op that takes o's value, through what only chooses it; or NULL */
OP *
son_operand_consumer(OP *o)
{
    OP *p = op_parent(o), *up;
    while (p && (IS_BRANCH(p) || SON_IS(p, OP_NULL)) && (up = op_parent(p))) p = up;
    return p;
}

/* op's kids, those of a list folded into it in the list's place */
void
son_operand_kids(pTHX_ OP *op, son_ops *l)
{
    OP *k;
    for (k = first_kid(aTHX_ op); k; k = OpSIBLING(k)) {
        OP *f = SON_IS(k, OP_NULL) && SON_HAS_KIDS(k) ? SON_FIRST(k) : NULL;
        if (f && (SON_IS(f, OP_PUSHMARK) || (SON_IS(f, OP_NULL) && f->op_targ == OP_PUSHMARK))) son_operand_kids(aTHX_ k, l);
        else son_push_op(aTHX_ l, k);
    }
}

/* whether op reads kid i's value when it runs (_operands_read says why) */
bool
son_operand_read(pTHX_ OP *op, const son_ops *kids, SSize_t i)
{
    OP *k = kids->a[i];
    SSize_t j, args = 0;
    if ((k->op_flags & OPf_WANT) == OPf_WANT_VOID) return FALSE;
    if ((k->op_flags & OPf_MOD) && !SON_ONE_OF(op, OP_PRTF, OP_SPRINTF)
        && !(SON_ONE_OF(son_strip_null(k), OP_PADSV, OP_GVSV)
             && SON_ONE_OF(op, OP_JOIN, OP_PRINT, OP_SAY, OP_MULTICONCAT))) return FALSE;
    if (SON_IS(op, OP_SASSIGN)) return i != kids->n - 1;
    if (i) return TRUE;
    if (op->op_flags & OPf_STACKED) return FALSE;
    if (!SON_IS(op, OP_SUBSTR)) return TRUE;
    for (j = 0; j < kids->n; j++) args += !SON_IS(kids->a[j], OP_PUSHMARK);
    return !(op->op_flags & OPf_MOD) && args <= 3;
}

/* the items a foreach, map or grep aliases */
void
son_alias_list_items(pTHX_ OP *op, son_ops *l)
{
    OP *k = first_kid(aTHX_ op);
    if (SON_IS(op, OP_ENTERITER)) {
        while (k && !(IS_ONE(k, OP_NULL, OP_LIST) && SON_HAS_KIDS(k) && SON_FIRST(k) && SON_IS(SON_FIRST(k), OP_PUSHMARK))) k = OpSIBLING(k);
        k = k ? OpSIBLING(SON_FIRST(k)) : NULL;
    }
    else {
        if (k) k = OpSIBLING(k);
        if (k) k = OpSIBLING(k);
    }
    for (; k; k = OpSIBLING(k)) son_push_op(aTHX_ l, k);
}

bool
son_is_call_argument(OP *o)
{
    int up;
    for (up = 0; up < 6 && (o = op_parent(o)); up++) {
        if (SON_IS(o, OP_ENTERSUB)) return TRUE;
        if (IS_ONE(o, OP_SASSIGN, OP_AASSIGN, OP_NEXTSTATE, OP_LEAVE, OP_LINESEQ, OP_SCOPE, OP_AND, OP_OR, OP_COND_EXPR)) return FALSE;
    }
    return FALSE;
}

/* (`my $x` as the target of the op itself; an undef's, which core's table of such ops leaves out) */
bool
son_stores_its_targ(pTHX_ OP *o)
{
    return (o->op_private & OPpTARGET_MY) && ((PL_opargs[o->op_type] & OA_TARGLEX) || SON_IS(o, OP_UNDEF));
}

bool
son_vivifies_foreach_list(OP *o)
{
    const U8 deref = o->op_private & OPpDEREF;
    if (!SON_IS(o, OP_PADSV) || !(o->op_flags & OPf_MOD) || (deref != OPpDEREF_AV && deref != OPpDEREF_HV)) return FALSE;
    o = op_parent(o);
    if (!o || !IS_ONE(o, OP_RV2AV, OP_RV2HV)) return FALSE;
    while (o && IS_ONE(o, OP_RV2AV, OP_RV2HV, OP_VALUES, OP_NULL, OP_LIST, OP_COND_EXPR)) o = op_parent(o);
    return o && SON_IS(o, OP_ENTERITER);
}

/* what `scalar( ... )` is of, where that is a scalar: perl hands on the variable (_under_scalar) */
/* _under_scalar($op) -> what `scalar( ... )` is of, where that is a scalar: perl
 * hands on the variable itself, `sub f { $_[0]++ } f( scalar($x) )` steps $x. (Of
 * an array or a hash it is a count, its own value.) */
static OP *
under_scalar(OP *op)
{
    while (SON_IS(op, OP_SCALAR) && SON_HAS_KIDS(op)) {
        OP *of = son_strip_null(SON_FIRST(op));
        if (!IS_ONE(of, OP_SCALAR, OP_PADSV, OP_GVSV, OP_RV2SV, OP_AELEM, OP_AELEMFAST, OP_AELEMFAST_LEX, OP_HELEM, OP_MULTIDEREF, OP_COND_EXPR)) break;
        op = of;
    }
    return op;
}

/* a call's arguments, and with the callee after them (all kids but the
 * invocant of a list not folded), or the invocant too and no callee */
void
son_entersub_args(pTHX_ OP *op, bool invocant, son_ops *l)
{
    OP *f, *k;
    if (!invocant && !SON_IS(op, OP_ENTERSUB)) return;
    f = first_kid(aTHX_ op);
    if (invocant) {
        k = SON_IS(f, OP_PUSHMARK) ? OpSIBLING(f) : SON_HAS_KIDS(f) ? SON_FIRST(f) : NULL;
        for (; k; k = OpSIBLING(k))
            if (!SON_IS(k, OP_PUSHMARK)) son_push_op(aTHX_ l, under_scalar(k));
        if (l->n) l->n--;
        return;
    }
    if (!f) return;
    if (SON_IS(f, OP_PUSHMARK)) {
        k = OpSIBLING(f);
        if (k) k = OpSIBLING(k);
    }
    else k = SON_HAS_KIDS(f) ? SON_FIRST(f) : NULL;
    for (; k; k = OpSIBLING(k)) son_push_op(aTHX_ l, under_scalar(k));
}
