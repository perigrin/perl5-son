/* ABOUTME: SoN::IR::NodeFactory and SoN::IR::Graph in C: one node a content, and a graph's nodes
 * ABOUTME: in order. The Perl classes say why each rule is there. */
#include "son.h"

typedef struct {
    son_map *cache;                /* son_id -> its node */
    UV count;                      /* of the nodes named by number */
} factory_t;

typedef struct {
    SV *start, *returns, *schedule;
    HV *cache;                     /* id or content hash -> node: a perl hash, for the order it lists them in */
} graph_t;

static int
factory_free(pTHX_ SV *sv, MAGIC *mg)
{
    factory_t *f = (factory_t *)mg->mg_ptr;
    PERL_UNUSED_ARG(sv);
    son_map_free(aTHX_ f->cache);
    Safefree(f);
    return 0;
}

static int
graph_free(pTHX_ SV *sv, MAGIC *mg)
{
    graph_t *g = (graph_t *)mg->mg_ptr;
    PERL_UNUSED_ARG(sv);
    SvREFCNT_dec(g->start);
    SvREFCNT_dec(g->returns);
    SvREFCNT_dec(g->schedule);
    SvREFCNT_dec(g->cache);
    Safefree(g);
    return 0;
}

static const MGVTBL factory_vtbl = { NULL, NULL, NULL, NULL, factory_free };
static const MGVTBL graph_vtbl   = { NULL, NULL, NULL, NULL, graph_free };

static GV *may_die, *made_may_die, *site, *strict_refs, *whole_deref_dies, *on_value, *kept;
static GV *eval_id, *in_eval_body, *current_package, *iter_element, *pinned;
#define VAR(gv) (GvSV(gv) ? GvSV(gv) : &PL_sv_undef)

SV *
son_new_object(pTHX_ const char *class, const MGVTBL *vtbl, void *p)
{
    SV *body = newSV_type(SVt_PVMG);
    sv_magicext(body, NULL, PERL_MAGIC_ext, vtbl, (const char *)p, 0);
    SvOBJECT_on(body);
    SvSTASH_set(body, (HV *)SvREFCNT_inc_simple_NN((SV *)gv_stashpv(class, GV_ADD)));
    return sv_2mortal(newRV_noinc(body));
}

void *
son_object_of(pTHX_ SV *sv, const MGVTBL *vtbl, const char *what)
{
    const MAGIC *mg = SvROK(sv) && SvTYPE(SvRV(sv)) >= SVt_PVMG ? mg_findext(SvRV(sv), PERL_MAGIC_ext, vtbl) : NULL;
    if (!mg) croak("not a %s", what);
    return mg->mg_ptr;
}

#define new_object son_new_object
#define object_of  son_object_of

/* --- the factory --- */

static AV *
list_of(SV *sv)
{
    return sv && SvROK(sv) && SvTYPE(SvRV(sv)) == SVt_PVAV ? (AV *)SvRV(sv) : NULL;
}

static son_node *
element(AV *av, SSize_t i)
{
    return av && i <= AvFILLp(av) ? son_node_of(AvARRAY(av)[i]) : NULL;
}

static son_node *
under_coerce(son_node *n)
{
    while (n && n->kind == K_Coerce) n = son_input(n, 0);
    return n;
}

/* the constant that indexes the element a Ref is to, or NULL */
static son_node *
constant_index(AV *in)
{
    son_node *e = element(in, 0), *i = e && e->kind == K_Subscript ? under_coerce(son_input(e, 1)) : NULL;
    return i && i->kind == K_Constant ? i : NULL;
}

/* =~ /\A[sign]\d+\z/, the sign needed or not */
static bool
is_digits(pTHX_ SV *sv, char sign, bool needed)
{
    STRLEN len;
    const char *s;
    if (!sv) return FALSE;
    s = SvPV(sv, len);
    if (len && *s == sign) s++, len--;
    else if (needed)       return FALSE;
    if (!len) return FALSE;
    for (; len; s++, len--)
        if (!isDIGIT(*s)) return FALSE;
    return TRUE;
}

static bool
sv_is(pTHX_ SV *sv, const char *text)
{
    return sv && SvOK(sv) && strEQ(SvPV_nolen(sv), text);
}

static bool
op_may_die(pTHX_ int kind, AV *in, SV *integer)
{
    son_node *n;
    if (!in) return FALSE;
    if (kind == K_Divide || kind == K_Modulo) {
        n = under_coerce(element(in, 1));
        return !(n && n->kind == K_Constant
            && (sv_is(aTHX_ n->x[Constant_const_type], "integer") || sv_is(aTHX_ n->x[Constant_const_type], "number"))
            && n->x[Constant_value] && (kind == K_Modulo || (integer && SvTRUE(integer)) ? fabs(SvNV(n->x[Constant_value])) >= 1 : SvNV(n->x[Constant_value]) != 0));
    }
    if (kind == K_Ref) {
        n = element(in, 0);
        if (!n || n->kind != K_Subscript) return FALSE;
        n = son_input(n, 0);
        return !n || !n->x[Node_stamp]
            || !strnEQ(SvPV_nolen(son_type_name(aTHX_ son_stamp_type(aTHX_ n->x[Node_stamp]))), "Hash", 4);
    }
    return FALSE;
}

/* what \ of a variable or an element makes, or NULL */
static const char *
reference_type(pTHX_ AV *in)
{
    son_node *n = element(in, 0);
    SV *sigil;
    if (!n) return NULL;
    switch (n->kind) {
    case K_Subscript:     return "ScalarRef";
    case K_LexicalAccess: sigil = n->x[LexicalAccess_sigil]; break;
    case K_EntryDef:      sigil = n->x[EntryDef_sigil]; break;
    case K_PostfixDeref:  sigil = n->x[PostfixDeref_sigil]; break;
    default:              return NULL;
    }
    return sv_is(aTHX_ sigil, "$") ? "ScalarRef" : sv_is(aTHX_ sigil, "@") ? "ArrayRef" : sv_is(aTHX_ sigil, "%") ? "HashRef" : NULL;
}

static SV *
stamp_named(pTHX_ SV *type)
{
    const int t = son_type_named(aTHX_ type);
    if (t < 0) croak("Unknown type: %" SVf "\n", SVfARG(type));
    return son_stamp_sv(aTHX_ t);
}

/* the type an op yields whatever its operands, as TypeLibrary has it: asked once */
static SV *
op_stamp(pTHX_ int kind)
{
    static SV *stamps[SON_NCLASSES];
    if (!stamps[kind]) {
        SV *type;
        dSP;
        ENTER;
        SAVETMPS;
        PUSHMARK(SP);
        XPUSHs(sv_2mortal(newSVpv(son_kind_name((son_kind)kind), 0)));
        PUTBACK;
        call_pv("B::SoN::TypeLibrary::result_for", G_SCALAR);
        SPAGAIN;
        type = POPs;
        PUTBACK;
        stamps[kind] = stamp_named(aTHX_ SvOK(type) ? type : newSVpvs_flags("Unknown", SVs_TEMP));
        FREETMPS;
        LEAVE;
    }
    return stamps[kind];
}

static bool
given(pTHX_ const son_args *a, const char *name)
{
    SV *v = son_arg(a, name);
    return v && SvOK(v);
}

static void
set(pTHX_ son_args *a, const char *name, SV *v)
{
    son_arg_set(a, sv_2mortal(newSVpv(name, 0)), v);
}

/* Every SoN::IR::Value carries a stamp — undef is not a state a value
 * node may be in (see SoN::IR::Value). Rather than require all ~80
 * construction sites to remember, the guarantee is established once here,
 * at the single chokepoint every data node passes through.
 * 
 * `Unknown` is the fallback because it is an ANSWER, not an absence: a
 * real lattice member with defined join/meet, so downstream inference can
 * compute with it. A caller that KNOWS the type still passes it and wins —
 * this only fills the gap where nothing was said.
 * A stamp is a SoN::MOP::Type OBJECT, not a type name -- the serializer
 * reads $node->stamp->name and join operates on the objects. A
 * plain string here would satisfy `defined` and then die at serialization. */
static void
default_stamp(pTHX_ int kind, son_args *a)
{
    SV *each;
    const char *type;
    if (kind < 0 || given(aTHX_ a, "stamp") || !son_kind_isa((son_kind)kind, K_Value)) return;
    if (kind == K_Ref && !((each = son_arg(a, "each")) && SvTRUE(each)) && (type = reference_type(aTHX_ list_of(son_arg(a, "inputs")))))
        set(aTHX_ a, "stamp", stamp_named(aTHX_ newSVpvn_flags(type, strlen(type), SVs_TEMP)));
    else
        set(aTHX_ a, "stamp", op_stamp(aTHX_ kind));
}

static SV *
site_part(pTHX_ SSize_t i)
{
    SV **sv = av_fetch((AV *)SvRV(VAR(site)), i, 0);
    return sv ? *sv : &PL_sv_undef;
}

/* where it is, for a node that may die */
static void
site_of(pTHX_ son_args *a)
{
    if (!SvTRUE(VAR(site)) || given(aTHX_ a, "line")) return;
    set(aTHX_ a, "file", site_part(aTHX_ 0));
    set(aTHX_ a, "line", site_part(aTHX_ 1));
}

static void
eval_of(pTHX_ son_args *a)
{
    if (SvTRUE(VAR(in_eval_body)) && SvOK(VAR(eval_id)) && !given(aTHX_ a, "eval_id")) set(aTHX_ a, "eval_id", VAR(eval_id));
}

static void
consumed(pTHX_ son_node *n, SV *in)
{
    son_node *of;
    if (!in || !SvOK(in)) return;
    if (!(of = son_node_of(in))) croak("an input that is not a node: %" SVf, SVfARG(in));
    son_add_consumer(aTHX_ of, n);
}

static void
register_inputs(pTHX_ son_node *n, AV *inputs)
{
    SSize_t i, j;
    if (!inputs) return;
    for (i = 0; i <= AvFILLp(inputs); i++) {
        AV *list = list_of(AvARRAY(inputs)[i]);
        if (list) for (j = 0; j <= AvFILLp(list); j++) consumed(aTHX_ n, AvARRAY(list)[j]);
        else consumed(aTHX_ n, AvARRAY(inputs)[i]);
    }
}

static void
register_consumers(pTHX_ son_node *n)
{
    register_inputs(aTHX_ n, n->inputs);
    if (n->mem_operand) son_add_consumer(aTHX_ n->mem_in, n);
}

static son_node *
cached(factory_t *f, const son_id *id)
{
    void **at = son_map_find(f->cache, id, NULL);
    return at ? (son_node *)*at : NULL;
}

static son_id *
next_id(pTHX_ factory_t *f, SV *op, const char *how)
{
    return son_id_of(aTHX_ sv_2mortal(newSVpvf("%" SVf "#%s%" UVuf, SVfARG(op), how, ++f->count)));
}

static void
say_value(pTHX_ son_node *n)
{
    dSP;
    ENTER;
    SAVETMPS;
    PUSHMARK(SP);
    XPUSHs(son_node_sv(aTHX_ n));
    PUTBACK;
    call_sv(VAR(on_value), G_VOID | G_DISCARD);
    FREETMPS;
    LEAVE;
}

/* a node of its own: its inputs told of it */
static son_node *
finish_unique(pTHX_ factory_t *f, son_node *n)
{
    register_consumers(aTHX_ n);
    if (n->kind == K_Phi && n->x[Phi_region]) consumed(aTHX_ n, n->x[Phi_region]);
    *son_map_at(aTHX_ f->cache, n->id, NULL) = n;
    return n;
}

/* Construct a data node WITHOUT hash-consing, even when its op would
 * normally dedupe by content_hash. B::SoN's FromOptree scout walk (a
 * throwaway pre-pass detecting loop-carried slot mutation) builds
 * placeholder Constants that must stay independently identifiable by
 * object identity even when their content (e.g. value => 'scout') is
 * identical across placeholders — hash-consing them to one node would
 * silently break the mutation check ($after != $ph). Mirrors
 * SoN::IR::NodeFactory::make_unique. */
static son_node *
make_unique(pTHX_ factory_t *f, SV *op, son_args *a)
{
    const int kind = son_kind_of(aTHX_ op);
    son_id *id;
    default_stamp(aTHX_ kind, a);
    if (kind < 0 || !(son_kind_how((son_kind)kind) & DATA)) croak("Unknown data node operation: %" SVf, SVfARG(op));
    id = next_id(aTHX_ f, op, "unique");
    return finish_unique(aTHX_ f, son_node_new(aTHX_ (son_kind)kind, id, a));
}

static son_node *
make_cfg(pTHX_ factory_t *f, SV *op, const son_args *a)
{
    const int kind = son_kind_of(aTHX_ op);
    son_node *n;
    son_id *id;
    if (kind < 0 || !(son_kind_how((son_kind)kind) & CFG)) croak("Unknown CFG node operation: %" SVf, SVfARG(op));
    id = next_id(aTHX_ f, op, "");
    n = son_node_new(aTHX_ (son_kind)kind, id, a);
    register_consumers(aTHX_ n);
    return n;
}

/* the inputs a control op is given by name */
static void
named_inputs(pTHX_ int kind, son_args *a)
{
    const char *names[2] = { NULL, NULL };
    AV *av;
    int i;
    switch (kind) {
    case K_If:     names[0] = "control"; names[1] = "condition"; break;
    case K_Proj:   names[0] = "source"; break;
    case K_Region: names[0] = "controls"; break;
    case K_Loop:   names[0] = "entry_ctrl"; names[1] = "backedge_ctrl"; break;
    case K_Return:
    case K_Unwind: names[0] = "value"; break;
    default: return;
    }
    if (son_arg(a, "inputs")) return;
    av = newAV();
    for (i = 0; i < 2 && names[i]; i++) {
        SV *v = son_arg(a, names[i]);
        av_push(av, v ? newSVsv(v) : newSV(0));
        son_arg_drop(a, names[i]);
    }
    set(aTHX_ a, "inputs", sv_2mortal(newRV_noinc((SV *)av)));
}

static son_node *
make_phi(pTHX_ factory_t *f, SV *op, son_args *a)
{
    SV *region = son_arg(a, "region"), *values = son_arg(a, "values");
    son_node *n;
    AV *in;
    SSize_t i;
    son_id *id = next_id(aTHX_ f, op, "");
    son_arg_drop(a, "values");
    if (!region) set(aTHX_ a, "region", &PL_sv_undef);
    if (values && !SvOK(values)) values = NULL;
    if (values && !son_arg(a, "inputs")) set(aTHX_ a, "inputs", values);
    n = son_node_new(aTHX_ K_Phi, id, a);
    if (region) consumed(aTHX_ n, region);
    if (values && (in = list_of(values))) for (i = 0; i <= AvFILLp(in); i++) consumed(aTHX_ n, AvARRAY(in)[i]);    /* (no value is a list) */
    else register_inputs(aTHX_ n, list_of(son_arg(a, "inputs")));
    return *son_map_at(aTHX_ f->cache, id, NULL) = n;
}

static bool
is_pinned(pTHX_ const son_node *n)
{
    char key[24];
    SV **at;
    HV *hv = GvHV(pinned);
    if (!hv || !HvUSEDKEYS(hv) || !n->body) return FALSE;
    at = hv_fetch(hv, key, my_snprintf(key, sizeof key, "%" UVuf, PTR2UV(n->body)), 0);
    return at && SvTRUE(*at);
}

static son_node *
make_node(pTHX_ factory_t *f, SV *op, son_args *a)
{
    const int kind = son_kind_of(aTHX_ op);
    AV *in;
    son_node *n, *hit;
    son_id *id;
    int how;

    default_stamp(aTHX_ kind, a);
    in = list_of(son_arg(a, "inputs"));
    if (kind == K_Divide || kind == K_Modulo) {
        if (op_may_die(aTHX_ kind, in, son_arg(a, "integer"))) {
            eval_of(aTHX_ a);
            site_of(aTHX_ a);
        }
    }
    else if (kind == K_Ref) {
        if (op_may_die(aTHX_ kind, in, son_arg(a, "integer"))) {
            son_node *i = constant_index(in);
            if (AvFILLp(in) == 0 && given(aTHX_ a, "mem")
                && !(i && sv_is(aTHX_ i->x[Constant_const_type], "integer") && is_digits(aTHX_ i->x[Constant_value], '+', FALSE)))
                site_of(aTHX_ a);
            if (SvTRUE(VAR(may_die)) && !given(aTHX_ a, "line")) sv_setiv(SvRV(VAR(may_die)), 1);
        }
    }
    else if (kind == K_PostfixDeref) {
        SV *sigil = son_arg(a, "sigil");
        if (sv_is(aTHX_ sigil, "$") || (SvTRUE(VAR(whole_deref_dies)) && (sv_is(aTHX_ sigil, "@") || sv_is(aTHX_ sigil, "%")))) {
            eval_of(aTHX_ a);
            site_of(aTHX_ a);
            if (!given(aTHX_ a, "strict")) set(aTHX_ a, "strict", sv_2mortal(newSViv(SvTRUE(VAR(strict_refs)) ? 1 : 0)));
            if (!given(aTHX_ a, "package"))
                set(aTHX_ a, "package", SvOK(VAR(current_package)) ? VAR(current_package) : newSVpvs_flags("main", SVs_TEMP));
        }
    }
    if (kind == K_Phi) return make_phi(aTHX_ f, op, a);
    named_inputs(aTHX_ kind, a);

    how = kind < 0 ? 0 : son_kind_how((son_kind)kind);
    if (how & NUMBERED) {
        id = next_id(aTHX_ f, op, "");
        n = son_node_new(aTHX_ (son_kind)kind, id, a);
        register_consumers(aTHX_ n);
        if (kind == K_Call) {
            SV *dispatch = son_arg(a, "dispatch_kind");
            if (SvOK(VAR(eval_id)) && !sv_is(aTHX_ dispatch, "builtin")) {
                SvREFCNT_dec(n->x[Call_eval_id]);
                n->x[Call_eval_id] = newSVsv(VAR(eval_id));
            }
            if (SvTRUE(VAR(site)) && (sv_is(aTHX_ dispatch, "method") || sv_is(aTHX_ dispatch, "dynamic_method")
                    || sv_is(aTHX_ dispatch, "direct") || sv_is(aTHX_ dispatch, "indirect"))) {
                int i;
                for (i = 0; i < 3; i++) {
                    SV *v = site_part(aTHX_ i);
                    SvREFCNT_dec(n->x[Call_file + i]);
                    n->x[Call_file + i] = SvOK(v) ? newSVsv(v) : NULL;
                }
            }
        }
        return *son_map_at(aTHX_ f->cache, id, NULL) = n;
    }
    if (!(how & DATA)) croak("Unknown data node operation: %" SVf, SVfARG(op));

    /* One node a content. (Perl makes one to hash, then one to keep: a class
     * that numbers its nodes has drawn two.) */
    n   = son_node_new(aTHX_ (son_kind)kind, NULL, a);
    id  = son_id_of(aTHX_ son_content_hash(aTHX_ n));
    hit = cached(f, id);
    if (hit) {
        const bool pin = SvTRUE(VAR(on_value)) && son_control_in(hit) && is_pinned(aTHX_ hit);
        if (!pin) {
            SV *targ = kind == K_LexicalAccess ? son_arg(a, "targ") : NULL;
            if (!targ || !SvOK(targ) || sv_eq(hit->x[LexicalAccess_targ] ? hit->x[LexicalAccess_targ] : &PL_sv_no, targ)) {
                son_node_free(aTHX_ n);
                return hit;
            }
        }
        son_node_renumber(aTHX_ n);
        n->id = next_id(aTHX_ f, op, "unique");
        finish_unique(aTHX_ f, n);
        if (pin) say_value(aTHX_ n);
        return n;
    }
    n->id = id;
    son_node_renumber(aTHX_ n);
    register_consumers(aTHX_ n);
    *son_map_at(aTHX_ f->cache, id, NULL) = n;
    if (SvTRUE(VAR(on_value))) say_value(aTHX_ n);
    return n;
}

/* Permissive node construction. Accepts both data ops (hash-consed by
 * content) and CFG-routed ops (If/Proj/Region/Phi/Loop — allocated
 * fresh per call with a counter-suffixed id, mirroring Bootstrap's
 * %CFG_OPS shape). This matches Bootstrap::IR::NodeFactory::make()'s
 * behavior so Actions.pm can route every call through the typed
 * factory without distinguishing between make() and make_cfg() shapes. */
static son_node *
make(pTHX_ factory_t *f, SV *op, son_args *a)
{
    const int kind = son_kind_of(aTHX_ op);
    bool dies = FALSE;
    son_node *n;
    if (kind == K_LexicalAccess && GvHV(iter_element) && HvUSEDKEYS(GvHV(iter_element))
        && given(aTHX_ a, "targ") && sv_is(aTHX_ son_arg(a, "sigil"), "$")) {
        HE *he = hv_fetch_ent(GvHV(iter_element), son_arg(a, "targ"), 0, 0);
        if (he && SvTRUE(HeVAL(he))) {
            /* the iterator of a loop over an array is its element */
            static const char *kept_args[] = { "mem", "stamp", "place" };
            SV *k[SON_MAX_ARGS], *v[SON_MAX_ARGS];
            son_args e = { k, v, 0 };
            AV *of = list_of(HeVAL(he)), *in = newAV();
            SSize_t i;
            for (i = 0; of && i <= AvFILLp(of); i++) av_push(in, newSVsv(AvARRAY(of)[i]));
            set(aTHX_ &e, "kind", newSVpvs_flags("array", SVs_TEMP));
            set(aTHX_ &e, "inputs", sv_2mortal(newRV_noinc((SV *)in)));
            for (i = 0; i < 3; i++)
                if (son_arg(a, kept_args[i])) set(aTHX_ &e, kept_args[i], son_arg(a, kept_args[i]));
            return make(aTHX_ f, newSVpvs_flags("Subscript", SVs_TEMP), &e);
        }
    }
    if (kind == K_Divide || kind == K_Modulo || kind == K_Ref) {
        AV *in = list_of(son_arg(a, "inputs"));
        dies = op_may_die(aTHX_ kind, in, son_arg(a, "integer"));
        if (dies && kind == K_Ref) {
            son_node *i = constant_index(in);
            dies = i && is_digits(aTHX_ i->x[Constant_value], '-', TRUE);
        }
    }
    n = make_node(aTHX_ f, op, a);
    if (dies && SvTRUE(VAR(made_may_die))) {
        SV *sv = son_node_handle(aTHX_ n);
        (void)hv_store_ent((HV *)SvRV(VAR(made_may_die)), sv_2mortal(newSVuv(PTR2UV(n->body))), sv, 0);
    }
    return n;
}

#define FACTORY(sv) ((factory_t *)object_of(aTHX_ (sv), &factory_vtbl, "node factory"))

son_node *
son_factory_make(pTHX_ SV *factory, const char *op, son_args *a)
{
    return make(aTHX_ FACTORY(factory), sv_2mortal(newSVpv(op, 0)), a);
}

son_node *
son_factory_make_cfg(pTHX_ SV *factory, const char *op, const son_args *a)
{
    return make_cfg(aTHX_ FACTORY(factory), sv_2mortal(newSVpv(op, 0)), a);
}

XS(xs_factory_new)
{
    dXSARGS;
    factory_t *f;
    if (items > 1) croak("Unrecognized parameters for \"SoN::IR::NodeFactory\" constructor: %" SVf, SVfARG(ST(1)));
    Newxz(f, 1, factory_t);
    f->cache = son_map_new(aTHX);
    ST(0) = new_object(aTHX_ "SoN::IR::NodeFactory", &factory_vtbl, f);
    XSRETURN(1);
}

/* make, make_unique, make_cfg */
XS(xs_make)
{
    dXSARGS;
    dXSI32;
    SV *k[SON_MAX_ARGS], *v[SON_MAX_ARGS];
    son_args a = { k, v, 0 };
    factory_t *f;
    son_node *n;
    int i;
    if (items < 2) croak_xs_usage(cv, "factory, op, ...");
    if (items % 2) croak("Odd name/value argument for subroutine '%s'", GvNAME(CvGV(cv)));
    f = FACTORY(ST(0));
    for (i = 2; i < items; i += 2) {
        (void)SvPV_nolen(ST(i));
        son_arg_set(&a, ST(i), ST(i + 1));
    }
    n = ix == 0 ? make(aTHX_ f, ST(1), &a) : ix == 1 ? make_unique(aTHX_ f, ST(1), &a) : make_cfg(aTHX_ f, ST(1), &a);
    ST(0) = son_node_sv(aTHX_ n);
    XSRETURN(1);
}

XS(xs_remove_node)
{
    dXSARGS;
    void **at;
    bool was;
    if (items != 2) croak_xs_usage(cv, "factory, id");
    at = son_map_find(((factory_t *)object_of(aTHX_ ST(0), &factory_vtbl, "node factory"))->cache, son_id_of(aTHX_ ST(1)), NULL);
    was = at && *at;
    if (was) *at = NULL;
    ST(0) = sv_2mortal(newSViv(was));
    XSRETURN(1);
}

/* --- the graph --- */

static bool
in_cache(pTHX_ const graph_t *g, son_node *n)
{
    if (hv_exists_ent(g->cache, n->id->sv, n->id->hash)) return TRUE;
    return !n->id->a_call && hv_exists_ent(g->cache, son_content_hash(aTHX_ n), 0);
}

static void
add_seed(pTHX_ graph_t *g, SV *sv)
{
    son_node *n = son_node_of(sv);
    if (n && !hv_exists_ent(g->cache, n->id->sv, n->id->hash))
        (void)hv_store_ent(g->cache, n->id->sv, son_node_handle(aTHX_ n), n->id->hash);
}

typedef struct { son_node **a; SSize_t n, cap; } nodes_t;

static void
push_node(pTHX_ nodes_t *l, son_node *n)
{
    if (l->n == l->cap) {
        l->cap = l->cap ? l->cap * 2 : 64;
        Renew(l->a, l->cap, son_node *);
    }
    l->a[l->n++] = n;
}

static U32 walk;                   /* this walk's mark on the ids it has met */

U32
son_new_walk(void)
{
    return ++walk;
}

static void
meet(pTHX_ nodes_t *members, son_node *n)
{
    if (n->id->in == walk) return;
    n->id->in   = walk;
    n->id->node = n;
    push_node(aTHX_ members, n);
}

/* a node's inputs, memory's too, in order; a loop's back edge is not one, asked for producers */
static void
each_input(pTHX_ const son_node *n, SSize_t but, nodes_t *l)
{
    SSize_t i, j;
    for (i = 0; i < son_ninputs(n); i++) {
        SV *in = AvARRAY(n->inputs)[i];
        AV *list = list_of(in);
        son_node *of;
        if (i == but) continue;
        if (list) {
            for (j = 0; j <= AvFILLp(list); j++)
                if ((of = element(list, j))) push_node(aTHX_ l, of);
        }
        else if ((of = son_node_of(in))) push_node(aTHX_ l, of);
    }
    if (n->mem_operand && i != but) push_node(aTHX_ l, n->mem_in);
}

static I32
by_id(pTHX_ SV *const l, SV *const r)
{
    return sv_cmp(((son_node *)l)->id->sv, ((son_node *)r)->id->sv);
}

static AV *
list_nodes(pTHX_ graph_t *g)
{
    nodes_t member = { NULL, 0, 0 }, near = { NULL, 0, 0 }, stack = { NULL, 0, 0 };
    AV *order = (AV *)sv_2mortal((SV *)newAV());
    HE *he;
    SSize_t i, j;

    /* who is in: what was merged, their inputs, and their consumers that were merged */
    walk++;
    hv_iterinit(g->cache);
    while ((he = hv_iternext(g->cache))) {
        son_node *n = son_node_of(HeVAL(he));
        /* (of two under one id the last is the member; both are walked) */
        n->id->in   = walk;
        n->id->node = n;
        push_node(aTHX_ &member, n);
    }
    for (i = 0; i < member.n; i++) {
        son_node *n = member.a[i];
        near.n = 0;
        each_input(aTHX_ n, -1, &near);
        for (j = 0; j <= AvFILLp(n->consumers); j++) {
            son_node *c = son_node_of(AvARRAY(n->consumers)[j]);
            if (c && c->id->in != walk && in_cache(aTHX_ g, c)) push_node(aTHX_ &near, c);
        }
        for (j = 0; j < near.n; j++) meet(aTHX_ &member, near.a[j]);
    }
    /* one an id, by id */
    for (i = j = 0; i < member.n; i++)
        if (member.a[i]->id->node == member.a[i]) member.a[j++] = member.a[i];
    member.n = j;
    sortsv((SV **)member.a, member.n, by_id);

    /* producers first. (On the stack: a node, or NULL over one whose producers are out.) */
    for (i = 0; i < member.n; i++) push_node(aTHX_ &stack, member.a[i]);
    while (stack.n) {
        son_node *n = stack.a[--stack.n], *region;
        bool loop;
        if (!n) {
            n = stack.a[--stack.n];
            if (n->kind != K_Phi || son_resolved(n) == n) av_push(order, son_node_handle(aTHX_ n));
            continue;
        }
        if (n->id->out == walk) continue;
        n->id->out = walk;
        push_node(aTHX_ &stack, n);
        push_node(aTHX_ &stack, NULL);
        region = n->kind == K_Phi ? son_node_of(n->x[Phi_region]) : NULL;
        loop = n->kind == K_Loop || (region && region->kind == K_Loop);
        near.n = 0;
        each_input(aTHX_ n, loop ? 1 : -1, &near);
        if (region) push_node(aTHX_ &near, region);
        for (j = near.n; j--; ) push_node(aTHX_ &stack, near.a[j]);
    }
    Safefree(member.a);
    Safefree(near.a);
    Safefree(stack.a);
    return order;
}

/* the list kept while $SoN::IR::Graph::KEPT is on, or a new one */
AV *
son_graph_nodes(pTHX_ SV *graph)
{
    graph_t *g = (graph_t *)object_of(aTHX_ graph, &graph_vtbl, "graph");
    SV *key;
    HE *he;
    AV *av;
    if (!SvTRUE(VAR(kept))) return list_nodes(aTHX_ g);
    key = sv_2mortal(newSVuv(PTR2UV(SvRV(graph))));
    he = hv_fetch_ent((HV *)SvRV(VAR(kept)), key, 0, 0);
    if (!he || !SvOK(HeVAL(he))) {
        av = newAV();
        av_push(av, newSVsv(graph));
        av_push(av, newRV_inc((SV *)list_nodes(aTHX_ g)));
        he = hv_store_ent((HV *)SvRV(VAR(kept)), key, newRV_noinc((SV *)av), 0);
    }
    return list_of(AvARRAY(list_of(HeVAL(he)))[1]);
}

#define GRAPH graph_t *g = (graph_t *)object_of(aTHX_ ST(0), &graph_vtbl, "graph")

static SV *
graph_new(pTHX_ SV *start, SV *returns, SV *schedule)
{
    graph_t *g;
    SV *self;
    AV *list;
    SSize_t i;
    if (returns && !list_of(returns)) croak("a graph's returns are a list");
    Newxz(g, 1, graph_t);
    self = new_object(aTHX_ "SoN::IR::Graph", &graph_vtbl, g);
    g->cache    = newHV();
    g->start    = start ? newSVsv(start) : newSV(0);
    g->returns  = returns ? newSVsv(returns) : newRV_noinc((SV *)newAV());
    g->schedule = schedule ? newSVsv(schedule) : newRV_noinc((SV *)newHV());
    add_seed(aTHX_ g, g->start);
    list = list_of(g->returns);
    for (i = 0; i <= AvFILLp(list); i++) add_seed(aTHX_ g, AvARRAY(list)[i]);
    return self;
}

XS(xs_graph_new)
{
    dXSARGS;
    SV *start = NULL, *returns = NULL, *schedule = NULL;
    SSize_t i;
    for (i = 1; i < items; i += 2) {
        const char *name = SvPV_nolen(ST(i));
        SV *v = i + 1 < items ? ST(i + 1) : &PL_sv_undef;
        if      (strEQ(name, "start"))    start    = v;
        else if (strEQ(name, "returns"))  returns  = v;
        else if (strEQ(name, "schedule")) schedule = v;
        else croak("Unrecognized parameters for \"SoN::IR::Graph\" constructor: %s", name);
    }
    ST(0) = graph_new(aTHX_ start, returns, schedule);
    XSRETURN(1);
}

static void
edges_changed(pTHX_ SV *graph)
{
    if (SvTRUE(VAR(kept))) (void)hv_delete_ent((HV *)SvRV(VAR(kept)), sv_2mortal(newSVuv(PTR2UV(SvRV(graph)))), G_DISCARD, 0);
}

/* puts n in, and gives NULL; or the member of n's content already in */
static SV *
merge_node(pTHX_ graph_t *g, son_node *n)
{
    SV *key;
    U32 hash = 0;
    HE *he;
    if (n->id->a_call) {
        key  = n->id->sv;
        hash = n->id->hash;
    }
    else {
        key = son_content_hash(aTHX_ n);
        if ((he = hv_fetch_ent(g->cache, key, 0, 0))) return HeVAL(he);
    }
    (void)hv_store_ent(g->cache, key, son_node_handle(aTHX_ n), hash);
    return NULL;
}

/* SoN::FromOptree::_graph_of_reachable: the graph of all that start and ret reach, by an input or a consumer */
XS(xs_graph_reachable)
{
    dXSARGS;
    nodes_t stack = { NULL, 0, 0 };
    AV *returns;
    SV *self;
    graph_t *g;
    son_node *n;
    SSize_t i;
    if (items != 2) croak_xs_usage(cv, "start, ret");
    returns = newAV();
    av_push(returns, newSVsv(ST(1)));
    self = graph_new(aTHX_ ST(0), sv_2mortal(newRV_noinc((SV *)returns)), NULL);
    g = (graph_t *)object_of(aTHX_ self, &graph_vtbl, "graph");
    walk++;
    for (i = 0; i < 2; i++)
        if ((n = son_node_of(ST(i)))) push_node(aTHX_ &stack, n);
    while (stack.n) {
        n = stack.a[--stack.n];
        if (n->id->in == walk) continue;
        n->id->in = walk;
        (void)merge_node(aTHX_ g, n);
        each_input(aTHX_ n, -1, &stack);
        for (i = 0; i <= AvFILLp(n->consumers); i++) {
            son_node *c = son_node_of(AvARRAY(n->consumers)[i]);
            if (c) push_node(aTHX_ &stack, c);
        }
    }
    Safefree(stack.a);
    ST(0) = self;
    XSRETURN(1);
}

XS(xs_graph_merge)
{
    dXSARGS;
    son_node *n;
    if (items != 2) croak_xs_usage(cv, "graph, node");
    {
        GRAPH;
        SV *had;
        if (!(n = son_node_of(ST(1)))) XSRETURN_EMPTY;
        edges_changed(aTHX_ ST(0));
        had = merge_node(aTHX_ g, n);
        ST(0) = had ? sv_mortalcopy(had) : ST(1);
        XSRETURN(1);
    }
}

enum { G_MEMBERS, G_START, G_RETURNS, G_SCHEDULE, G_NODES, G_EDGES_CHANGED };

XS(xs_graph_ask)
{
    dXSARGS;
    dXSI32;
    if (items != 1 && !(ix == G_NODES && items == 2)) croak_xs_usage(cv, "graph");
    {
        GRAPH;
        SV *self = ST(0), *r = &PL_sv_undef;
        HE *he;
        AV *av;
        son_node *n;
        switch (ix) {
        case G_MEMBERS:
            r = sv_2mortal(newRV_noinc((SV *)(av = newAV())));
            hv_iterinit(g->cache);
            while ((he = hv_iternext(g->cache))) av_push(av, newSVsv(HeVAL(he)));
            break;
        case G_START:
            if (SvOK(g->start)) {
                r = sv_mortalcopy(g->start);
                break;
            }
            hv_iterinit(g->cache);
            while ((he = hv_iternext(g->cache)))
                if ((n = son_node_of(HeVAL(he))) && n->kind == K_Start) {
                    r = son_node_sv(aTHX_ n);
                    break;
                }
            break;
        case G_RETURNS:
            if (AvFILLp(list_of(g->returns)) >= 0) {
                r = sv_mortalcopy(g->returns);
                break;
            }
            r = sv_2mortal(newRV_noinc((SV *)(av = newAV())));
            hv_iterinit(g->cache);
            while ((he = hv_iternext(g->cache)))
                if ((n = son_node_of(HeVAL(he))) && (n->kind == K_Return || n->kind == K_Unwind)) av_push(av, newSVsv(HeVAL(he)));
            break;
        case G_SCHEDULE:
            r = sv_mortalcopy(g->schedule);
            break;
        case G_NODES:
            if (items == 2 && SvOK(ST(1))) {
                AV *all = son_graph_nodes(aTHX_ self);
                const int kind = son_kind_of(aTHX_ ST(1));
                SSize_t i;
                r = sv_2mortal(newRV_noinc((SV *)(av = newAV())));
                for (i = 0; i <= AvFILLp(all); i++)
                    if ((int)son_node_of(AvARRAY(all)[i])->kind == kind) av_push(av, newSVsv(AvARRAY(all)[i]));
                break;
            }
            r = sv_2mortal(newRV_inc((SV *)son_graph_nodes(aTHX_ self)));
            break;
        case G_EDGES_CHANGED:
            edges_changed(aTHX_ self);
            XSRETURN_EMPTY;
        }
        ST(0) = r;
        XSRETURN(1);
    }
}

static void
method(pTHX_ const char *name, XSUBADDR_t body, I32 which)
{
    CV *cv = newXS(name, body, __FILE__);
    XSANY.any_i32 = which;
}

/* _graph_of_reachable: SoN::IR::Graph->nodes() returns only nodes reachable from the
 * graph's own %cache (inputs unconditionally, consumers filtered to
 * cache membership -- see the comment on Graph::nodes()). Actions.pm
 * satisfies that contract by merge()-ing every node it builds as it
 * goes; FromOptree instead builds the whole method body against a bare
 * NodeFactory and only learns $start/$ret at the very end. Recover the
 * same membership by walking the full reachable closure from $start
 * and $ret -- inputs AND consumers, unconditionally, since every node
 * here is a real node this translate() call built (never a foreign or
 * orphan node, the reason Graph::nodes() itself must not walk consumers
 * unconditionally) -- and merge() every node the walk finds.
 * 
 * A loop Phi's backedge input and the value it reads form a genuine
 * data cycle (Phi -> backedge value -> ... -> Phi). Since all objects
 * here are already fully-constructed, live Perl references (no
 * serialization order to patch, unlike the loader's deferred
 * loop-Phi backedge wiring), a plain visited-set walk crosses the
 * cycle exactly once in each direction and terminates.
 * 
 * start/returns MUST be passed explicitly (not left to Graph's cache-
 * scan fallback): a die-in-branch-arm body has BOTH an Unwind (the abort
 * exit) and a Return (the live exit) in %cache, and Graph::start()/
 * ->returns() without an explicit param scan `values %cache` -- Perl's
 * per-hash-table randomization (not just per-process; two hashes with
 * identical keys in the SAME process can iterate in different orders)
 * would make $g->returns->[0] pick whichever of the two exits landed
 * first, at random. $ret is the one true function-exit Return this
 * translate() call built; passing it explicitly keeps start()/returns()
 * deterministic regardless of what the closure walk also merges in. */

void
son_graphs_boot(pTHX)
{
#define SCALAR(gv, name) gv = gv_fetchpvs(name, GV_ADDMULTI, SVt_PV)
#define HASH(gv, name)   gv = gv_fetchpvs(name, GV_ADDMULTI, SVt_PVHV)
    SCALAR(may_die,          "SoN::IR::NodeFactory::MAY_DIE");
    SCALAR(made_may_die,     "SoN::IR::NodeFactory::MADE_MAY_DIE");
    SCALAR(site,             "SoN::IR::NodeFactory::SITE");
    SCALAR(strict_refs,      "SoN::IR::NodeFactory::STRICT_REFS");
    SCALAR(whole_deref_dies, "SoN::IR::NodeFactory::WHOLE_DEREF_DIES");
    SCALAR(on_value,         "SoN::IR::NodeFactory::ON_VALUE");
    SCALAR(kept,             "SoN::IR::Graph::KEPT");
    SCALAR(eval_id,          "SoN::FromOptree::EVAL_ID");
    SCALAR(in_eval_body,     "SoN::FromOptree::IN_EVAL_BODY");
    SCALAR(current_package,  "SoN::FromOptree::CURRENT_PACKAGE");
    HASH(iter_element,       "SoN::FromOptree::ITER_ELEMENT");
    HASH(pinned,             "SoN::FromOptree::PINNED_MAY_DIE");
#undef SCALAR
#undef HASH
    method(aTHX_ "SoN::XS::SoN::IR::NodeFactory::new", xs_factory_new, 0);
    method(aTHX_ "SoN::XS::SoN::IR::NodeFactory::make", xs_make, 0);
    method(aTHX_ "SoN::XS::SoN::IR::NodeFactory::make_unique", xs_make, 1);
    method(aTHX_ "SoN::XS::SoN::IR::NodeFactory::make_cfg", xs_make, 2);
    method(aTHX_ "SoN::XS::SoN::IR::NodeFactory::remove_node", xs_remove_node, 0);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::new", xs_graph_new, 0);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::merge", xs_graph_merge, 0);
    method(aTHX_ "SoN::XS::SoN::FromOptree::_graph_of_reachable", xs_graph_reachable, 0);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::members", xs_graph_ask, G_MEMBERS);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::start", xs_graph_ask, G_START);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::returns", xs_graph_ask, G_RETURNS);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::schedule", xs_graph_ask, G_SCHEDULE);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::nodes", xs_graph_ask, G_NODES);
    method(aTHX_ "SoN::XS::SoN::IR::Graph::edges_changed", xs_graph_ask, G_EDGES_CHANGED);
}
