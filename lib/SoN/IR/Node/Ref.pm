# ABOUTME: Reference constructor operation node in the Chalk IR.
# ABOUTME: Unary data node wrapping the \ operator.
use 5.42.0;
use utf8;
use experimental 'class';

use SoN::IR::Node::UnaryOp;

# A REFERENCE TO EACH ELEMENT, not to the aggregate: `\(@a)` is perlref's
# special case, the list (\$a[0], \$a[1], ...), and `\(%h)` likewise over
# the values. The input is the aggregate; the node is a List whose length
# is the aggregate's at runtime. In the content hash, since `\@a` and
# `\(@a)` over one array are two different values.
# field $each
# `\$x` OF A `my` THAT A LOOP RENEWS EACH PASS: perl's \$x on each pass is
# to that pass's variable. A consumer with one location per lexical refuses.
# field $fresh_each_pass
# A REFERENCE TO A NEW SCALAR perl makes (autovivification: `f($$n)`,
# `defined $$n`, `\$$n` of an undef $n): writable, holding the operand's
# value; each run of it another scalar (docs/research/2026-12-05-wire-ref-anon.md).
# field $anon

# ONE THAT MAY DIE -- a reference to an array element at an index that
# may be before the start (`\$a[$i]`, `\$a[-5]`): perl dies "Modification
# of non-creatable array value attempted, subscript -N at FILE line N." --
# names its statement's file and line, the two an Unwind and a warn Call
# carry. Part of its content, as a Divide's: at another line it dies
# differently.
# AN LVALUE REFERENCE (`\substr($x, 0, 1)`, `\(substr(...) = ...)`):
# 'substr', its input a substr Call [variable, offset, length] -- perl's
# PVLV, `ref` LVALUE (docs/research/2026-12-05-an-lvalue-reference.md).
# field $lvalue
# field $file
# field $line

class SoN::IR::Node::Ref :isa(SoN::IR::Node::UnaryOp) { }

SoN::XS::overlay('SoN::IR::Node::Ref');
