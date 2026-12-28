/* ABOUTME: A node of the IR as a C struct: the classes with their fields (each field a slot,
 * ABOUTME: Call_name), and what the producer's C asks of nodes, stamps, factories and graphs. */
#ifndef SON_NODE_H
#define SON_NODE_H

/* A FIELD: F(class, name, kind, default). kind: how `new` takes it --
 *   REQ   :param, required          DEF   :param with a default
 *   OWN   no :param (set later)
 * default: UNDEF, ZERO, NO (false), LIST (a new []), or S("text"). */
#define F_NONE(F, N)
#define F_Node(F, N)       F(N, stamp, DEF, UNDEF) F(N, compat_class, DEF, UNDEF) F(N, representation, OWN, UNDEF) F(N, schedule_data, OWN, UNDEF)
#define F_Access(F, N)     F(N, place, DEF, ZERO) F(N, vivify, DEF, ZERO)
#define F_INTEGER(F, N)    F(N, integer, DEF, UNDEF)
#define F_BinOp(F, N)      F(N, left, DEF, UNDEF) F(N, right, DEF, UNDEF) F_INTEGER(F, N)
#define F_UnaryOp(F, N)    F(N, operand, DEF, UNDEF)
#define F_Regex(F, N)      F(N, pattern, DEF, S("")) F(N, flags, DEF, S("")) F(N, code_bodies, DEF, UNDEF)
#define F_SITE(F, N)       F(N, eval_id, DEF, UNDEF) F(N, file, DEF, UNDEF) F(N, line, DEF, UNDEF)
#define F_FLAVOR(F, N)     F(N, flavor, DEF, UNDEF)
#define F_Complement(F, N) F_FLAVOR(F, N) F_INTEGER(F, N)
#define F_LITERAL(F, N)    F(N, sigil, DEF, UNDEF) F(N, symbol, DEF, UNDEF) F(N, rebinds, DEF, UNDEF)
#define F_FIELD(F, N)      F(N, field_index, REQ, UNDEF) F(N, field_stash, REQ, UNDEF)
#define F_CHOMP(F, N)      F(N, kind, DEF, S("chomp"))
#define F_KIND(F, N)       F(N, kind, DEF, UNDEF)
#define F_SCOPE(F, N)      F(N, scope, DEF, S("my"))
#define F_Constant(F, N)   F(N, value, REQ, UNDEF) F(N, const_type, DEF, S("string")) F(N, flags, DEF, UNDEF)
#define F_Phi(F, N)        F(N, region, REQ, UNDEF) F(N, predecessors, DEF, UNDEF) F(N, memory, DEF, ZERO) F(N, forward, OWN, UNDEF)
#define F_Call(F, N)       F(N, dispatch_kind, REQ, UNDEF) F(N, name, REQ, UNDEF) F(N, sort_cmp, DEF, UNDEF) F(N, sort_order, DEF, UNDEF) \
                           F(N, sort_cmp_body, DEF, UNDEF) F(N, sort_package, DEF, UNDEF) F(N, want, DEF, UNDEF) \
                           F(N, file, OWN, UNDEF) F(N, line, OWN, UNDEF) F(N, site_package, OWN, UNDEF) F(N, eval_id, OWN, UNDEF) \
                           F(N, paren_form, DEF, NO) F(N, shares_args, DEF, NO) F(N, string_eval, DEF, NO) F(N, external, DEF, NO) F(N, xs, DEF, NO) \
                           F(N, target, DEF, UNDEF) F(N, param_names, DEF, LIST) F(N, class_name, DEF, UNDEF) F(N, resolved_graph, DEF, UNDEF)
#define F_LexicalAccess(F, N) F(N, targ, REQ, UNDEF) F(N, sigil, REQ, UNDEF) F(N, symbol, REQ, UNDEF) F(N, shared, DEF, ZERO) \
                           F(N, file, OWN, ZERO) F(N, fresh_each_pass, DEF, ZERO)
#define F_Region(F, N)     F(N, head, OWN, UNDEF) F(N, eval_entry, OWN, UNDEF) F(N, eval_want, OWN, UNDEF) F(N, eval_may_die, OWN, ZERO) \
                           F(N, eval_id, OWN, UNDEF) F(N, catch, OWN, ZERO)
#define F_If(F, N)         F(N, region, OWN, UNDEF)
#define F_Loop(F, N)       F(N, region, OWN, UNDEF) F(N, bound, DEF, S("each"))
#define F_Proj(F, N)       F(N, index, REQ, UNDEF)
#define F_Leave(F, N)      F(N, kind, REQ, UNDEF) F(N, label, REQ, UNDEF)
#define F_PackageMark(F, N) F(N, package, REQ, UNDEF)
#define F_Unwind(F, N)     F(N, eval_id, OWN, UNDEF) F(N, file, OWN, UNDEF) F(N, line, OWN, UNDEF) F(N, rethrow, OWN, ZERO) F(N, leave, OWN, UNDEF) F(N, label, OWN, UNDEF)
#define F_Return(F, N)     F(N, synthetic, DEF, NO) F(N, implicit, DEF, NO) F(N, valueless, DEF, NO)
#define F_Print(F, N)      F(N, has_filehandle, DEF, ZERO)
#define F_CompoundAssign(F, N) F(N, op, REQ, UNDEF)
#define F_NewObject(F, N)  F(N, class_name, REQ, UNDEF)
#define F_RegexCapture(F, N) F(N, n, REQ, UNDEF)
#define F_TernaryExpr(F, N) F(N, rebind_arm, DEF, UNDEF)
#define F_EnvRead(F, N)    F(N, key, REQ, UNDEF)
#define F_Length(F, N)     F(N, bytes, DEF, ZERO)
#define F_ReadOnly(F, N)   F(N, if_false, DEF, ZERO)
#define F_Match(F, N)      F(N, flags, DEF, S("")) F(N, code_bodies, DEF, UNDEF)
#define F_Lvalue(F, N)     F(N, kind, REQ, UNDEF) F(N, site, DEF, ZERO)
#define F_SubDefined(F, N) F(N, name, REQ, UNDEF) F(N, answer, REQ, UNDEF) F(N, unless, DEF, LIST)
#define F_LocalAlias(F, N) F(N, alias_id, OWN, UNDEF) F(N, name, DEF, S("_"))
#define F_CellWrite(F, N)  F(N, write_id, OWN, UNDEF)
#define F_Coerce(F, N)     F(N, from_repr, REQ, UNDEF) F(N, to_repr, REQ, UNDEF)
#define F_ScopeDrop(F, N) F(N, drop_id, OWN, UNDEF) F(N, handed_on, DEF, ZERO)
#define F_ElemRestore(F, N) F(N, restore_id, OWN, UNDEF) F(N, kind, DEF, UNDEF) F(N, at_return, DEF, ZERO)
#define F_PostfixDeref(F, N) F(N, sigil, REQ, UNDEF) F(N, copy, DEF, ZERO) F_SITE(F, N) F(N, strict, DEF, ZERO) F(N, package, DEF, UNDEF) F(N, place, DEF, ZERO) F(N, soft, DEF, ZERO)
#define F_CellParam(F, N)  F(N, index, DEF, ZERO) F(N, name, DEF, UNDEF)
#define F_Transliterate(F, N) F(N, from, DEF, S("")) F(N, to, DEF, S("")) F(N, flags, DEF, S(""))
#define F_Assign(F, N)     F(N, if_changed, DEF, NO) F(N, targets, DEF, UNDEF) F(N, local, DEF, NO) F(N, record, DEF, NO)
#define F_Slice(F, N)      F(N, index_count, DEF, ZERO) F(N, kind, DEF, UNDEF) F(N, vivify, DEF, ZERO)
#define F_RegexSubst(F, N) F(N, replacement, DEF, S("")) F(N, pattern_is_input, DEF, ZERO) F(N, replacement_body, DEF, UNDEF)
#define F_AnonSub(F, N)    F(N, name, DEF, UNDEF) F(N, graph, DEF, UNDEF) F(N, captures, DEF, UNDEF) F(N, anon_id, OWN, UNDEF)
#define F_ListAppend(F, N) F(N, collector, DEF, S("map"))
#define F_Ref(F, N)        F(N, each, DEF, ZERO) F(N, fresh_each_pass, DEF, ZERO) F(N, anon, DEF, ZERO) F(N, lvalue, DEF, UNDEF) F(N, file, DEF, UNDEF) F(N, line, DEF, UNDEF)
#define F_EntryDef(F, N)   F(N, package, DEF, S("")) F(N, symbol, DEF, S("")) F(N, sigil, REQ, UNDEF)
#define F_MakeCell(F, N)   F(N, cell_name, DEF, UNDEF) F(N, captured_written, DEF, ZERO) F(N, fresh_each_pass, DEF, ZERO) F(N, cell_id, OWN, UNDEF)
#define F_Count(F, N)      F(N, presence_test, DEF, ZERO)
#define F_Delete(F, N)     F(N, delete_id, OWN, UNDEF) F(N, kind, DEF, UNDEF)
#define F_EntryWrite(F, N) F(N, write_id, OWN, UNDEF) F(N, binds, DEF, ZERO) F(N, local, DEF, ZERO)
#define F_Parameter(F, N)  F(N, index, REQ, UNDEF) F(N, name, DEF, UNDEF) F(N, sigil, DEF, S("$")) F(N, default_when, DEF, UNDEF)

/* THE CLASSES: C(name, parent, op_str, fields, how it is made), a parent before
 * its own. How: 0 is abstract; DATA by make, one node a content (or NUMBERED,
 * one a call); CFG by make_cfg; MEM reads or writes memory on the chain. */
#define SON_CLASSES(C) C(Node, Node, NULL, F_Node, 0) SON_SUBCLASSES(C)
#define SON_SUBCLASSES(C) \
    C(Value, Node, NULL, F_NONE, 0) \
    C(Access, Value, NULL, F_Access, 0) \
    C(Aggregate, Value, NULL, F_NONE, 0) \
    C(BinOp, Value, "", F_BinOp, 0) \
    C(UnaryOp, Value, "", F_UnaryOp, 0) \
    C(Regex, Value, NULL, F_Regex, 0) \
    C(Constant, Value, NULL, F_Constant, DATA) \
    C(Phi, Value, NULL, F_Phi, DATA | NUMBERED) \
    C(Add, BinOp, "+", F_NONE, DATA) \
    C(Subtract, BinOp, "-", F_NONE, DATA) \
    C(Multiply, BinOp, "*", F_NONE, DATA) \
    C(Divide, BinOp, "/", F_SITE, DATA) \
    C(Modulo, BinOp, "%", F_SITE, DATA) \
    C(Power, BinOp, "**", F_NONE, DATA) \
    C(Concat, BinOp, ".", F_NONE, DATA) \
    C(NumEq, BinOp, "==", F_NONE, DATA) \
    C(NumNe, BinOp, "!=", F_NONE, DATA) \
    C(NumLt, BinOp, "<", F_NONE, DATA) \
    C(NumGt, BinOp, ">", F_NONE, DATA) \
    C(NumLe, BinOp, "<=", F_NONE, DATA) \
    C(NumGe, BinOp, ">=", F_NONE, DATA) \
    C(NumCmp, BinOp, "<=>", F_NONE, DATA) \
    C(StrEq, BinOp, "eq", F_NONE, DATA) \
    C(StrNe, BinOp, "ne", F_NONE, DATA) \
    C(StrLt, BinOp, "lt", F_NONE, DATA) \
    C(StrGt, BinOp, "gt", F_NONE, DATA) \
    C(StrLe, BinOp, "le", F_NONE, DATA) \
    C(StrGe, BinOp, "ge", F_NONE, DATA) \
    C(StrCmp, BinOp, "cmp", F_NONE, DATA) \
    C(And, BinOp, "&&", F_NONE, DATA) \
    C(Or, BinOp, "||", F_NONE, DATA) \
    C(BitAnd, BinOp, "&", F_FLAVOR, DATA) \
    C(BitOr, BinOp, "|", F_FLAVOR, DATA) \
    C(BitXor, BinOp, "^", F_FLAVOR, DATA) \
    C(LeftShift, BinOp, "<<", F_NONE, DATA) \
    C(RightShift, BinOp, ">>", F_NONE, DATA) \
    C(Assign, BinOp, "=", F_Assign, DATA | NUMBERED | MEM) \
    C(Repeat, BinOp, "x", F_NONE, DATA) \
    C(Match, BinOp, "=~", F_Match, DATA | NUMBERED) \
    C(NotMatch, BinOp, "!~", F_NONE, DATA | NUMBERED) \
    C(DefinedOr, BinOp, "//", F_NONE, DATA) \
    C(Xor, BinOp, "xor", F_NONE, DATA) \
    C(Range, BinOp, "..", F_NONE, DATA) \
    C(Yada, BinOp, "...", F_NONE, DATA) \
    C(IsaOp, BinOp, "isa", F_NONE, DATA) \
    C(Not, UnaryOp, "!", F_NONE, DATA) \
    C(Negate, UnaryOp, "-", F_INTEGER, DATA) \
    C(Complement, UnaryOp, "~", F_Complement, DATA) \
    C(Defined, UnaryOp, "defined", F_NONE, DATA) \
    C(UnaryPlus, UnaryOp, "+", F_NONE, DATA) \
    C(Increment, UnaryOp, "++", F_NONE, DATA) \
    C(Ref, UnaryOp, "\\", F_Ref, DATA | MEM) \
    C(RefType, UnaryOp, "ref", F_NONE, DATA | MEM) \
    C(Length, UnaryOp, "length", F_Length, DATA) \
    C(Count, Access, "count", F_Count, DATA | MEM) \
    C(LexicalAccess, Access, NULL, F_LexicalAccess, DATA | MEM) \
    C(FieldAccess, Access, NULL, F_FIELD, DATA | MEM) \
    C(EntryDef, Access, NULL, F_EntryDef, DATA | MEM) \
    C(EntryWrite, Value, NULL, F_EntryWrite, DATA | MEM) \
    C(ArgsSource, Access, NULL, F_NONE, DATA) \
    C(Wantarray, Access, NULL, F_NONE, DATA) \
    C(Exists, Access, NULL, F_KIND, DATA | MEM) \
    C(Delete, Value, NULL, F_Delete, DATA | MEM) \
    C(ElemRestore, Value, NULL, F_ElemRestore, DATA | MEM) \
    C(ScopeDrop, Value, NULL, F_ScopeDrop, DATA | MEM) \
    C(LocalAlias, Value, NULL, F_LocalAlias, DATA | MEM) \
    C(CellRead, Access, NULL, F_NONE, DATA | MEM) \
    C(CellParam, Access, NULL, F_CellParam, DATA) \
    C(Parameter, Access, NULL, F_Parameter, DATA) \
    C(Subscript, Access, NULL, F_KIND, DATA | MEM) \
    C(Slice, Aggregate, NULL, F_Slice, DATA | MEM) \
    C(Lvalue, Access, NULL, F_Lvalue, DATA) \
    C(Call, Value, NULL, F_Call, DATA | NUMBERED | MEM) \
    C(HashLiteral, Aggregate, NULL, F_LITERAL, DATA | NUMBERED) \
    C(ArrayLiteral, Aggregate, NULL, F_LITERAL, DATA | NUMBERED) \
    C(ListAppend, Value, NULL, F_ListAppend, DATA) \
    C(MakeCell, Value, NULL, F_MakeCell, DATA | NUMBERED | MEM) \
    C(CellWrite, Value, NULL, F_CellWrite, DATA | NUMBERED | MEM) \
    C(Interpolate, Aggregate, NULL, F_NONE, DATA) \
    C(AnonSub, Value, NULL, F_AnonSub, DATA) \
    C(RegexMatch, Regex, NULL, F_NONE, DATA | NUMBERED) \
    C(RegexSubst, Regex, NULL, F_RegexSubst, DATA | NUMBERED | MEM) \
    C(RegexSubstCount, UnaryOp, "", F_NONE, DATA) \
    C(RegexCapture, Value, NULL, F_RegexCapture, DATA) \
    C(Chomp, Value, NULL, F_CHOMP, DATA | MEM) \
    C(ChompValue, Value, NULL, F_CHOMP, DATA) \
    C(Transliterate, Value, NULL, F_Transliterate, DATA | MEM) \
    C(TransliterateCount, UnaryOp, "", F_NONE, DATA) \
    C(Print, Node, NULL, F_Print, DATA | NUMBERED) \
    C(EnvRead, Value, NULL, F_EnvRead, DATA) \
    C(SubDefined, Value, NULL, F_SubDefined, DATA) \
    C(TryCatch, Node, NULL, F_NONE, DATA | NUMBERED) \
    C(PostfixDeref, Value, NULL, F_PostfixDeref, DATA | MEM) \
    C(CompoundAssign, Value, NULL, F_CompoundAssign, DATA | NUMBERED) \
    C(BacktickExpr, Value, NULL, F_NONE, DATA | NUMBERED) \
    C(VarDecl, Node, NULL, F_SCOPE, DATA | NUMBERED) \
    C(ListAssign, Node, NULL, F_SCOPE, DATA | NUMBERED) \
    C(TernaryExpr, Value, NULL, F_TernaryExpr, DATA) \
    C(StructRef, Value, NULL, F_NONE, DATA) \
    C(StructFieldAccess, Value, NULL, F_NONE, DATA) \
    C(ExpressionList, Value, NULL, F_NONE, DATA) \
    C(Start, Node, NULL, F_NONE, DATA | CFG) \
    C(MemStart, Node, NULL, F_NONE, DATA) \
    C(Return, Node, NULL, F_Return, DATA | CFG | MEM) \
    C(Unwind, Node, NULL, F_Unwind, DATA | CFG | MEM) \
    C(Coerce, Value, NULL, F_Coerce, DATA) \
    C(Copy, Value, NULL, F_NONE, DATA) \
    C(ReadOnly, Value, NULL, F_ReadOnly, DATA) \
    C(AliasList, Value, NULL, F_NONE, DATA) \
    C(NewObject, Value, NULL, F_NewObject, DATA) \
    C(FieldInit, Value, NULL, F_FIELD, DATA) \
    C(If, Node, NULL, F_If, CFG | NUMBERED) \
    C(Proj, Node, NULL, F_Proj, CFG | NUMBERED) \
    C(Region, Node, NULL, F_Region, CFG | NUMBERED) \
    C(Loop, Node, NULL, F_Loop, CFG | NUMBERED) \
    C(PackageMark, Node, NULL, F_PackageMark, CFG) \
    C(Exc, Node, NULL, F_NONE, CFG) \
    C(Leave, Node, NULL, F_Leave, CFG)

/* K_Call: a class. Call_name: a field's slot, after its parent's. */
#define SON_K(N, P, S, FS, H) K_##N,
typedef enum { SON_CLASSES(SON_K) SON_NCLASSES } son_kind;
#define SON_SLOT(N, f, k, d) N##_##f,
#define SON_SLOTS(N, P, S, FS, H) enum { N##_before_ = (int)P##_slots - 1, FS(SON_SLOT, N) N##_slots };
enum { F_Node(SON_SLOT, Node) Node_slots };
SON_SUBCLASSES(SON_SLOTS)

typedef struct son_node son_node;

/* AN ID, once: compared by address. */
typedef struct {
    SV *sv;
    U32 hash;
    bool a_call;            /* "Op#N": a node of its own, not of its content */
    U32 in, out;            /* a graph walk's marks */
    son_node *node;         /* and the member it found under this id */
    U32 wire;               /* the wire's marks (son_wire.c): the graph met in, */
    int state;              /* 1 while what it stands on is put before it, 2 after */
    SSize_t place;          /* and its place on the wire, -1 for none */
} son_id;

struct son_node {
    SV *body;               /* what perl's references name, made when first asked for */
    son_kind kind;
    son_id *id;
    AV *inputs, *consumers; /* (handles; an input may be undef, or a list) */
    son_node *control_in, *mem_in;
    bool mem_operand, mem_out, v2_only;
    SV *x[1];               /* its fields by slot, NULL for undef */
};

void son_nodes_boot(pTHX);
son_id   *son_id_of(pTHX_ SV *name);
const char *son_kind_name(son_kind k);
bool      son_kind_isa(son_kind k, son_kind parent);
bool      son_is_integer(pTHX_ const son_node *n);   /* one under `use integer` */
int       son_kind_how(son_kind k);
int       son_kind_of(pTHX_ SV *op);                  /* -1 for none */
enum { DATA = 1, NUMBERED = 2, CFG = 4, MEM = 8 };
#define   son_isa(n, k)  ((n) && son_kind_isa((n)->kind, (k)))

son_node *son_node_of(SV *sv);                        /* the node a handle names, or NULL */
SV       *son_node_handle(pTHX_ son_node *n);         /* a new handle (undef for NULL), the caller's */
SV       *son_node_sv(pTHX_ son_node *n);             /* the same, mortal */
SV       *son_op_name(pTHX_ const son_node *n);       /* its class's own name; croaks for an abstract one */
#define   son_ninputs(n)  ((n)->inputs ? AvFILLp((n)->inputs) + 1 : 0)
SV       *son_input_sv(const son_node *n, SSize_t i); /* or NULL */
son_node *son_input(const son_node *n, SSize_t i);
#define   son_mem_operand(n)  ((n)->mem_operand ? (n)->mem_in : NULL)
son_node *son_control_in(const son_node *n);
son_node *son_resolved(son_node *n);
SV       *son_content_hash(pTHX_ son_node *n);        /* mortal */
void      son_add_consumer(pTHX_ son_node *n, son_node *by);
void      son_remove_consumer(pTHX_ son_node *n, const son_node *by);

/* `new`'s arguments, by name: the last of a name counts */
enum { SON_MAX_ARGS = 64, SON_MAX_SLOTS = 32 };
typedef struct { SV **k, **v; int n; } son_args;
SV       *son_arg(const son_args *a, const char *name);               /* NULL when not given */
void      son_arg_set(son_args *a, SV *name, SV *v);
void      son_arg_drop(son_args *a, const char *name);
son_node *son_node_new(pTHX_ son_kind k, son_id *id, const son_args *a);
void      son_node_renumber(pTHX_ son_node *n);       /* (its class's counter, had it been made again) */
void      son_node_free(pTHX_ son_node *n);           /* one no one was told of */

/* son_stamp.c: SoN::MOP::Type's objects by number */
void son_stamps_boot(pTHX);
int  son_stamp_type(pTHX_ SV *stamp);                 /* a number; croaks for none */
SV  *son_stamp_sv(pTHX_ int type);                    /* its one object (not mortal) */
int  son_type_plain(int type);                        /* a class's object: Object */
SV  *son_type_name(pTHX_ int type);                   /* the plain one's */
int  son_type_named(pTHX_ SV *name);                  /* -1 for none */
int  son_stamp_join(int l, int r);
int  son_stamp_meet(int l, int r);
bool son_type_below(int l, int r);

SV  *son_metaclass(pTHX_ const son_node *n);          /* an EntryDef's */

/* son_graph.c: SoN::IR::NodeFactory, SoN::IR::Graph */
void son_graphs_boot(pTHX);
AV  *son_graph_nodes(pTHX_ SV *graph);                /* its nodes in order, not the caller's */
son_node *son_factory_make(pTHX_ SV *factory, const char *op, son_args *a);
son_node *son_factory_make_cfg(pTHX_ SV *factory, const char *op, const son_args *a);
U32   son_new_walk(void);                             /* a mark no id has yet, for its `in` or `out` */
SV   *son_new_object(pTHX_ const char *class, const MGVTBL *vtbl, void *p);           /* a mortal reference */
void *son_object_of(pTHX_ SV *sv, const MGVTBL *vtbl, const char *what);              /* its p; croaks for another's */

/* son_sim.c: SoN::FromOptree::StackSim */
void son_sim_boot(pTHX);
void son_sim_push(pTHX_ SV *sim, SV *node);           /* a copy of it */
void son_sim_mark(pTHX_ SV *sim);
SSize_t son_sim_depth(pTHX_ SV *sim);
SV  *son_sim_memory(pTHX_ SV *sim);                   /* the simulator's own */
SV  *son_sim_lookup(pTHX_ SV *sim, SV *targ);         /* the same; NULL for none */
void son_sim_define(pTHX_ SV *sim, SV *targ, SV *node);


/* son_wire.c: SoN::Serialize::Sereal */
void son_wire_boot(pTHX);
SV  *son_wire_graph(pTHX_ SV *graph);                 /* mortal */
SV  *son_wire_fields(pTHX_ SV *node, SV *places);     /* mortal */

#endif
