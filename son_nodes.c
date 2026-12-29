/* ABOUTME: SoN::IR::Node and its classes in C: how one is made, read, changed and named by its
 * ABOUTME: content. The Perl classes say what each is for; son_node.h has their fields. */
#include "son.h"

enum { REQ, DEF, OWN };                                  /* how `new` takes a field */
enum { UNDEF, ZERO, NO, LIST, TEXT };                    /* what it is when not given */
#define S(text) TEXT, text

typedef struct { const char *name; char how, dflt; const char *text; } field_t;

#define FIELD(N, f, ...) FIELD_(#f, __VA_ARGS__, NULL)
#define FIELD_(name, how, dflt, text, ...) { name, how, dflt, text },
#define FIELDS(N, P, OP, FS, H) static const field_t N##_fields[] = { FS(FIELD, N) { NULL, 0, 0, NULL } };
SON_CLASSES(FIELDS)

#define CLASS(N, P, OP, FS, H) { #N, OP, K_##P, H, P##_slots, N##_slots, N##_fields },
static const struct {
    const char *name, *op_str;
    son_kind parent;
    int how, first, slots;                               /* its own fields' slots: first..slots */
    const field_t *fields;
} classes[] = { SON_CLASSES(CLASS) };
#undef CLASS

static HV  *stashes[SON_NCLASSES];
static SV  *op_names[SON_NCLASSES];
static HV  *ids;                                         /* text -> its son_id */
static HV  *kinds;                                       /* class name -> its kind */
static SV  *zero;
static UV   counters[SON_NCLASSES];                      /* AnonSub, CellWrite...: one a node made */
static GV  *shared_slots, *pad_symbol, *shared_symbol;
static const MGVTBL node_vtbl = { 0 };

/* --- classes --- */

const char *son_kind_name(son_kind k) { return classes[k].name; }
int         son_kind_how(son_kind k)  { return classes[k].how; }

bool
son_kind_isa(son_kind k, son_kind parent)
{
    while (k != parent) {
        if (k == K_Node) return FALSE;
        k = classes[k].parent;
    }
    return TRUE;
}

int
son_kind_of(pTHX_ SV *op)
{
    HE *he = SvOK(op) ? hv_fetch_ent(kinds, op, 0, 0) : NULL;
    return he ? (int)SvIVX(HeVAL(he)) : -1;
}

static SV *
class_name(pTHX_ son_kind k)
{
    return sv_2mortal(newSVpvf(k == K_Node || k == K_Value ? "SoN::IR::%s" : "SoN::IR::Node::%s", classes[k].name));
}

/* --- ids --- */

son_id *
son_id_of(pTHX_ SV *name)
{
    HE *he = hv_fetch_ent(ids, name, 1, 0);
    SV *at = HeVAL(he);
    son_id *id;
    STRLEN len, i;
    const char *s;
    if (SvIOK(at)) return INT2PTR(son_id *, SvIVX(at));
    Newxz(id, 1, son_id);
    id->sv   = newSVhek(HeKEY_hek(he));
    id->hash = HeHASH(he);
    SvREADONLY_on(id->sv);
    /* =~ /#\d+$/ and no | */
    s = SvPV(id->sv, len);
    for (i = len; i && isDIGIT(s[i - 1]); i--) ;
    id->a_call = i < len && i && s[i - 1] == '#' && !memchr(s, '|', len);
    sv_setiv(at, PTR2IV(id));
    return id;
}

/* --- handles --- */

son_node *
son_node_of(SV *sv)
{
    const MAGIC *mg;
    if (!sv || !SvROK(sv) || SvTYPE(SvRV(sv)) != SVt_PVMG) return NULL;
    for (mg = SvMAGIC(SvRV(sv)); mg; mg = mg->mg_moremagic)
        if (mg->mg_virtual == &node_vtbl) return (son_node *)mg->mg_ptr;
    return NULL;
}

static son_node *
node_arg(pTHX_ SV *sv)
{
    son_node *n = son_node_of(sv);
    if (!n && !SvOK(sv)) croak("Can't call method \"id\" on an undefined value");
    if (!n) croak("not a node: %" SVf, SVfARG(sv));
    return n;
}

SV *
son_node_handle(pTHX_ son_node *n)
{
    if (!n) return newSV(0);
    if (!n->body) {
        /* (its own number inside: a test compares what two references hold) */
        n->body = newSVuv(PTR2UV(n));
        SvUPGRADE(n->body, SVt_PVMG);
        sv_magicext(n->body, NULL, PERL_MAGIC_ext, &node_vtbl, (const char *)n, 0);
        /* (sv_bless refuses a class's stash) */
        SvOBJECT_on(n->body);
        SvSTASH_set(n->body, (HV *)SvREFCNT_inc_simple_NN((SV *)stashes[n->kind]));
    }
    return newRV_inc(n->body);
}

SV *
son_node_sv(pTHX_ son_node *n)
{
    return sv_2mortal(son_node_handle(aTHX_ n));
}

/* --- what a node answers --- */

SV *
son_op_name(pTHX_ const son_node *n)
{
    if (!classes[n->kind].how) croak("%" SVf " must implement operation()", SVfARG(class_name(aTHX_ n->kind)));
    return op_names[n->kind];
}

SV *
son_input_sv(const son_node *n, SSize_t i)
{
    return i < son_ninputs(n) ? AvARRAY(n->inputs)[i] : NULL;
}

son_node *
son_input(const son_node *n, SSize_t i)
{
    return son_node_of(son_input_sv(n, i));
}

son_node *
son_control_in(const son_node *n)
{
    return n->kind == K_If || n->kind == K_Loop ? son_input(n, 0) : n->control_in;
}

son_node *
son_resolved(son_node *n)
{
    son_node *to;
    while (n->kind == K_Phi && (to = son_node_of(n->x[Phi_forward]))) n = to;
    return n;
}

void
son_add_consumer(pTHX_ son_node *n, son_node *by)
{
    av_push(n->consumers, son_node_handle(aTHX_ by));
}

void
son_remove_consumer(pTHX_ son_node *n, const son_node *by)
{
    SV **a = AvARRAY(n->consumers);
    const SSize_t top = AvFILLp(n->consumers);
    SSize_t i, to = 0;
    for (i = 0; i <= top; i++) {
        const son_node *c = son_node_of(a[i]);
        if (c && c->id == by->id) SvREFCNT_dec(a[i]);
        else a[to++] = a[i];
    }
    for (i = to; i <= top; i++) a[i] = NULL;
    AvFILLp(n->consumers) = to - 1;
}

/* a new edge, or none, at input i */
static void
set_input(pTHX_ son_node *n, SSize_t i, SV *to)
{
    son_node *old = son_input(n, i), *now = SvOK(to) ? node_arg(aTHX_ to) : NULL;
    SV *sv = newSVsv(to);
    if (old) son_remove_consumer(aTHX_ old, n);
    if (!n->inputs) n->inputs = newAV();
    if (!av_store(n->inputs, i, sv)) SvREFCNT_dec(sv);
    if (now) son_add_consumer(aTHX_ now, n);
}

static void
set_field(pTHX_ son_node *n, int slot, SV *v)
{
    SV *old = n->x[slot];
    n->x[slot] = v && SvOK(v) ? newSVsv(v) : NULL;
    SvREFCNT_dec(old);
}

static bool
is_true(pTHX_ const son_node *n, int slot)
{
    return n->x[slot] && SvTRUE(n->x[slot]);
}

bool
son_is_integer(pTHX_ const son_node *n)
{
    const SV *sv = son_kind_isa(n->kind, K_BinOp) ? n->x[BinOp_integer] : n->kind == K_Negate ? n->x[Negate_integer]
        : n->kind == K_Complement ? n->x[Complement_integer] : NULL;
    return sv && SvTRUE_nomg_NN((SV *)sv);
}

/* --- the content hash: join('|', operation, what else tells it apart, its inputs) --- */

static void
part(pTHX_ SV *h, const char *text)
{
    sv_catpvs(h, "|");
    sv_catpv(h, text);
}

static void
part_sv(pTHX_ SV *h, const char *text, SV *sv)
{
    part(aTHX_ h, text);
    if (sv) sv_catsv(h, sv);
}

static void
part_list(pTHX_ SV *h, const char *text, SV *list)
{
    SSize_t i;
    AV *av;
    part(aTHX_ h, text);
    if (!list || !SvROK(list) || SvTYPE(SvRV(list)) != SVt_PVAV) return;
    av = (AV *)SvRV(list);
    for (i = 0; i <= AvFILLp(av); i++) {
        if (i) sv_catpvs(h, ",");
        if (AvARRAY(av)[i]) sv_catsv(h, AvARRAY(av)[i]);
    }
}

static void
cat_id(pTHX_ SV *h, SV *sv)
{
    const son_node *n = son_node_of(sv);
    if (n) sv_catsv(h, n->id->sv);
    else if (!sv || !SvOK(sv)) sv_catpvs(h, "undef");
    else croak("an input that is not a node: %" SVf, SVfARG(sv));
}

static void
part_inputs(pTHX_ SV *h, const son_node *n)
{
    SSize_t i, j;
    for (i = 0; i < son_ninputs(n); i++) {
        SV *in = AvARRAY(n->inputs)[i];
        sv_catpvs(h, "|");
        if (in && SvROK(in) && SvTYPE(SvRV(in)) == SVt_PVAV) {
            AV *av = (AV *)SvRV(in);
            sv_catpvs(h, "[");
            for (j = 0; j <= AvFILLp(av); j++) {
                if (j) sv_catpvs(h, ",");
                cat_id(aTHX_ h, AvARRAY(av)[j]);
            }
            sv_catpvs(h, "]");
        }
        else cat_id(aTHX_ h, in);
    }
    if (n->mem_operand) part_sv(aTHX_ h, "", n->mem_in->id->sv);
    if (son_isa(n, K_Access) && is_true(aTHX_ n, Access_place))
        part(aTHX_ h, is_true(aTHX_ n, Access_vivify) ? "place+vivify" : "place");
}

/* a match in list context: its captures, not its truth */
static bool
gives_list(pTHX_ son_node *n)
{
    return n->x[Node_stamp] && strEQ(SvPV_nolen(son_type_name(aTHX_ son_type_plain(son_stamp_type(aTHX_ n->x[Node_stamp])))), "List");
}

SV *
son_content_hash(pTHX_ son_node *n)
{
    SV *h, **x = n->x;
    if (n->kind == K_VarDecl || n->kind == K_ListAssign) return n->id->sv;
    h = sv_2mortal(newSVsv(son_op_name(aTHX_ n)));
#define ALWAYS(f, text)  part_sv(aTHX_ h, text, x[f])
#define IF_DEF(f, text)  if (x[f]) ALWAYS(f, text)
#define IF_TRUE(f, text) if (is_true(aTHX_ n, f)) part(aTHX_ h, text)
    switch (n->kind) {
    case K_Constant:
        ALWAYS(Constant_const_type, "const_type=");
        if (x[Constant_value]) ALWAYS(Constant_value, "value=");
        else part(aTHX_ h, "value=undef");
        IF_DEF(Constant_flags, "flags=");
        /* (equal strings, kept two ways: `use bytes` tells them apart) */
        if (x[Constant_value] && SvUTF8(x[Constant_value]) && SvPOK(x[Constant_value])
            && !is_utf8_invariant_string((const U8 *)SvPVX_const(x[Constant_value]), SvCUR(x[Constant_value])))
            part(aTHX_ h, "utf8");
        return h;
    case K_Parameter:
        ALWAYS(Parameter_index, "index=");
        if (!x[Parameter_default_when]) return h;
        ALWAYS(Parameter_default_when, "default_when=");
        break;
    case K_AnonSub:     ALWAYS(AnonSub_anon_id, "anon_id="); break;
    case K_CellWrite:   ALWAYS(CellWrite_write_id, "write_id="); break;
    case K_EntryWrite:  ALWAYS(EntryWrite_write_id, "write_id="); break;
    case K_MakeCell:    ALWAYS(MakeCell_cell_id, "cell_id="); break;
    case K_LocalAlias:  ALWAYS(LocalAlias_alias_id, "alias_id="); ALWAYS(LocalAlias_name, "name="); break;
    case K_Delete:      ALWAYS(Delete_delete_id, "delete_id="); IF_DEF(Delete_kind, "kind="); break;
    case K_ScopeDrop:   ALWAYS(ScopeDrop_drop_id, "drop_id="); break;
    case K_ElemRestore: ALWAYS(ElemRestore_restore_id, "restore_id="); IF_DEF(ElemRestore_kind, "kind="); break;
    case K_BitAnd:      IF_DEF(BitAnd_flavor, "flavor="); break;
    case K_BitOr:       IF_DEF(BitOr_flavor, "flavor="); break;
    case K_BitXor:      IF_DEF(BitXor_flavor, "flavor="); break;
    case K_Complement:  IF_DEF(Complement_flavor, "flavor="); break;
    case K_Exists:      IF_DEF(Exists_kind, "kind="); break;
    case K_Subscript:   IF_DEF(Subscript_kind, "kind="); break;
    case K_CellParam:   ALWAYS(CellParam_index, "index="); IF_DEF(CellParam_name, "name="); break;
    case K_Chomp:       ALWAYS(Chomp_kind, "kind="); break;
    case K_ChompValue:  ALWAYS(ChompValue_kind, "kind="); break;
    case K_Coerce:      ALWAYS(Coerce_from_repr, "from="); ALWAYS(Coerce_to_repr, "to="); break;
    case K_CompoundAssign: ALWAYS(CompoundAssign_op, "op="); break;
    case K_Count:       IF_TRUE(Count_presence_test, "presence_test"); break;
    case K_EntryDef:    ALWAYS(EntryDef_package, "package="); ALWAYS(EntryDef_sigil, "sigil="); ALWAYS(EntryDef_symbol, "symbol="); break;
    case K_EnvRead:     ALWAYS(EnvRead_key, "key="); break;
    case K_FieldAccess: ALWAYS(FieldAccess_field_index, "field_index="); ALWAYS(FieldAccess_field_stash, "field_stash="); break;
    case K_FieldInit:   ALWAYS(FieldInit_field_index, "field_index="); ALWAYS(FieldInit_field_stash, "field_stash="); break;
    case K_LexicalAccess:
        ALWAYS(LexicalAccess_sigil, "sigil=");
        ALWAYS(LexicalAccess_symbol, "symbol=");
        IF_TRUE(LexicalAccess_shared, "shared");
        IF_TRUE(LexicalAccess_fresh_each_pass, "fresh");
        break;
    case K_ListAppend:  ALWAYS(ListAppend_collector, "collector="); break;
    case K_Lvalue:      ALWAYS(Lvalue_kind, "kind="); ALWAYS(Lvalue_site, "site="); break;
    case K_NewObject:   ALWAYS(NewObject_class_name, "class_name="); break;
    case K_Phi: {
        const son_node *r = node_arg(aTHX_ x[Phi_region] ? x[Phi_region] : &PL_sv_undef);
        part_sv(aTHX_ h, "region=", r->id->sv);
        IF_TRUE(Phi_memory, "memory");
        break;
    }
    case K_PostfixDeref:
        ALWAYS(PostfixDeref_sigil, "sigil=");
        IF_TRUE(PostfixDeref_copy, "copy");
        IF_TRUE(PostfixDeref_place, "place");
        IF_TRUE(PostfixDeref_soft, "soft");
        if (x[PostfixDeref_line]) {
            part(aTHX_ h, "site");
            ALWAYS(PostfixDeref_eval_id, "");
            ALWAYS(PostfixDeref_file, "");
            ALWAYS(PostfixDeref_line, "");
            part(aTHX_ h, is_true(aTHX_ n, PostfixDeref_strict) ? "strict" : "");
            ALWAYS(PostfixDeref_package, "");
        }
        break;
    case K_Print:       ALWAYS(Print_has_filehandle, "fh="); break;
    case K_Proj:        ALWAYS(Proj_index, "index="); break;
    case K_ReadOnly:    ALWAYS(ReadOnly_if_false, "if_false="); break;
    case K_Ref:
        IF_TRUE(Ref_each, "each");
        IF_TRUE(Ref_fresh_each_pass, "fresh");
        if (x[Ref_lvalue]) {
            part(aTHX_ h, "lvalue");
            ALWAYS(Ref_lvalue, "");
        }
        IF_TRUE(Ref_anon, "anon");
        if (x[Ref_line]) {
            part(aTHX_ h, "site");
            ALWAYS(Ref_file, "");
            ALWAYS(Ref_line, "");
        }
        break;
    case K_RegexMatch:
        ALWAYS(Regex_pattern, "pattern=");
        ALWAYS(Regex_flags, "flags=");
        if (gives_list(aTHX_ n)) part(aTHX_ h, "list");
        if (is_true(aTHX_ n, Regex_code_bodies)) part_list(aTHX_ h, "code=", x[Regex_code_bodies]);
        break;
    case K_RegexCapture: ALWAYS(RegexCapture_n, "n="); break;
    case K_RegexSubst:
        ALWAYS(Regex_pattern, "pattern=");
        ALWAYS(RegexSubst_replacement, "replacement=");
        ALWAYS(Regex_flags, "flags=");
        ALWAYS(RegexSubst_pattern_is_input, "pat_in=");
        IF_DEF(RegexSubst_replacement_body, "body=");
        break;
    case K_SubDefined:
        ALWAYS(SubDefined_name, "name=");
        part(aTHX_ h, is_true(aTHX_ n, SubDefined_answer) ? "answer=1" : "answer=0");
        part_list(aTHX_ h, "unless=", x[SubDefined_unless]);
        break;
    case K_Transliterate:
        ALWAYS(Transliterate_from, "from=");
        ALWAYS(Transliterate_to, "to=");
        ALWAYS(Transliterate_flags, "flags=");
        break;
    case K_Call:
        ALWAYS(Call_dispatch_kind, "dispatch_kind=");
        ALWAYS(Call_name, "name=");
        IF_DEF(Call_class_name, "class_name=");
        IF_DEF(Call_sort_cmp_body, "sort_cmp_body=");
        IF_DEF(Call_sort_package, "sort_package=");
        IF_TRUE(Call_paren_form, "paren_form=1");
        IF_TRUE(Call_shares_args, "shares_args=1");
        IF_TRUE(Call_string_eval, "string_eval=1");
        IF_TRUE(Call_external, "external=1");
        IF_TRUE(Call_xs, "xs=1");
        break;
    default: break;
    }
    part_inputs(aTHX_ h, n);
    /* and what is told after the inputs */
    if (son_is_integer(aTHX_ n)) part(aTHX_ h, "integer");
    switch (n->kind) {
#define SITE(N) if (x[N##_line]) { part(aTHX_ h, "site"); ALWAYS(N##_eval_id, ""); ALWAYS(N##_file, ""); ALWAYS(N##_line, ""); } break
    case K_Divide: SITE(Divide);
    case K_Modulo: SITE(Modulo);
#undef SITE
    case K_Assign: IF_TRUE(Assign_local, "local"); IF_TRUE(Assign_record, "record"); break;
    case K_Match:
        ALWAYS(Match_flags, "flags=");
        if (gives_list(aTHX_ n)) part(aTHX_ h, "list");
        if (is_true(aTHX_ n, Match_code_bodies)) part_list(aTHX_ h, "code=", x[Match_code_bodies]);
        break;
    case K_Slice:
        ALWAYS(Slice_index_count, "");
        ALWAYS(Slice_kind, "");
        part(aTHX_ h, is_true(aTHX_ n, Slice_vivify) ? "viv" : "");
        break;
    default: break;
    }
#undef ALWAYS
#undef IF_DEF
#undef IF_TRUE
    return h;
}

/* --- how one is made --- */

SV *
son_arg(const son_args *a, const char *name)
{
    int i;
    for (i = a->n; i--; )
        if (strEQ(SvPVX_const(a->k[i]), name)) return a->v[i];
    return NULL;
}

void
son_arg_set(son_args *a, SV *name, SV *v)
{
    if (a->n >= SON_MAX_ARGS) croak("too many arguments to make a node");
    a->k[a->n]   = name;
    a->v[a->n++] = v;
}

void
son_arg_drop(son_args *a, const char *name)
{
    int i, to = 0;
    for (i = 0; i < a->n; i++)
        if (strNE(SvPVX_const(a->k[i]), name)) {
            a->k[to]   = a->k[i];
            a->v[to++] = a->v[i];
        }
    a->n = to;
}

/* the slot its class draws a number of its own for, or -1 */
static int
counted_slot(son_kind k)
{
    switch (k) {
    case K_AnonSub:     return AnonSub_anon_id;
    case K_CellWrite:   return CellWrite_write_id;
    case K_Delete:      return Delete_delete_id;
    case K_ElemRestore: return ElemRestore_restore_id;
    case K_ScopeDrop:   return ScopeDrop_drop_id;
    case K_EntryWrite:  return EntryWrite_write_id;
    case K_LocalAlias:  return LocalAlias_alias_id;
    case K_MakeCell:    return MakeCell_cell_id;
    default:            return -1;
    }
}

void
son_node_renumber(pTHX_ son_node *n)
{
    const int slot = counted_slot(n->kind);
    if (slot < 0) return;
    SvREFCNT_dec(n->x[slot]);
    n->x[slot] = newSVuv(counters[n->kind]++);
}

static SV *
default_of(pTHX_ const field_t *f)
{
    switch (f->dflt) {
    case ZERO: return SvREFCNT_inc_simple_NN(zero);
    case NO:   return &PL_sv_no;
    case LIST: return newRV_noinc((SV *)newAV());
    case TEXT: return newSVpv(f->text, 0);
    default:   return NULL;
    }
}

static SV *
var_of(pTHX_ GV *gv, SV *key)
{
    HE *he = GvHV(gv) && HvUSEDKEYS(GvHV(gv)) ? hv_fetch_ent(GvHV(gv), key, 0, 0) : NULL;
    return he && SvOK(HeVAL(he)) ? HeVAL(he) : NULL;
}

/* A lexical is its slot's variable: shared, and named, as the sub's tables say. */
static void
lexical(pTHX_ son_node *n)
{
    SV **x = n->x, *targ = x[LexicalAccess_targ], *sigil = x[LexicalAccess_sigil], *slots = GvSV(shared_slots), *to;
    HE *he;
    if (targ && !is_true(aTHX_ n, LexicalAccess_shared) && slots && SvROK(slots)
        && (he = hv_fetch_ent((HV *)SvRV(slots), targ, 0, 0)) && SvTRUE(HeVAL(he)))
        set_field(aTHX_ n, LexicalAccess_shared, sv_2mortal(newSViv(1)));
    if (targ && sigil && (to = var_of(aTHX_ pad_symbol, targ))) set_field(aTHX_ n, LexicalAccess_symbol, to);
    if (targ && sigil && is_true(aTHX_ n, LexicalAccess_shared) && strEQ(SvPV_nolen(sigil), "$") && (to = var_of(aTHX_ shared_symbol, targ)))
        set_field(aTHX_ n, LexicalAccess_symbol, to);
    if (!x[LexicalAccess_sigil] || !SvCUR(sv_2mortal(newSVpvf("%" SVf, SVfARG(x[LexicalAccess_sigil])))))
        croak("LexicalAccess: a sigil is required ($_ and @_ are different variables, and this node is hash-consed by content)\n");
    if (!x[LexicalAccess_symbol] || !SvCUR(sv_2mortal(newSVpvf("%" SVf, SVfARG(x[LexicalAccess_symbol])))))
        croak("LexicalAccess: a symbol is required\n");
}

void
son_node_free(pTHX_ son_node *n)
{
    int i;
    for (i = 0; i < classes[n->kind].slots; i++) SvREFCNT_dec(n->x[i]);
    SvREFCNT_dec(n->inputs);
    SvREFCNT_dec(n->consumers);
    Safefree(n);
}

static void
input_field(pTHX_ son_node *n, int slot, SSize_t i)
{
    if (!n->x[slot]) set_field(aTHX_ n, slot, son_input_sv(n, i));
}

/* (one that dies on its way is not freed: the program is about to end) */
son_node *
son_node_new(pTHX_ son_kind k, son_id *id, const son_args *a)
{
    son_node *n;
    SV *unknown = NULL;
    bool has_inputs = FALSE;
    bool given[SON_MAX_SLOTS] = { FALSE };
    son_kind c, chain[8];
    int i, depth = 0;

    Newxc(n, sizeof(son_node) + classes[k].slots * sizeof(SV *), char, son_node);
    Zero((char *)n, sizeof(son_node) + classes[k].slots * sizeof(SV *), char);
    n->kind = k;
    n->id   = id;
    for (c = k; ; c = classes[c].parent) {
        chain[depth++] = c;
        if (c == K_Node) break;
    }
    for (i = 0; i < a->n; i++) {
        const char *name = SvPV_nolen(a->k[i]);
        SV *v = a->v[i];
        int d;
        if (strEQ(name, "id")) continue;
        if (strEQ(name, "inputs")) {
            has_inputs = TRUE;
            SvREFCNT_dec(n->inputs);
            n->inputs = NULL;
            if (!SvOK(v)) continue;
            if (!SvROK(v) || SvTYPE(SvRV(v)) != SVt_PVAV) croak("a node's inputs are a list");
            n->inputs = (AV *)SvREFCNT_inc_simple_NN(SvRV(v));
            continue;
        }
        if (strEQ(name, "mem")) {
            n->mem_in = SvOK(v) ? node_arg(aTHX_ v) : NULL;
            continue;
        }
        for (d = 0; d < depth; d++) {
            const field_t *f;
            const int first = chain[d] == K_Node ? 0 : classes[chain[d]].first;
            for (f = classes[chain[d]].fields; f->name; f++)
                if (f->how != OWN && strEQ(f->name, name)) break;
            if (!f->name) continue;
            set_field(aTHX_ n, first + (int)(f - classes[chain[d]].fields), v);
            given[first + (int)(f - classes[chain[d]].fields)] = TRUE;
            break;
        }
        if (d == depth) {
            if (unknown) sv_catpvs(unknown, ", ");
            else unknown = sv_2mortal(newSVpvs(""));
            sv_catsv(unknown, a->k[i]);
        }
    }
    if (!has_inputs) n->inputs = newAV();
    n->consumers = newAV();
    while (depth--) {
        const field_t *f = classes[chain[depth]].fields;
        int slot = chain[depth] == K_Node ? 0 : classes[chain[depth]].first;
        for (; f->name; f++, slot++) {
            if (given[slot]) continue;
            if (f->how == REQ)
                croak("Required parameter '%s' is missing for \"%" SVf "\" constructor", f->name, SVfARG(class_name(aTHX_ chain[depth])));
            n->x[slot] = default_of(aTHX_ f);
        }
    }
    n->mem_operand = n->mem_in != NULL;
    if (son_kind_isa(k, K_Value) && !n->x[Node_stamp])
        croak("%" SVf ": a Value node must carry a stamp (use 'Unknown' when the type is genuinely not known)\n", SVfARG(class_name(aTHX_ k)));
    if (son_kind_isa(k, K_BinOp)) {
        input_field(aTHX_ n, BinOp_left, 0);
        input_field(aTHX_ n, BinOp_right, 1);
    }
    else if (son_kind_isa(k, K_UnaryOp)) input_field(aTHX_ n, UnaryOp_operand, 0);
    else if (k == K_LexicalAccess) lexical(aTHX_ n);
    son_node_renumber(aTHX_ n);
    if (unknown) croak("Unrecognized parameters for \"%" SVf "\" constructor: %" SVf, SVfARG(class_name(aTHX_ k)), SVfARG(unknown));
    return n;
}

/* --- as perl calls them --- */

XS(xs_new)
{
    dXSARGS;
    dXSI32;
    SV *k[SON_MAX_ARGS], *v[SON_MAX_ARGS], *id;
    son_args a = { k, v, 0 };
    int i;
    for (i = 1; i < items; i += 2) {
        (void)SvPV_nolen(ST(i));
        son_arg_set(&a, ST(i), i + 1 < items ? ST(i + 1) : &PL_sv_undef);
    }
    if (!(id = son_arg(&a, "id")))
        croak("Required parameter 'id' is missing for \"%" SVf "\" constructor", SVfARG(class_name(aTHX_ K_Node)));
    ST(0) = son_node_sv(aTHX_ son_node_new(aTHX_ (son_kind)ix, son_id_of(aTHX_ id), &a));
    XSRETURN(1);
}

#define NODE_ARG(min, max) \
    son_node *n; \
    if (items < (min) || items > (max)) croak_xs_usage(cv, "node, ..."); \
    n = node_arg(aTHX_ ST(0))

/* a field's reader: which, its class and slot */
XS(xs_field)
{
    dXSARGS;
    dXSI32;
    NODE_ARG(1, 1);
    if (!son_kind_isa(n->kind, (son_kind)(ix >> 8))) croak("a %s has no such field", classes[n->kind].name);
    ST(0) = n->x[ix & 0xff] ? sv_mortalcopy(n->x[ix & 0xff]) : &PL_sv_undef;
    XSRETURN(1);
}

/* a field's setter: the same, and what is kept of the value */
enum { KEEP = 0, AS_BOOL = 1 << 16, OR_ZERO = 2 << 16 };

XS(xs_set_field)
{
    dXSARGS;
    dXSI32;
    const int slot = ix & 0xff;
    NODE_ARG(2, 2);
    if (!son_kind_isa(n->kind, (son_kind)(ix >> 8 & 0xff))) croak("a %s has no such field", classes[n->kind].name);
    if (ix & AS_BOOL)                               set_field(aTHX_ n, slot, SvTRUE(ST(1)) ? sv_2mortal(newSViv(1)) : zero);
    else if ((ix & OR_ZERO) && !SvTRUE(ST(1)))      set_field(aTHX_ n, slot, zero);
    else                                            set_field(aTHX_ n, slot, ST(1));
    XSRETURN_EMPTY;
}

/* several fields in a row, from a slot on */
XS(xs_set_fields)
{
    dXSARGS;
    dXSI32;
    const int slot = ix & 0xff, count = ix >> 16;
    int i;
    NODE_ARG(count == 3 ? 3 : count + 1, count + 1);
    if (!son_kind_isa(n->kind, (son_kind)(ix >> 8 & 0xff))) croak("a %s has no such field", classes[n->kind].name);
    for (i = 0; i < count; i++) set_field(aTHX_ n, slot + i, i + 1 < items ? ST(i + 1) : NULL);
    XSRETURN_EMPTY;
}

/* input ix */
XS(xs_input)
{
    dXSARGS;
    dXSI32;
    SV *in;
    NODE_ARG(1, 1);
    in = son_input_sv(n, ix);
    ST(0) = in ? sv_mortalcopy(in) : &PL_sv_undef;
    XSRETURN(1);
}

/* input ix becomes another: set_backedge, set_backedge_ctrl */
XS(xs_set_input)
{
    dXSARGS;
    dXSI32;
    NODE_ARG(2, 2);
    set_input(aTHX_ n, ix, ST(1));
    XSRETURN_EMPTY;
}

/* If and Loop: the region they head hears of it */
XS(xs_set_region)
{
    dXSARGS;
    son_node *r;
    NODE_ARG(2, 2);
    set_field(aTHX_ n, n->kind == K_If ? (int)If_region : (int)Loop_region, ST(1));
    if ((r = son_node_of(ST(1))) && r->kind == K_Region) set_field(aTHX_ r, Region_head, ST(0));
    XSRETURN_EMPTY;
}

enum { ASK_ID, ASK_INPUTS, ASK_CONSUMERS, ASK_OPERATION, ASK_CLASS, ASK_CONTROL_IN, ASK_MEM_IN, ASK_MEM_OPERAND, ASK_MEM_OUT,
       ASK_V2_ONLY, ASK_RESOLVED, ASK_V1_INPUTS, ASK_TOUCHES_MEMORY, ASK_CONTENT_HASH, ASK_OP_STR, ASK_ITEMS, ASK_METACLASS };

SV *
son_metaclass(pTHX_ const son_node *n)
{
    static const char *special[][3] = { { "$", "$", "PROCESS_ID" }, { "$", "<", "REAL_USER_ID" }, { "$", "!", "OS_ERROR" },
        { "$", "/", "INPUT_RECORD_SEPARATOR" }, { "%", "SIG", "SIG" }, { "%", "ENV", "ENV" }, { "%", "INC", "INC" } };
#define TEXT_OF(f) (n->x[f] ? SvPV_nolen(n->x[f]) : "")
    const char *sigil = TEXT_OF(EntryDef_sigil), *symbol = TEXT_OF(EntryDef_symbol);
    size_t i;
    if (strEQ(TEXT_OF(EntryDef_package), "main"))
        for (i = 0; i < C_ARRAY_LENGTH(special); i++)
            if (strEQ(sigil, special[i][0]) && strEQ(symbol, special[i][1])) return newSVpvn_flags(special[i][2], strlen(special[i][2]), SVs_TEMP);
    return strEQ(sigil, "$") ? newSVpvs_flags("Scalar", SVs_TEMP) : strEQ(sigil, "@") ? newSVpvs_flags("Array", SVs_TEMP)
        : strEQ(sigil, "%") ? newSVpvs_flags("Hash", SVs_TEMP) : &PL_sv_undef;
#undef TEXT_OF
}

XS(xs_ask)
{
    dXSARGS;
    dXSI32;
    SV *r = &PL_sv_undef;
    NODE_ARG(1, 1);
    switch (ix) {
    case ASK_ID:            r = sv_mortalcopy(n->id->sv); break;
    case ASK_INPUTS:        if (n->inputs) r = sv_2mortal(newRV_inc((SV *)n->inputs)); break;
    case ASK_CONSUMERS:     r = sv_2mortal(newRV_inc((SV *)n->consumers)); break;
    case ASK_OPERATION:     r = sv_mortalcopy(son_op_name(aTHX_ n)); break;
    case ASK_CLASS:         r = sv_mortalcopy(n->x[Node_compat_class] ? n->x[Node_compat_class] : son_op_name(aTHX_ n)); break;
    case ASK_CONTROL_IN:
        if (n->kind != K_If && n->kind != K_Loop) r = son_node_sv(aTHX_ n->control_in);
        else if (son_input_sv(n, 0))              r = sv_mortalcopy(son_input_sv(n, 0));
        break;
    case ASK_MEM_IN:        r = son_node_sv(aTHX_ n->mem_in); break;
    case ASK_MEM_OPERAND:   r = sv_2mortal(newSViv(n->mem_operand)); break;
    case ASK_MEM_OUT:       r = sv_2mortal(newSViv(n->mem_out)); break;
    case ASK_V2_ONLY:       r = sv_2mortal(newSViv(n->v2_only)); break;
    case ASK_RESOLVED:      r = son_node_sv(aTHX_ son_resolved(n)); break;
    case ASK_CONTENT_HASH:  r = sv_mortalcopy(son_content_hash(aTHX_ n)); break;
    case ASK_TOUCHES_MEMORY:
        (void)son_op_name(aTHX_ n);
        r = sv_2mortal(newSViv(classes[n->kind].how & MEM ? 1 : 0));
        break;
    case ASK_V1_INPUTS: {
        AV *av = newAV();
        SSize_t i;
        r = sv_2mortal(newRV_noinc((SV *)av));
        for (i = 0; i < son_ninputs(n); i++) av_push(av, son_input_sv(n, i) ? newSVsv(son_input_sv(n, i)) : newSV(0));
        if (n->mem_operand) av_push(av, son_node_handle(aTHX_ n->mem_in));
        break;
    }
    case ASK_OP_STR: {
        const char *s = classes[n->kind].op_str;
        if (!s || !*s) croak("Subclass must implement op_str()");
        r = newSVpvn_flags(s, strlen(s), SVs_TEMP);
        break;
    }
    case ASK_ITEMS: {
        SV *in = son_input_sv(n, 0);
        r = in && SvROK(in) && SvTYPE(SvRV(in)) == SVt_PVAV ? sv_mortalcopy(in) : sv_2mortal(newRV_noinc((SV *)newAV()));
        break;
    }
    case ASK_METACLASS:     r = son_metaclass(aTHX_ n); break;
    }
    ST(0) = r;
    XSRETURN(1);
}

enum { DO_ADD_CONSUMER, DO_REMOVE_CONSUMER, DO_SET_CONTROL_IN, DO_SET_MEM_IN, DO_SET_MEM_OUT, DO_SET_V2_ONLY };

XS(xs_do)
{
    dXSARGS;
    dXSI32;
    NODE_ARG(ix >= DO_SET_MEM_OUT ? 1 : 2, ix == DO_SET_V2_ONLY ? 1 : 2);
    switch (ix) {
    case DO_ADD_CONSUMER:    son_add_consumer(aTHX_ n, node_arg(aTHX_ ST(1))); break;
    case DO_REMOVE_CONSUMER: son_remove_consumer(aTHX_ n, node_arg(aTHX_ ST(1))); break;
    case DO_SET_CONTROL_IN: {
        son_node *to;
        if (n->kind == K_If || n->kind == K_Loop) {
            set_input(aTHX_ n, 0, ST(1));
            break;
        }
        to = SvOK(ST(1)) ? node_arg(aTHX_ ST(1)) : NULL;
        if (n->control_in) son_remove_consumer(aTHX_ n->control_in, n);
        if ((n->control_in = to)) son_add_consumer(aTHX_ to, n);
        break;
    }
    case DO_SET_MEM_IN:
        if (n->mem_operand) croak("set_mem_in: a memory operand is identity, not a decoration\n");
        n->mem_in = SvOK(ST(1)) ? node_arg(aTHX_ ST(1)) : NULL;
        break;
    case DO_SET_MEM_OUT:     n->mem_out = items < 2 || SvTRUE(ST(1)); break;
    case DO_SET_V2_ONLY:     n->v2_only = TRUE; break;
    }
    XSRETURN_EMPTY;
}

static void
method(pTHX_ son_kind k, const char *name, XSUBADDR_t body, I32 which)
{
    CV *cv = newXS(SvPV_nolen(sv_2mortal(newSVpvf("SoN::XS::%" SVf "::%s", SVfARG(class_name(aTHX_ k)), name))), body, __FILE__);
    XSANY.any_i32 = which;
}

void
son_nodes_boot(pTHX)
{
    int k;
    kinds = newHV();
    ids   = newHV();
    zero  = newSViv(0);
    shared_slots  = gv_fetchpvs("SoN::FromOptree::SHARED_SLOTS", GV_ADDMULTI, SVt_PV);
    pad_symbol    = gv_fetchpvs("SoN::FromOptree::PAD_SYMBOL", GV_ADDMULTI, SVt_PVHV);
    shared_symbol = gv_fetchpvs("SoN::FromOptree::SHARED_SYMBOL", GV_ADDMULTI, SVt_PVHV);
    for (k = 0; k < SON_NCLASSES; k++) {
        const field_t *f;
        int slot = k == K_Node ? 0 : classes[k].first;
        if (classes[k].slots > SON_MAX_SLOTS) croak("son: too many fields in %s", classes[k].name);
        stashes[k]  = gv_stashsv(class_name(aTHX_ (son_kind)k), GV_ADD);
        op_names[k] = newSVpv_share(classes[k].name, 0);
        SvREADONLY_on(op_names[k]);
        if (classes[k].how) (void)hv_store_ent(kinds, op_names[k], newSViv(k), 0);
        method(aTHX_ (son_kind)k, "new", xs_new, k);
        if (classes[k].how || k == K_Node) {
            method(aTHX_ (son_kind)k, "operation", xs_ask, ASK_OPERATION);
            method(aTHX_ (son_kind)k, "content_hash", xs_ask, ASK_CONTENT_HASH);
        }
        if (classes[k].op_str) method(aTHX_ (son_kind)k, "op_str", xs_ask, ASK_OP_STR);
        for (f = classes[k].fields; f->name; f++, slot++) method(aTHX_ (son_kind)k, f->name, xs_field, k << 8 | slot);
    }
#define ASK(N, name, which)           method(aTHX_ K_##N, name, xs_ask, which)
#define SET(N, f, keep)               method(aTHX_ K_##N, "set_" #f, xs_set_field, (keep) | K_##N << 8 | N##_##f)
#define SET_ROW(N, name, first, count) method(aTHX_ K_##N, name, xs_set_fields, (count) << 16 | K_##N << 8 | N##_##first)
    ASK(Regex, "content_hash", ASK_CONTENT_HASH);
    ASK(Node, "id", ASK_ID);
    ASK(Node, "inputs", ASK_INPUTS);
    ASK(Node, "consumers", ASK_CONSUMERS);
    ASK(Node, "class", ASK_CLASS);
    ASK(Node, "control_in", ASK_CONTROL_IN);
    ASK(If, "control_in", ASK_CONTROL_IN);
    ASK(Loop, "control_in", ASK_CONTROL_IN);
    ASK(VarDecl, "control", ASK_CONTROL_IN);
    ASK(ListAssign, "control", ASK_CONTROL_IN);
    ASK(Node, "mem_in", ASK_MEM_IN);
    ASK(Node, "mem_operand", ASK_MEM_OPERAND);
    ASK(Node, "mem_out", ASK_MEM_OUT);
    ASK(Node, "v2_only", ASK_V2_ONLY);
    ASK(Node, "resolved", ASK_RESOLVED);
    ASK(Phi, "resolved", ASK_RESOLVED);
    ASK(Node, "v1_inputs", ASK_V1_INPUTS);
    ASK(Node, "touches_memory", ASK_TOUCHES_MEMORY);
    ASK(ExpressionList, "items", ASK_ITEMS);
    ASK(EntryDef, "metaclass", ASK_METACLASS);
    method(aTHX_ K_Node, "add_consumer", xs_do, DO_ADD_CONSUMER);
    method(aTHX_ K_Node, "remove_consumer", xs_do, DO_REMOVE_CONSUMER);
    method(aTHX_ K_Node, "set_control_in", xs_do, DO_SET_CONTROL_IN);
    method(aTHX_ K_If, "set_control_in", xs_do, DO_SET_CONTROL_IN);
    method(aTHX_ K_Loop, "set_control_in", xs_do, DO_SET_CONTROL_IN);
    method(aTHX_ K_Node, "set_mem_in", xs_do, DO_SET_MEM_IN);
    method(aTHX_ K_Node, "set_mem_out", xs_do, DO_SET_MEM_OUT);
    method(aTHX_ K_Node, "set_v2_only", xs_do, DO_SET_V2_ONLY);
    method(aTHX_ K_Return, "value", xs_input, 0);
    method(aTHX_ K_Return, "scalar_value", xs_input, 1);
    method(aTHX_ K_Unwind, "value", xs_input, 0);
    method(aTHX_ K_VarDecl, "name", xs_input, 0);
    method(aTHX_ K_VarDecl, "init", xs_input, 1);
    method(aTHX_ K_ListAssign, "names", xs_input, 0);
    method(aTHX_ K_ListAssign, "init", xs_input, 1);
    method(aTHX_ K_Phi, "set_backedge", xs_set_input, 1);
    method(aTHX_ K_Loop, "set_backedge_ctrl", xs_set_input, 1);
    method(aTHX_ K_If, "set_region", xs_set_region, 0);
    method(aTHX_ K_Loop, "set_region", xs_set_region, 0);
    SET(Node, stamp, KEEP);
    SET(Node, representation, KEEP);
    SET(Node, schedule_data, KEEP);
    SET(Phi, forward, KEEP);
    SET(ArrayLiteral, rebinds, KEEP);
    SET(HashLiteral, rebinds, KEEP);
    SET(LexicalAccess, file, OR_ZERO);
    SET(Region, catch, AS_BOOL);
    SET(Region, eval_id, KEEP);
    SET(Region, eval_may_die, KEEP);
    SET(Region, eval_want, KEEP);
    SET(Region, eval_entry, KEEP);
    SET(Region, head, KEEP);
    SET(Call, want, KEEP);
    SET(Call, eval_id, KEEP);
    SET(Call, target, KEEP);
    SET(Call, resolved_graph, KEEP);
    SET(Unwind, eval_id, KEEP);
    SET(Unwind, rethrow, AS_BOOL);
    SET_ROW(Call, "set_site", file, 3);
    SET_ROW(Unwind, "set_site", file, 2);
    SET_ROW(Unwind, "set_leave", leave, 2);
#undef ASK
#undef SET
#undef SET_ROW
}
