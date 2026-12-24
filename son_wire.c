/* ABOUTME: SoN::Serialize::JSON in C: a graph's nodes put in the wire's order, and each written
 * ABOUTME: with its fields. The Perl subs say what each field is for. */
#include "son.h"

static GV *stash_keys, *arg_read_at, *json_true, *json_false;
static U32 walk;                  /* this graph's mark on the ids met */

#define IS(sv, text)     ((sv) && strEQ(SvPV_nolen(sv), text))
#define IS_TRUE(sv)      ((sv) && SvTRUE(sv))
#define PUT(h, name, sv) (void)hv_stores((h), name, (sv))
#define COPY(sv)         ((sv) ? newSVsv(sv) : newSV(0))
#define J_TRUE           newSVsv(GvSV(json_true))
#define J_FALSE          newSVsv(GvSV(json_false))

/* where a node is written: by the marks of the walk, or by a hash of ids */
static SV *
place_of(pTHX_ const son_node *n, HV *places)
{
    if (places) {
        HE *he = hv_fetch_ent(places, n->id->sv, 0, n->id->hash);
        return he && SvOK(HeVAL(he)) ? HeVAL(he) : NULL;
    }
    return n->id->wire == walk && n->id->place >= 0 ? sv_2mortal(newSViv(n->id->place)) : NULL;
}

static SV *
need_place(pTHX_ SV *sv, HV *places)
{
    const son_node *n = son_node_of(sv);
    if (!n) croak("Can't call method \"id\" on an undefined value");
    return COPY(place_of(aTHX_ n, places));
}

static AV *
list_in(SV *sv)
{
    return sv && SvROK(sv) && SvTYPE(SvRV(sv)) == SVt_PVAV ? (AV *)SvRV(sv) : NULL;
}

/* (`0 + $x`: a count, a number on the wire however it was given) */
static SV *
number(pTHX_ SV *sv)
{
    const NV nv = SvNV(sv);
    return SvIOK(sv) || nv == (NV)(IV)nv ? newSViv(SvIV(sv)) : newSVnv(nv);
}

static bool
is_name(pTHX_ SV *sv)
{
    STRLEN len;
    const U8 *s = (const U8 *)SvPV(sv, len), *const e = s + len;
    if (!len || !isIDFIRST_A(*s)) return FALSE;
    if (SvUTF8(sv)) { while (s < e && isWORDCHAR_utf8_safe(s, e)) s += UTF8SKIP(s); }
    else while (s < e && isWORDCHAR_L1(*s)) s++;
    return s == e;
}

/* whether a constant-key read of %main:: finds its key */
static void
stash_has(pTHX_ const son_node *n, HV *h)
{
    HV *keys = GvHV(stash_keys);
    const son_node *of = son_input(n, 0), *k = son_input(n, 1);
    HE *he;
    if (!keys || !HvUSEDKEYS(keys)) return;
    if (!of || of->kind != K_EntryDef || !IS(of->x[EntryDef_sigil], "%") || !IS(of->x[EntryDef_symbol], "main::")) return;
    if (!k || k->kind != K_Constant || !IS(k->x[Constant_const_type], "string") || !k->x[Constant_value]
        || !is_name(aTHX_ k->x[Constant_value])) return;
    he = hv_fetch_ent(keys, k->x[Constant_value], 0, 0);
    if (he && !SvTRUE(HeVAL(he))) return;
    PUT(h, "stash_has", newSViv(he != NULL));
}

/* where each place argument's variable was read, for the promotion pass */
static void
read_at(pTHX_ const son_node *n, HV *h, HV *places)
{
    HV *by = GvHV(arg_read_at);
    char key[TYPE_CHARS(UV)];
    SV **at;
    AV *from, *to;
    SSize_t i;
    if (!by || !n->body || !HvUSEDKEYS(by)) return;
    at = hv_fetch(by, key, my_snprintf(key, sizeof key, "%" UVuf, PTR2UV(n->body)), 0);
    if (!at || !(from = list_in(*at))) return;
    PUT(h, "arg_read_at", newRV_noinc((SV *)(to = newAV())));
    for (i = 0; i <= av_top_index(from); i++) {
        SV **e = av_fetch(from, i, 0);
        const son_node *r = e ? son_node_of(*e) : NULL;
        av_push(to, COPY(r ? place_of(aTHX_ r, places) : NULL));
    }
}

/* a node's fields beside its inputs, or NULL when it has none to tell */
static HV *
fields_of(pTHX_ son_node *n, HV *places)
{
    HV *h = newHV();
    SV **x = n->x;
    bool always = TRUE;                  /* told even when empty */
#define ALWAYS(name, f)  PUT(h, name, COPY(x[f]))
#define IF_SET(name, f)  if (x[f]) PUT(h, name, newSVsv(x[f]))
#define INTEGER          if (son_is_integer(aTHX_ n)) PUT(h, "integer", J_TRUE)
#define IF_TRUE(name, f) if (IS_TRUE(x[f])) PUT(h, name, J_TRUE)
#define SITE(K)          if (x[K##_line]) { ALWAYS("file", K##_file); ALWAYS("line", K##_line); }
    switch (n->kind) {
    case K_Constant:
        ALWAYS("const_type", Constant_const_type);
        if (x[Constant_value]) {
            STRLEN len;
            const char *s = SvPV(x[Constant_value], len);
            PUT(h, "value", newSVpvn_utf8(s, len, SvUTF8(x[Constant_value])));
        }
        else PUT(h, "value", newSV(0));
        IF_SET("flags", Constant_flags);
        break;
    case K_Call:
        ALWAYS("dispatch_kind", Call_dispatch_kind);
        ALWAYS("name", Call_name);
        read_at(aTHX_ n, h, places);
        IF_SET("sort_cmp", Call_sort_cmp);
        IF_SET("sort_order", Call_sort_order);
        IF_SET("sort_cmp_body", Call_sort_cmp_body);
        IF_SET("sort_package", Call_sort_package);
        IF_SET("want", Call_want);
        IF_TRUE("shares_args", Call_shares_args);
        IF_TRUE("string_eval", Call_string_eval);
        IF_SET("eval_id", Call_eval_id);
        SITE(Call);
        IF_SET("package", Call_site_package);
        IF_TRUE("external", Call_external);
        IF_TRUE("xs", Call_xs);
        IF_SET("class_name", Call_class_name);
        IF_SET("param_names", Call_param_names);
        break;
    case K_Ref:
        always = FALSE;
        IF_TRUE("each", Ref_each);
        IF_TRUE("fresh_each_pass", Ref_fresh_each_pass);
        IF_SET("lvalue", Ref_lvalue);
        IF_TRUE("anon", Ref_anon);
        SITE(Ref);
        break;
    case K_BitAnd:     always = FALSE; IF_SET("flavor", BitAnd_flavor); INTEGER; break;
    case K_BitOr:      always = FALSE; IF_SET("flavor", BitOr_flavor); INTEGER; break;
    case K_BitXor:     always = FALSE; IF_SET("flavor", BitXor_flavor); INTEGER; break;
    case K_Complement: always = FALSE; IF_SET("flavor", Complement_flavor); INTEGER; break;
    case K_ArrayLiteral:
        IF_SET("sigil", ArrayLiteral_sigil);
        IF_SET("symbol", ArrayLiteral_symbol);
        IF_TRUE("rebinds", ArrayLiteral_rebinds);
        break;
    case K_HashLiteral:
        IF_SET("sigil", HashLiteral_sigil);
        IF_SET("symbol", HashLiteral_symbol);
        IF_TRUE("rebinds", HashLiteral_rebinds);
        break;
    case K_AnonSub: {
        AV *captures = list_in(x[AnonSub_captures]);
        IF_SET("name", AnonSub_name);
        if (captures && av_count(captures)) ALWAYS("captures", AnonSub_captures);
        break;
    }
    case K_MakeCell:
        IF_SET("cell_name", MakeCell_cell_name);
        PUT(h, "captured_written", IS_TRUE(x[MakeCell_captured_written]) ? J_TRUE : J_FALSE);
        IF_TRUE("fresh_each_pass", MakeCell_fresh_each_pass);
        break;
    case K_CellParam:
        ALWAYS("index", CellParam_index);
        IF_SET("name", CellParam_name);
        break;
    case K_Phi: {
        AV *from = list_in(x[Phi_predecessors]);
        PUT(h, "region", need_place(aTHX_ x[Phi_region], places));
        if (from && av_count(from)) {
            AV *to = newAV();
            SSize_t i;
            for (i = 0; i <= av_top_index(from); i++) {
                SV **e = av_fetch(from, i, 0), *at;
                const son_node *p = e ? son_node_of(*e) : NULL;
                if (!p || !(at = place_of(aTHX_ p, places))) break;
                av_push(to, newSVsv(at));
            }
            if (i > av_top_index(from)) PUT(h, "predecessors", newRV_noinc((SV *)to));
            else SvREFCNT_dec_NN(to);
        }
        IF_TRUE("memory", Phi_memory);
        if (n->v2_only) PUT(h, "exits", J_TRUE);
        break;
    }
    case K_Proj: ALWAYS("index", Proj_index); break;
    case K_Assign:
        always = FALSE;
        IF_TRUE("record", Assign_record);
        IF_TRUE("if_changed", Assign_if_changed);
        if (x[Assign_targets]) PUT(h, "targets", number(aTHX_ x[Assign_targets]));
        IF_TRUE("local", Assign_local);
        break;
    case K_Return:
        always = FALSE;
        IF_TRUE("implicit", Return_implicit);
        IF_TRUE("valueless", Return_valueless);
        break;
    case K_PackageMark: ALWAYS("package", PackageMark_package); break;
    case K_Leave:       ALWAYS("kind", Leave_kind); ALWAYS("label", Leave_label); break;
    case K_TernaryExpr:
        always = FALSE;
        if (x[TernaryExpr_rebind_arm]) PUT(h, "rebind_arm", number(aTHX_ x[TernaryExpr_rebind_arm]));
        break;
    case K_LexicalAccess:
        IF_SET("sigil", LexicalAccess_sigil);
        IF_SET("symbol", LexicalAccess_symbol);
        if (IS_TRUE(x[LexicalAccess_shared])) PUT(h, "shared", newSViv(1));
        if (IS_TRUE(x[LexicalAccess_file])) ALWAYS("file", LexicalAccess_file);
        break;
    case K_FieldAccess: ALWAYS("field_index", FieldAccess_field_index); ALWAYS("field_stash", FieldAccess_field_stash); break;
    case K_FieldInit:   ALWAYS("field_index", FieldInit_field_index); ALWAYS("field_stash", FieldInit_field_stash); break;
    case K_Parameter:
        ALWAYS("index", Parameter_index);
        ALWAYS("name", Parameter_name);
        ALWAYS("sigil", Parameter_sigil);
        IF_SET("default_when", Parameter_default_when);
        break;
    case K_EntryWrite:
        always = FALSE;
        IF_TRUE("binds", EntryWrite_binds);
        IF_TRUE("local", EntryWrite_local);
        break;
    case K_Loop:
        PUT(h, "bound", IS(x[Loop_bound], "entry") ? newSVpvs("entry") : newSVpvs("each"));
        break;
    case K_EntryDef: {
        SV *metaclass = son_metaclass(aTHX_ n);
        ALWAYS("package", EntryDef_package);
        ALWAYS("sigil", EntryDef_sigil);
        ALWAYS("symbol", EntryDef_symbol);
        if (SvOK(metaclass)) PUT(h, "metaclass", newSVsv(metaclass));
        break;
    }
    case K_CompoundAssign: ALWAYS("op", CompoundAssign_op); break;
    case K_PostfixDeref:
        ALWAYS("sigil", PostfixDeref_sigil);
        if (IS_TRUE(x[PostfixDeref_copy])) PUT(h, "copy", newSViv(1));
        if (IS_TRUE(x[PostfixDeref_place])) PUT(h, "place", J_TRUE);
        if (x[PostfixDeref_line]) {
            ALWAYS("eval_id", PostfixDeref_eval_id);
            SITE(PostfixDeref);
            PUT(h, "strict", IS_TRUE(x[PostfixDeref_strict]) ? J_TRUE : J_FALSE);
            ALWAYS("package", PostfixDeref_package);
        }
        break;
    case K_Match:
    case K_RegexMatch: {
        AV *code = list_in(x[n->kind == K_Match ? (int)Match_code_bodies : (int)Regex_code_bodies]);
        if (n->kind == K_Match) ALWAYS("flags", Match_flags);
        else { ALWAYS("pattern", Regex_pattern); ALWAYS("flags", Regex_flags); }
        if (code) PUT(h, "code_bodies", newRV_noinc((SV *)newAVav(code)));
        break;
    }
    case K_Print: always = FALSE; IF_TRUE("has_filehandle", Print_has_filehandle); break;
    case K_Count: always = FALSE; IF_TRUE("presence_test", Count_presence_test); break;
    case K_RegexSubst:
        ALWAYS("pattern", Regex_pattern);
        ALWAYS("replacement", RegexSubst_replacement);
        ALWAYS("flags", Regex_flags);
        IF_TRUE("pattern_is_input", RegexSubst_pattern_is_input);
        IF_SET("replacement_body", RegexSubst_replacement_body);
        break;
    case K_Divide:
        always = FALSE;
        if (x[Divide_line]) { IF_SET("eval_id", Divide_eval_id); SITE(Divide); }
        IF_TRUE("integer", BinOp_integer);
        break;
    case K_Modulo:
        always = FALSE;
        if (x[Modulo_line]) { IF_SET("eval_id", Modulo_eval_id); SITE(Modulo); }
        IF_TRUE("integer", BinOp_integer);
        break;
    case K_Unwind:
        always = FALSE;
        IF_SET("eval_id", Unwind_eval_id);
        SITE(Unwind);
        IF_TRUE("rethrow", Unwind_rethrow);
        if (x[Unwind_leave]) { ALWAYS("leave", Unwind_leave); ALWAYS("label", Unwind_label); }
        break;
    case K_Region: {
        const son_node *entry = son_node_of(x[Region_eval_entry]);
        SV *at = NULL;
        always = FALSE;
        if (IS_TRUE(x[Region_catch])) PUT(h, "catch", J_TRUE);
        else if (!entry || !(at = place_of(aTHX_ entry, places))) break;
        else {
            PUT(h, "eval_entry", newSVsv(at));
            IF_SET("eval_want", Region_eval_want);
            IF_TRUE("eval_may_die", Region_eval_may_die);
        }
        IF_SET("eval_id", Region_eval_id);
        break;
    }
    case K_ReadOnly:   PUT(h, "if_false", newSViv(IS_TRUE(x[ReadOnly_if_false]) ? 1 : 0)); break;
    case K_Chomp:      ALWAYS("kind", Chomp_kind); break;
    case K_ChompValue: ALWAYS("kind", ChompValue_kind); break;
    case K_Transliterate:
        ALWAYS("from", Transliterate_from);
        ALWAYS("to", Transliterate_to);
        ALWAYS("flags", Transliterate_flags);
        break;
    case K_ListAppend: ALWAYS("collector", ListAppend_collector); break;
    case K_Slice:
        always = FALSE;
        if (IS_TRUE(x[Slice_index_count])) ALWAYS("index_count", Slice_index_count);
        IF_SET("kind", Slice_kind);
        if (IS_TRUE(x[Slice_vivify])) PUT(h, "vivify", newSViv(1));
        break;
    case K_RegexCapture: ALWAYS("n", RegexCapture_n); break;
    case K_EnvRead:      ALWAYS("key", EnvRead_key); break;
    case K_NewObject:    ALWAYS("class_name", NewObject_class_name); break;
    case K_SubDefined: {
        AV *unless = list_in(x[SubDefined_unless]);
        ALWAYS("name", SubDefined_name);
        PUT(h, "answer", newSViv(IS_TRUE(x[SubDefined_answer]) ? 1 : 0));
        PUT(h, "unless", newRV_noinc((SV *)(unless ? newAVav(unless) : newAV())));
        break;
    }
    case K_VarDecl: ALWAYS("scope", VarDecl_scope); break;
    case K_Coerce:  ALWAYS("from_repr", Coerce_from_repr); ALWAYS("to_repr", Coerce_to_repr); break;
    case K_Exists:  always = FALSE; IF_SET("kind", Exists_kind); stash_has(aTHX_ n, h); break;
    case K_Delete:  always = FALSE; IF_SET("kind", Delete_kind); break;
    case K_ElemRestore:
        always = FALSE;
        IF_SET("kind", ElemRestore_kind);
        if (IS_TRUE(x[ElemRestore_at_return])) PUT(h, "at_return", newSViv(1));
        break;
    case K_Subscript:  always = FALSE; IF_SET("kind", Subscript_kind); stash_has(aTHX_ n, h); break;
    case K_Lvalue:     ALWAYS("kind", Lvalue_kind); break;
    case K_LocalAlias: ALWAYS("name", LocalAlias_name); break;
    case K_Length:
        always = FALSE;
        if (IS_TRUE(x[Length_bytes])) PUT(h, "bytes", newSViv(1));
        break;
    default: always = FALSE; if (son_is_integer(aTHX_ n)) PUT(h, "integer", J_TRUE);
    }
#undef ALWAYS
#undef IF_SET
#undef INTEGER
#undef IF_TRUE
#undef SITE
    if (always || HvUSEDKEYS(h)) return h;
    SvREFCNT_dec_NN(h);
    return NULL;
}

/* THE WIRE'S ORDER */

typedef struct { son_node **a; SSize_t n, cap; } list_t;

static void
push(pTHX_ list_t *l, son_node *n)
{
    if (l->n == l->cap) {
        l->cap = l->cap ? l->cap * 2 : 64;
        Renew(l->a, l->cap, son_node *);
    }
    l->a[l->n++] = n;
}

/* the first met of an id is the one that is written */
static void
meet(pTHX_ list_t *l, son_node *n)
{
    if (!n || n->id->wire == walk) return;
    n->id->wire  = walk;
    n->id->place = -1;
    n->id->state = 0;
    push(aTHX_ l, n);
}

/* each node of an input, which may be a list of them; the first input alone when so said */
static void
each_input(pTHX_ const son_node *n, bool first, list_t *l, void (*with)(pTHX_ list_t *, son_node *))
{
    SSize_t i, j;
    const SSize_t end = first ? son_ninputs(n) > 0 : son_ninputs(n);
    for (i = 0; i < end; i++) {
        SV *in = son_input_sv(n, i);
        AV *av = list_in(in);
        if (!av) with(aTHX_ l, in ? son_node_of(in) : NULL);
        else for (j = 0; j <= av_top_index(av); j++) {
            SV **e = av_fetch(av, j, 0);
            with(aTHX_ l, e ? son_node_of(*e) : NULL);
        }
    }
}

static void
push_some(pTHX_ list_t *l, son_node *n)
{
    if (n) push(aTHX_ l, n);
}

#define REGION_OF(n) ((n)->kind == K_Phi ? son_node_of((n)->x[Phi_region]) : NULL)

/* what is written before n: not a loop's back edge, which closes its cycle */
static void
before(pTHX_ const son_node *n, list_t *l)
{
    const son_node *r = REGION_OF(n);
    each_input(aTHX_ n, n->kind == K_Loop || (r && r->kind == K_Loop), l, push_some);
    push_some(aTHX_ l, (son_node *)r);
    push_some(aTHX_ l, son_control_in(n));
    push_some(aTHX_ l, n->mem_in);
}

/* n after all it stands on, each once (a stack of its own: a deep graph is a deep walk) */
static void
visit(pTHX_ son_node *n, list_t *order, list_t *open, list_t *todo)
{
    /* (open: the nodes begun; todo: for each, a NULL and what is still to visit before it, last first) */
    push(aTHX_ todo, n);
    while (todo->n) {
        n = todo->a[--todo->n];
        if (!n) {
            n = open->a[--open->n];
            n->id->state = 2;
            push(aTHX_ order, n);
        }
        else if (!n->id->state) {
            SSize_t from, to;
            n->id->state = 1;
            push(aTHX_ open, n);
            push(aTHX_ todo, NULL);
            from = todo->n;
            before(aTHX_ n, todo);
            for (to = todo->n - 1; from < to; from++, to--) {
                son_node *swap = todo->a[from];
                todo->a[from] = todo->a[to];
                todo->a[to] = swap;
            }
        }
    }
}

static void
free_lists(pTHX_ void *p)
{
    list_t *l = (list_t *)p;
    int i;
    for (i = 0; i < 4; i++) Safefree(l[i].a);
    Safefree(l);
}

static AV *
nodes_from(pTHX_ SV *graph, const char *method)
{
    dSP;
    AV *av = newAV();
    SV *r;
    ENTER;
    PUSHMARK(SP);
    XPUSHs(graph);
    PUTBACK;
    call_method(method, G_SCALAR);
    SPAGAIN;
    r = POPs;
    PUTBACK;
    if (list_in(r)) { SvREFCNT_dec_NN(av); av = (AV *)SvREFCNT_inc_simple_NN(SvRV(r)); }
    else av_push(av, newSVsv(r));
    LEAVE;
    return (AV *)sv_2mortal((SV *)av);
}

/* a graph as the wire has it: { nodes, start, returns } */
SV *
son_wire_graph(pTHX_ SV *graph)
{
    AV *start = nodes_from(aTHX_ graph, "start"), *returns = nodes_from(aTHX_ graph, "returns");
    AV *nodes = newAV(), *ends = newAV();
    HV *wire = newHV();
    SV *r = sv_2mortal(newRV_noinc((SV *)wire));
    list_t *l, *met, *order, *open, *todo;
    SSize_t i, j, reached, at = 0;

    PUT(wire, "nodes", newRV_noinc((SV *)nodes));
    PUT(wire, "returns", newRV_noinc((SV *)ends));
    Newxz(l, 4, list_t);
    SAVEDESTRUCTOR_X(free_lists, l);
    met = l, order = l + 1, open = l + 2, todo = l + 3;
    walk++;

    /* all that is reached by inputs, consumers, control and memory */
    meet(aTHX_ met, son_node_of(*av_fetch(start, 0, 0)));
    for (i = 0; i <= av_top_index(returns); i++) meet(aTHX_ met, son_node_of(*av_fetch(returns, i, 0)));
    for (i = 0; i < met->n; i++) {
        son_node *n = met->a[i];
        each_input(aTHX_ n, FALSE, met, meet);
        for (j = 0; j <= av_top_index(n->consumers); j++) {
            SV **c = av_fetch(n->consumers, j, 0);
            meet(aTHX_ met, c ? son_node_of(*c) : NULL);
        }
        meet(aTHX_ met, son_control_in(n));
        meet(aTHX_ met, n->mem_in);
    }
    /* a Phi's region, and what only control joins to one */
    reached = met->n;
    for (i = 0; i < met->n; i++) {
        son_node *n = met->a[i];
        meet(aTHX_ met, REGION_OF(n));
        meet(aTHX_ met, son_control_in(n));
        if (i >= reached)
            for (j = 0; j <= av_top_index(n->consumers); j++) {
                SV **c = av_fetch(n->consumers, j, 0);
                son_node *by = c ? son_node_of(*c) : NULL, *control = by ? son_control_in(by) : NULL;
                if (control && control->id == n->id) meet(aTHX_ met, by);
            }
    }
    for (i = 0; i < met->n; i++) visit(aTHX_ met->a[i], order, open, todo);

    /* a forwarded Phi is not written: what it stands for is */
    for (i = 0; i < order->n; i++)
        if (son_resolved(order->a[i]) == order->a[i]) order->a[i]->id->place = at++;
    for (i = 0; i < order->n; i++) {
        const son_node *to = son_resolved(order->a[i]);
        if (to != order->a[i]) order->a[i]->id->place = to->id->wire == walk ? to->id->place : -1;
    }

    for (i = 0; i < order->n; i++) {
        son_node *n = order->a[i], *control, *head;
        HV *entry, *fields;
        AV *in;
        SV *p;
        if (son_resolved(n) != n) continue;
        SAVETMPS;
        entry = newHV();
        in = newAV();
        av_push(nodes, newRV_noinc((SV *)entry));
        PUT(entry, "id", newSViv(n->id->place));
        PUT(entry, "op", newSVsv(son_op_name(aTHX_ n)));
        PUT(entry, "inputs", newRV_noinc((SV *)in));
        for (j = 0; j < son_ninputs(n); j++) {
            SV *sv = son_input_sv(n, j);
            AV *av = list_in(sv);
            SSize_t k;
            if (!av) av_push(in, need_place(aTHX_ sv, NULL));
            else for (k = 0; k <= av_top_index(av); k++) {
                SV **e = av_fetch(av, k, 0);
                av_push(in, need_place(aTHX_ e ? *e : NULL, NULL));
            }
        }
        fields = fields_of(aTHX_ n, NULL);
        if (son_isa(n, K_Access) && IS_TRUE(n->x[Access_place])) {
            if (!fields) fields = newHV();
            PUT(fields, "place", J_TRUE);
            if (IS_TRUE(n->x[Access_vivify])) PUT(fields, "vivify", J_TRUE);
            if (n->kind == K_LexicalAccess && IS_TRUE(n->x[LexicalAccess_fresh_each_pass])) PUT(fields, "fresh_each_pass", J_TRUE);
        }
        if (fields) PUT(entry, "fields", newRV_noinc((SV *)fields));
        if (n->x[Node_stamp]) PUT(entry, "stamp", newSVsv(son_type_name(aTHX_ son_stamp_type(aTHX_ n->x[Node_stamp]))));
        control = son_control_in(n);
        if (control && n->kind != K_Loop && (p = place_of(aTHX_ control, NULL))) PUT(entry, "control_in", newSVsv(p));
        if (n->mem_in) {
            PUT(entry, "mem_in", COPY(place_of(aTHX_ n->mem_in, NULL)));
            if (n->mem_operand) PUT(entry, "mem_operand", J_TRUE);
        }
        if (n->mem_out) PUT(entry, "mem_out", J_TRUE);
        head = n->kind == K_Region ? son_node_of(n->x[Region_head]) : NULL;
        if (head && (p = place_of(aTHX_ head, NULL))) PUT(entry, "head", newSVsv(p));
        FREETMPS;
    }
    PUT(wire, "start", need_place(aTHX_ *av_fetch(start, 0, 0), NULL));
    for (i = 0; i <= av_top_index(returns); i++) av_push(ends, need_place(aTHX_ *av_fetch(returns, i, 0), NULL));
    return r;
}

SV *
son_wire_fields(pTHX_ SV *node, SV *places)
{
    son_node *n = son_node_of(node);
    HV *h;
    if (!n || !SvROK(places) || SvTYPE(SvRV(places)) != SVt_PVHV) croak("_extract_fields: a node and a hash of places");
    h = fields_of(aTHX_ n, (HV *)SvRV(places));
    return h ? sv_2mortal(newRV_noinc((SV *)h)) : &PL_sv_undef;
}

/* a copy, with each JSON::PP boolean made perl's own */
SV *
son_perl_booleans(pTHX_ SV *d)
{
    SV *of = d && SvROK(d) ? SvRV(d) : NULL;
    if (!of) return COPY(d);
    if (SvOBJECT(of)) {
        HEK *class = HvNAME_HEK(SvSTASH(of));
        return class && strEQ(HEK_KEY(class), "JSON::PP::Boolean") ? newSVsv(SvTRUE(of) ? &PL_sv_yes : &PL_sv_no) : newSVsv(d);
    }
    if (SvTYPE(of) == SVt_PVAV) {
        AV *to = newAV();
        SSize_t i;
        for (i = 0; i <= av_top_index((AV *)of); i++) {
            SV **e = av_fetch((AV *)of, i, 0);
            av_push(to, son_perl_booleans(aTHX_ e ? *e : NULL));
        }
        return newRV_noinc((SV *)to);
    }
    if (SvTYPE(of) == SVt_PVHV) {
        HV *to = newHV();
        HE *he;
        hv_iterinit((HV *)of);
        while ((he = hv_iternext((HV *)of))) (void)hv_store_ent(to, hv_iterkeysv(he), son_perl_booleans(aTHX_ HeVAL(he)), HeHASH(he));
        return newRV_noinc((SV *)to);
    }
    return newSVsv(d);
}

void
son_wire_boot(pTHX)
{
    stash_keys  = gv_fetchpvs("SoN::Serialize::JSON::STASH_KEYS", GV_ADD, SVt_PVHV);
    arg_read_at = gv_fetchpvs("SoN::FromOptree::ARG_READ_AT", GV_ADD, SVt_PVHV);
    json_true   = gv_fetchpvs("JSON::PP::true", GV_ADD, SVt_PV);
    json_false  = gv_fetchpvs("JSON::PP::false", GV_ADD, SVt_PV);
}
