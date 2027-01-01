# ABOUTME: Renders a SoN graph back to Perl source, as a differential oracle for the producer.
# ABOUTME: The criterion is observational equivalence per program, never a spelling per node.
use v5.42.0;
use utf8;
use experimental 'class';
use B::SoN::EffectTable ();    # which builtins read at a memory version
use SoN::Wire ();              # a v2 wire is read in v1's shape (stage 11 reads it natively)

# WHY THIS EXISTS. Every correctness check on the producer is otherwise
# STRUCTURAL -- read the graph and reason about whether it says what perl says.
# Every defect found that way was a WRONG ANSWER from a structurally plausible
# graph, with the test suite green throughout. Running the rendering and
# diffing it against the original catches that class mechanically.
# See docs/plans/2026-09-12-deparse-target-as-a-differential-oracle.md.
#
# THE CRITERION IS OBSERVATIONAL EQUIVALENCE, PROGRAM BY PROGRAM: same output,
# same effects, same order where order is observable. The obligation is on the
# PROGRAM, not the node -- a memory-Phi, a Proj, a Region and Start are
# structure, discharged by WHERE things are emitted rather than by what they
# translate to. Not every node needs a spelling; no input semantics may be lost.
#
# WHAT ORDER IS OBSERVABLE is what the graph already encodes: `control_in` is
# what is ordered, data edges are what is not. So the emitted program may differ
# from the input in the unordered parts. It is allowed to be UGLY. It is not
# allowed to be WRONG.
#
# DELIBERATELY DUMB, and this is the load-bearing design rule. If this emitter
# reproduces a fold the walker made, the round-trip agrees with itself and the
# miscompile stays invisible -- `@$r` is the shape to fear: flatten on the way
# in, flatten on the way out, output matches, bug survives. So this emits what
# the node SAYS, never what the source probably meant, and it imports NOTHING
# from FromOptree.pm. Shared code is shared assumptions.
#
# It reads the wire format rather than producer internals: the wire is what
# chalk consumes too, so a rendering defect here is a wire defect, not an
# artefact of reaching into the producer.
class SoN::Deparse 0.01 {
    # The version bundle every emission opens with, spelled as chalk's own
    # lib/ spells it. Not `v5.42`: chalk's grammar reads a two-part v-string
    # as a module name and stops at the dot. And not `v5.42.0`, which it
    # parses, because chalk carries the line into what it generates, and its
    # tests look for `use 5.42.0` there.
    our $TARGET_BUNDLE = '5.42.0';

    # Markers in the program body while it is assembled; neither survives
    # into the emission. A NUL cannot occur in rendered Perl source.
    my $PKG_SENTINEL      = "\x00PKG\x00";
    my $CLASS_PLACEHOLDER = "\x00CLASS\x00";

    # ONE TABLE, ONE SPELLING EACH. These are not interchangeable: `==` for
    # `eq` agrees on numbers and disagrees on strings, which is exactly the
    # Int/Str confusion the stamp lattice tracks. A wrong entry here is a wrong
    # ANSWER, and the round-trip is what catches it.
    my %BINOP = (
        NumEq => '==',  NumNe => '!=',  NumLt => '<',   NumGt => '>',
        NumLe => '<=',  NumGe => '>=',  NumCmp => '<=>',
        StrEq => 'eq',  StrNe => 'ne',  StrLt => 'lt',  StrGt => 'gt',
        StrLe => 'le',  StrGe => 'ge',  StrCmp => 'cmp',
        Add => '+',     Subtract => '-', Multiply => '*', Divide => '/',
        Modulo => '%',  Power => '**',
        Concat => '.',  Repeat => 'x',
        BitAnd => '&',  BitOr => '|',   BitXor => '^',
        LeftShift => '<<', RightShift => '>>',
    );

    field $nodes;      # id => node hash

    # Effects on the control chain whose value some other node reads: id =>
    # the variable the emitter binds them to. See _emit_control_chain.
    field %bound;
    field %alias_refs;   # AliasList id -> the array of references _emit_loop took of it

    # Pad bindings whose value is a chain-bound effect: effect id => [nodes to
    # emit right after it]. See _emit_control_chain.
    field %after_effect;
    # Reads bound at the top of each pass of a loop: loop id => [nodes]. See
    # the stale-read pass, and _emit_loop.
    field %loop_top_bind;
    field %pass_top_node;
    # Each class's pieces from _emit_classes, and which were placed at
    # their own statements' region (_place_package_regions).
    field %class_parts;
    field %placed_class;

    # Bindings pinned to the Region that joins a loop's exit: they read a loop
    # Phi, which only settles once the loop has closed, and the prologue would
    # hoist them above it. Keyed by Region id, flushed when the walk reaches it.
    field %after_region;

    # The whole `methods` map, and the name of the sub being emitted. A body
    # does not name its own cells -- a CellParam indexes into the enclosing
    # AnonSub's captures, which live in the CALLER's graph.
    field $all_methods = {};
    field $current_sub;

    # The wire's per-package sub metadata (`classes`), for what a sub header
    # declares beyond its body -- its prototype.
    field $sub_meta = {};

    # Variables already declared as cells, so the chain does not re-declare
    # them: a second `my` would shadow the captured lexical.
    field %cell_slots;
    # A LIFTED BODY THAT READS A FIELD, keyed by its graph name, to the
    # variable its enclosing method holds it in -- see _field_closures.
    field %closure_var;
    # A CALL IN THE CALLER'S CONTEXT that the Return after it returns, by id:
    # spelled inside that `return`, never bound -- see _emit_control_chain.
    # (And an :lvalue call an Assign stores through: spelled as its target.)
    field %inline_return;

    # Demoted pad variables this graph has already declared: the first store
    # is the `my`, a later one assigns the same variable.
    field %pad_declared;

    # Join-Phi variables needing a declaration at the top of the sub, because
    # a join can outlive the branch that assigns into it.
    field %hoisted;

    # _is_memory's answer per node. Per-sub, since node ids are.
    field %mem_cache;

    # The block evals whose bodies are being emitted, by join id, so the walk
    # does not re-claim the eval whose entry it starts from. See _emit_eval.
    our %eval_claimed;

    # NODES THAT CARRY A TRAILING MEMORY EDGE, and the number of real operands
    # that precede it. A node of this kind with MORE inputs than its operand
    # count has a memory edge last; anything else does not, however much its
    # last input looks like one.
    #
    # Taken from the producer's construction sites rather than guessed:
    # FromOptree.pm builds Call with [args..., memory] at three sites
    # (keys/values/each, push/unshift/splice, shift/pop), and the aggregate
    # readers and writers each append one the same way.
    # An op name to its Perl spelling, for ops perl does not name after the
    # keyword that produced them. A plain string is a function name; a coderef
    # spells an OPERATOR, which takes no parens.
    #
    # Only the ops that actually reach the wire are here. The `prototype`
    # check beside this table catches any that do not, so a name missing from
    # here refuses rather than emitting an undefined sub call -- the failure
    # this table exists to stop.
    our %BUILTIN_SPELLING = (
        runcv => sub { '__SUB__' },
        # `ref \$x`: what kind of thing $x is (B::SoN made no reference).
        reftype_of_ref => sub { sprintf('ref(\\(%s))', $_[0]) },
        # `defined &{EXPR}`: B::SoN's sub_defined(value, package) -- whether
        # the code value's sub, or the sub of that name, is defined.
        sub_defined => sub { sprintf('do { package %s; no strict q(refs); defined &{%s} }', ( $_[1] =~ s/\A"(.*)"\z/$1/r ), $_[0]) },
        # `+ - *` of what may be an object: perl's own operator, which
        # consults the operand's overloading as it runs.
        overload_binop => sub { sprintf('(%s %s %s)', $_[1], ( $_[0] =~ s/\A"(.*)"\z/$1/r ), $_[2]) },
        # `$#a = N`: B::SoN's write of an array's last index (its first
        # argument rendered as a location, see the call site).
        # (an array, `@a`, gets a reference taken; a reference is one already)
        set_arylen => sub { sprintf('$#{%s} = %s', ( $_[0] =~ /\A\@/ ? "\\ $_[0]" : $_[0] ), $_[1]) },
        prtf   => 'printf',
        # `times` is the op `tms`. Four values (user/system, and the same for
        # children), so the same op-name-vs-keyword trap one builtin over.
        tms    => 'times',
        # The four-argument `select(R, W, E, TIMEOUT)` is the op `sselect`;
        # `select(FH)` is `select`. Same keyword, two ops.
        sselect => 'select',
        # `do EXPR` runs a file. It is a named unary operator, so it takes no
        # parens around a parenthesised expression the way a function would --
        # `dofile($f)` is a call to a sub that does not exist.
        dofile => sub { sprintf('do %s', $_[0]) },
        # schomp/schop are not here because they no longer reach this table:
        # the producer builds a Chomp node for them, which carries the kind
        # and whose store back to the target the graph records. They were
        # refused here while that node did not exist, because spelling them
        # `chomp` would have turned a loud "Undefined subroutine &main::schomp"
        # into a silent wrong answer.
        # A FILETEST IS AN OPERATOR: `-e $f`, not `ftis($f)`.
        ftis   => sub { sprintf('(-e %s)', $_[0]) },
        ftchr  => sub { sprintf('(-c %s)', $_[0]) },
        ftdir  => sub { sprintf('(-d %s)', $_[0]) },
        ftfile => sub { sprintf('(-f %s)', $_[0]) },
        ftlink => sub { sprintf('(-l %s)', $_[0]) },
        ftzero => sub { sprintf('(-z %s)', $_[0]) },
    );

    # WHICH INPUT IS MEMORY is the wire's to say, not a count of inputs:
    # SoN::Wire::as_v1 appends a node's named mem_in and marks it
    # `memory_input` (final audit, clause 3: the table of how many inputs
    # each kind has was positional memory, and a kind missing from it --
    # Exists once -- bound a store as a value). _mem_input reads the mark.
    field %rendered;   # id => Perl expression text

    # THE NODES IN ID ORDER, every time. A walk over `values %$nodes` runs in
    # HASH order, which perl randomises per process -- so a placement decided
    # by "the first one found" changed from run to run, and one of chalk's
    # modules rendered under one seed and refused under another (measured:
    # IR/Transform/T2 refused at PERL_HASH_SEED=8, with the producer's wire
    # byte-identical). Cached per graph: some graphs have over a thousand
    # nodes and this is asked inside loops. $ordered_for HOLDS the hash it
    # cached, so no later graph's hash can be allocated at its address and
    # compare equal.
    field $ordered_for;
    field @ordered;
    # _param_as_variable($param) -- is this signature parameter also used AS A
    # VARIABLE: does the graph hold a LexicalAccess with its name? A parameter
    # read as `$_[N]` serves every plain read; one that is an lvalue --
    # `pos($input) = $position` -- names its pad slot, and spelling the read
    # `$_[0]` and the slot `my $input` made them two variables: pos was set
    # on a fresh undef while the match ran on $_[0] (chalk's
    # Bootstrap::Terminal::match never advanced).
    method _param_as_variable ($param) {
        my $f = $param->{fields} // {};
        my $name = $f->{name} // return 0;
        return 0 unless ($f->{sigil} // '$') eq '$' && $name =~ /\A\$(\w+)\z/;
        my $sym = $1;
        return scalar grep {
            ($_->{op} // '') eq 'LexicalAccess'
            && (($_->{fields} // {})->{symbol} // '') eq $sym
            && (($_->{fields} // {})->{sigil} // '') eq '$'
        } $self->_nodes_in_order;
    }

    # _refuse_delete_local(@inputs): a Delete an ElemRestore puts back what was
    # read just before
    method _refuse_delete_local (@in) {
        my %at = map { ( $_->{id} => $_ ) } my @all = $self->_nodes_in_order;
        my ( %seen, @from );
        push @from, map { $_->{inputs}[2] } grep { $_->{op} eq 'ElemRestore' } @all;
        while ( defined( my $id = shift @from ) ) {
            next if $seen{$id}++;
            my $r = $at{$id} or next;
            die "GAP: `delete local` is not yet rendered\n" if $r->{op} eq 'Subscript' && "@{ $r->{inputs} }[ 0, 1 ]" eq "@in[ 0, 1 ]";
            push @from, $r->{inputs}->@* if $r->{op} eq 'Phi';
        }
        return;
    }
    method _nodes_in_order () {
        if (!defined $ordered_for || $ordered_for != $nodes) {
            $ordered_for = $nodes;
            @ordered = sort { $a->{id} <=> $b->{id} } values %$nodes;
        }
        return @ordered;
    }

    # A COUNTED s/// BOUND AT ITS STORE. The destructive form yields the
    # count, so the store emits it once and records the variable holding that
    # number here. Kept apart from %bound, which holds the substituted STRING
    # for the same node -- one substitution, two different results, and a
    # single map would hand a reader whichever was written last.
    field %subst_count_var;   # RegexSubst id => variable holding its count
    field %spine_memo;        # _arm_spine_pred answers, per graph

    # THE ENCLOSING LOOP'S EXIT REGION, while its body is being emitted.
    #
    # A mid-body `last` reaches the graph as an extra PREDECESSOR of that
    # Region -- the producer's @break_projs -- so an If inside the body whose
    # arm lands there is a BREAK, not a local diamond. Without knowing which
    # Region that is, _emit_if treated the loop exit as an ordinary join and
    # emitted the continuation inline, inside the loop.
    #
    # This is the dominance test every structured-output compiler uses
    # (Relooper, Stackifier): a forward edge whose source is inside the loop
    # and whose target is outside is a break. Here the target is known
    # exactly, so no dominance computation is needed -- see
    # docs/plans/2026-09-18-how-other-son-implementations-emit-a-break.md.
    field $loop_exit_region;

    # THE ASSIGNMENT A BREAK OWES ITS EXIT PHI, keyed on the Phi's id.
    # _emit_loop computes it before walking the body (the `last` is emitted
    # during that walk), and the break arm emits it immediately before the
    # `last` -- the only point on that path where the value is in scope.
    field %break_assign;

    # THE LOOPS BEING EMITTED, innermost last, for an edge that leaves more
    # than one of them. Each frame holds the loop's exit Region, its latches
    # (Regions whose head is the Loop but which are not its exit: the join a
    # `next LABEL` from a nested loop lands on), the exit Phi payments a
    # `last` owes it, and whether anything named it -- only a loop that is
    # named gets a label.
    field @loop_frames;

    # The reason the last render() refused, for a caller that wants to report it
    # rather than just see undef.
    field $gap :reader = undef;
    # How a print joins its items: `$, // ''` when the program names `$,`,
    # and plain `''` otherwise, which chalk's grammar can read and which
    # is the same value when nothing sets the separator.
    field $print_sep = "''";

    # render($data) -- the decoded wire, to Perl source for main::__PROGRAM__.
    #
    # Returns undef when the graph holds a node this emitter has no rule for,
    # and sets ->gap to say WHICH. A REFUSAL IS SCAFFOLDING, not a resting
    # state: every one is a live question about whether that node's meaning
    # survives the round trip. An UNNAMED refusal is worse than none -- it is
    # the silent-drop shape this whole tool exists to catch, so the reason is
    # always recorded.
    method render ($data) {
        $gap = undef;
        $data = SoN::Wire::as_v1($data) if ( $data->{version} // 1 ) == 2;
        my $methods = $data->{methods} // {};
        my $graph = $methods->{'main::__PROGRAM__'};
        unless ($graph) { $gap = 'no main::__PROGRAM__ in the graph'; return undef }

        # EVERY SUB IS ITS OWN GRAPH on the wire, so a direct call names a
        # `methods` entry that must ALSO be emitted -- calling a sub the
        # emitted program never defines is a runtime death, not a wrong value.
        $all_methods = $methods;
        $print_sep = ( grep { ( ( $_->{fields} // {} )->{symbol} // '' ) eq ',' }
                map { ( $_->{nodes} // [] )->@* } values %$methods )
            ? "\$, // ''" : "''";
        $sub_meta = $data->{classes} // {};

        # CELLS FIRST, before any sub. A named sub emitted above the program
        # body can only close over a lexical already in scope, and the cell is
        # exactly that shared lexical.
        return undef unless $self->_field_closures;
        my $out = $self->_emit_cell_declarations;

        # BEGIN BLOCKS FIRST, in source order -- they ran before anything else
        # compiled, and a `use` among them decides what later code imports.
        # END blocks go last; perl runs them in reverse order of definition,
        # and emitting them in source order keeps that.
        my ($begins, $ends) = ('', '');
        # EACH IN THE PACKAGE IT RAN IN, and back to main after: everything
        # else is emitted fully qualified.
        my %in = (BEGIN => 'main', END => 'main');
        my %constant;    # the subs that an emitted `use constant` makes
        my @blocks = ( $data->{phase_blocks} // [] )->@*;
        for my $i ( 0 .. $#blocks ) {
            my $block = $blocks[$i];
            # (a followed module's own BEGIN, just before its statements: the emitted `use` runs it)
            my $marked = sub ($b) { grep { $_->{op} eq 'PackageMark' } ( $b->{nodes} // [] )->@* };
            my $of = ( $block->{package} // 'main' ) ne 'main' && $block->{phase} eq 'BEGIN' ? $i + 1 : undef;
            $of++ while $of && $blocks[$of] && ( $blocks[$of]{package} // 'main' ) eq $block->{package} && !$marked->( $blocks[$of] );
            next if $of && $blocks[$of] && grep { ( ( $_->{fields} // {} )->{package} // '' ) eq $block->{package} } $marked->( $blocks[$of] );
            # (a followed module's own statements, which change package, or
            # B::SoN's store of its file lexicals: the emitted `use` runs them)
            next if $block->{phase} eq 'BEGIN' && grep { $_->{op} eq 'PackageMark' || _module_file_lexical($_) } ( $block->{nodes} // [] )->@*;
            my $text = eval { $self->_emit_phase_block($block->{phase}, $block) };
            if (!defined $text) { $gap = $@ || "failed to render a $block->{phase} block"; return undef }
            # `use bytes` IS LEXICAL, and hoisted here it covered the whole
            # file: every length counted bytes. The length it governs carries
            # the pragma itself (a Length node's `bytes`).
            $text =~ s/^use bytes;\n//mg;
            my $phase = $block->{phase} eq 'BEGIN' ? 'BEGIN' : 'END';
            my $pkg = $block->{package} // 'main';
            $constant{"${pkg}::$_"} = 1 for _constants_named($block);
            if (length $text && $pkg ne $in{$phase}) {
                $text = "package $pkg;\n$text";
                $in{$phase} = $pkg;
            }
            if ($phase eq 'BEGIN') { $begins .= $text } else { $ends .= $text }
        }
        $begins .= "package main;\n" if $in{BEGIN} ne 'main';
        $ends   .= "package main;\n" if $in{END}   ne 'main';
        $out = $begins . $out;

        # CLASSES, declared before anything that uses them. A class the
        # `class` feature declared is emitted as one, and the graphs it owns --
        # its methods, field defaults and ADJUST blocks -- go inside it rather
        # than out here as named subs, where a method could not see its fields.
        my ($classes_text, $class_owned) = $self->_emit_classes;
        return undef unless defined $classes_text;
        # `use experimental 'class'` already said both of the class section's
        # opening lines; repeated, they are two more statements than the
        # source has, and chalk -- which reads lib/ as source -- counts them.
        # A file-scope pragma, so a `package` between them does not end it.
        $classes_text =~ s/\Ause feature 'class';\nno warnings 'experimental::class';\n//
            if $begins =~ /^use experimental\b[^;]*"class"/m;
        $out .= $classes_text;

        # A LIFTED BODY IS DEFINED IN main, where every reference and call
        # names it -- but a required file is compiled in the REQUIRER'S
        # package, so emitted bare at file scope it landed there: chalk's
        # TestPipeline loads TypeInferenceActions and its methods died with
        # "Undefined subroutine &main::...". A named sub keeps perl's own
        # behaviour and is emitted as before.
        my $lifted = '';
        for my $name (sort keys $methods->%*) {
            next if $name eq 'main::__PROGRAM__';
            next if $class_owned->{$name};
            next if exists $closure_var{$name};    # inside its maker
            next if $constant{$name};
            my $sub = eval { $self->_emit_sub($name, $methods->{$name}) };
            if (!defined $sub) { $gap = $@ || "failed to render $name"; return undef }
            if ($self->_sub_ident($name) ne $name =~ s/^main:://r) { $lifted .= $sub }
            else { $out .= $sub }
        }
        $out .= "package main {\n$lifted}\n" if length $lifted;

        $nodes = { map { $_->{id} => $_ } ($graph->{nodes} // [])->@* };
        %rendered = ();
        %bound    = ();
        %alias_refs = ();
        %after_effect = ();
        %loop_top_bind = ();
        %pass_top_node = ();
        %after_region = ();
        %hoisted  = ();
        %pad_declared = ();
        %mem_cache = ();
        %subst_count_var = ();
        my $body = eval {
            $self->_declare_undeclared(
                $self->_place_package_regions($self->_emit_control_chain($graph)))
        };
        if (!defined $body) { $gap = $@ || 'render failed with no reason'; return undef }
        # EACH CLASS WHERE IT LANDED: at its own statements' region when it has
        # any, else in the class section. Filled after the scope pass, which
        # must not mistake one method's temporaries for the program's.
        for my $text ($out, $body) {
            $text =~ s!\Q$CLASS_PLACEHOLDER\E([^\x00\n]+)\Q$CLASS_PLACEHOLDER\E\n!$placed_class{$1} ? '' : $class_parts{$1}{open} . $class_parts{$1}{body} . "}\n"!ge;
            $text =~ s!\Q$CLASS_PLACEHOLDER\E([^\x00\n]+)\Q$CLASS_PLACEHOLDER\E BODY\n!$class_parts{$1}{body}!ge;
        }
        # THE DATA SECTION LAST, after the marker perl reads it from. `__DATA__`
        # for both source markers: in a main program they open the same handle.
        my $data_section = defined $data->{data_section}
            ? "__DATA__\n" . $data->{data_section} : '';
        # EVERY EMISSION IS MODERN PERL: it opens with the bundle we target --
        # strict, warnings, signatures, isa, module_true -- whatever the source
        # was written against, and its own `use VERSION` is subsumed (see
        # _emit_phase_block). perigrin, 2026-09-30: emitted code runs under
        # strict and warnings, and the round trip can bring a program up to
        # the current idioms.
        # A FILE STARTS IN ITS REQUIRER'S PACKAGE, not main -- measured,
        # `package Foo; require "f.pm"` with `print __PACKAGE__` in f.pm
        # prints Foo. File-scope subs are called as `main::` from a class or
        # another package, so an emission that does either says where file
        # scope is.
        my $file_package = ( $out . $body ) =~ /\bmain::|^(?:class|package) /m
            ? "package main;\n" : '';
        return "use $TARGET_BUNDLE;\n" . $file_package
            . $out . $body . $ends . $data_section;
    }

    # A named sub. Its body is the same control-chain walk the program body
    # gets; only the wrapper differs.
    # A SUB NAME AS A PERL IDENTIFIER.
    #
    # THE WIRE NAME IS NOT ONE. An anon sub's body is keyed by its DEFINITION
    # SITE -- measured, `main::__PROGRAM__::__ANON__:1:2` -- because that is
    # what makes two `sub { 7 }` at different lines two subs. Emitted verbatim
    # it does not parse: "Invalid separator character '1' in attribute list".
    #
    # Mangled the same way at every site that spells a name -- the definition,
    # a direct call, and a reference -- because a reference that does not match
    # its definition is a call to a sub nothing defined.
    #
    # THE MANGLING MUST BE INJECTIVE, since two distinct bodies collapsing to
    # one name would silently call the wrong one: every illegal character
    # becomes its hex code, which no legal name can produce.
    # A CELL'S VARIABLE. A captured lexical is a cell -- measured,
    # `my $n = 0; my $inc = sub { $n = $n+1 }` gives
    # `MakeCell captured_written=1 cell_name='$n'` with each closure's body
    # holding CellParam/CellRead/CellWrite over it.
    #
    # THE BODIES ARE SEPARATE `methods` ENTRIES, emitted as named subs, so the
    # cell cannot be a `my` inside either of them: it has to be one variable
    # they both close over. Perl's own closures capture exactly that way, so
    # the spelling is a lexical declared before the subs -- which the emitter
    # already does, since every sub is written out before the program body.
    #
    # NAMED FROM THE NODE ID, not from cell_name. Two `my $n` in different
    # scopes are two cells with the same source name, and sharing a variable
    # between them would make one closure see the other's writes.
    #
    # THE CELL IS THE PAD SLOT, NOT A COPY OF IT. Measured on
    # `my $k = 7; my $get = sub { $k }`:
    #
    #      3 LexicalAccess  sigil='$' symbol='k'
    #      5 Assign     in=[3, 4]  ci=0        the `my $k = 7`
    #     11 MakeCell   in=[1, 5]  cell_name='$k'
    #
    # MakeCell's input 0 is the UNDEF constant and input 1 is that Assign as
    # MEMORY -- so the cell holds no value of its own, and the value lives in
    # the pad slot the Assign bound. Declaring a separate `my $cell11` gave a
    # variable nothing ever wrote, and the closure returned undef.
    #
    # So the cell is SPELLED as the slot it shadows, and the sub closes over
    # the same lexical perl's own closure would. The declaration then comes
    # from the Assign already in the chain, and nothing needs hoisting.
    # TAKES THE NODE, NOT AN ID. A CellParam resolves to a MakeCell in the
    # CALLER's graph, and looking that id up in the body's `$nodes` found a
    # different node or none -- so the body spelled `$cell11` while the
    # program spelled `$k`, and the closure read a variable nothing wrote.
    # An element's Perl spelling: `$a[$i]`, `$h{k}`, or `$r->[$i]`.
    #
    # SHARED BY Subscript, Exists AND Delete, which all take
    # [container, key, memory] and all face the same question -- is the
    # container an aggregate or a reference, and which bracket does it take.
    # Three copies of that decision is how one operator ends up meaning two
    # things; see the Subscript rule for the measurements behind each branch.
    method _element ($container_id, $key, $sub_kind = undef, $read = 0) {
        return "\$$alias_refs{$container_id}\[$key]->\$*" if $alias_refs{$container_id};
        my $agg  = $nodes->{$container_id};
        my $af   = ($agg->{fields} // {});
        my $kind = $agg->{op} // '';

        my $st = $agg->{stamp} // '';
        $kind = '' if $st eq 'ArrayRef' || $st eq 'HashRef';

        if ($kind =~ /\A(?:Array|Hash)Literal\z/) {
            # NAMED: index the variable. `$a[0]` reads and assigns; a list
            # slice does neither. The SYMBOL is already the bare identifier --
            # no stripping, which is the point of carrying the parts rather
            # than the blob.
            # A PACKAGE AGGREGATE'S SYMBOL IS NOT BARE. It records the whole
            # qualified spelling (`@main::E`), so prefixing `$` gave
            # `$@main::E[0]`, which does not parse. An ELEMENT takes `$`
            # whatever the container's sigil, so strip the one the symbol
            # carries rather than adding a second.
            if (defined $af->{symbol}) {
                my $bare = substr($self->_agg_name($agg), 1);
                return $kind eq 'ArrayLiteral'
                    ? sprintf('$%s[%s]', $bare, $key)
                    : sprintf('$%s{%s}', $bare, $key);
            }

            # ANONYMOUS: a list slice over the literal. For a hash literal the
            # key is LOOKED UP, not positionally indexed, so the two are not
            # the same operation.
            my $body = $self->_expr($container_id) =~ s/\A\((.*)\)\z/$1/rs;
            return $kind eq 'ArrayLiteral'
                ? sprintf('(%s)[%s]', $body, $key)
                : sprintf('{%s}->{%s}', $body, $key);
        }

        my $sg = $af->{sigil} // '';
        $st = $sg eq '@' ? 'Array' : $sg eq '%' ? 'Hash' : $st;
        my $spelling = $self->_expr($container_id);
        # A FIELD AGGREGATE carries no sigil and no stamp -- its name comes
        # from the class record, so the spelling (`%m`, `@a`) is the fact.
        # Without it `$m{$k}` fell to the reference branch: `(%m)->[$k]`.
        # SO DOES ONE BOUND TO A NAMED AGGREGATE -- a merge of an array's
        # bindings is `@phi10`, and `(@phi10)->[$i]` died "Can't use an
        # array as a reference".
        $st = $1 eq '@' ? 'Array' : 'Hash'
            if ($kind eq 'FieldAccess' && $spelling =~ /\A([\@%])\w/)
            || $spelling =~ /\A([\@%])[A-Za-z_]\w*\z/;

        if ($st eq 'Array' || $st eq 'Hash') {
            # A POSTFIX DEREFERENCE (see _postfix_deref) is indexed through
            # the arrow: `$r->@*` gives `$r->[$i]`.
            return $st eq 'Array' ? "$1\->[$key]" : "$1\->{$key}"
                if $spelling =~ /\A(.*)->[\@%]\*\z/s;
            # A READ OF A MERGED BINDING -- `@c = $c[0]->@* if ...` spelled
            # as a ternary -- is a slice of its value; only a store needs a
            # container to name (chalk's TypedInvariant::check_nodes).
            if ($read && $spelling !~ /\A[\@\%]/) {
                return $st eq 'Array' ? sprintf('(%s)[%s]', $spelling, $key)
                                      : sprintf('+{%s}->{%s}', $spelling, $key);
            }
            die "GAP: an element of a `$kind` spelled `$spelling` has no"
              . " aggregate sigil to switch\n"
                unless $spelling =~ s/\A[\@\%]/\$/;
            return $st eq 'Array' ? sprintf('%s[%s]', $spelling, $key)
                                  : sprintf('%s{%s}', $spelling, $key);
        }

        # A LIST IS NOT A REFERENCE. `->[...]` dereferences, and a
        # list-valued CALL has nothing to dereference: measured,
        # `split(/\n/,$p)->[1]` dies ("Can't use string as an ARRAY ref")
        # while `(split(/\n/,$p))[1]` gives the element.
        #
        # The arrow fallback was right for a REF and silently wrong for a
        # list -- and comp/retainedlines.t indexes a split inside a loop
        # body, so the emitted program died there every iteration. That file
        # is why a deparse of it had been spinning for 28 hours.
        return sprintf('(%s)[%s]', $spelling, $key)
            if $st eq 'List';

        # THE REFERENCE IS PARENTHESIZED for the same reason the List branch
        # above parenthesizes: `\@a->[0]` does not mean "element 0 of the
        # reference", it means a reference TO `@a->[0]`, and perl rejects it
        # with "Can't use an array as a reference". Measured on
        # `my @a=(10,20); my $s=\@a; print "$$s[0]"`, whose graph is correct --
        # `Ref/ArrayRef` over `ArrayLiteral` with a `Subscript` into it -- and
        # whose emission died. `(\@a)->[0]` is the same node spelled so perl
        # reads it as the graph says.
        #
        # A bare variable needs no parens and gets them anyway. That is the
        # emitter being ugly rather than wrong, which is the trade its own
        # design records: ugly and faithful is the product.
        my $ref = ( $spelling =~ /\A\$?[A-Za-z_]\w*\z/ )
            ? $spelling : sprintf('(%s)', $spelling);
        # THE ELEMENT'S OWN KIND DECIDES when the container's stamp does not:
        # a scalar holding a reference says nothing of which.
        my $hash = $st eq 'HashRef' || (!$st || $st !~ /Ref\z/) && ($sub_kind // '') eq 'hash';
        return $hash ? sprintf('%s->{%s}', $ref, $key)
                     : sprintf('%s->[%s]', $ref, $key);
    }

    method _cell_var ($cell) {
        my $nm = $cell ? (($cell->{fields} // {})->{cell_name}) : undef;
        return $nm if defined $nm && $nm =~ /\A[\$\@\%][A-Za-z_]\w*\z/;
        return sprintf('$cell%d', ($cell->{id} // 0));
    }

    # The MakeCell a CellParam refers to, resolved through the AnonSub that
    # names this body.
    #
    # A BODY DOES NOT NAME ITS OWN CELLS. CellParam carries an INDEX into the
    # enclosing AnonSub's captures, so the answer lives in the CALLER's graph
    # -- which is why this reads $all_methods rather than $nodes.
    #
    # (one the maker was itself handed is its own maker's: $sub, whose it is)
    method _cell_for_param ($p, $sub = $current_sub) {
        my $idx = ($p->{fields} // {})->{index} // 0;
        return undef unless defined $sub;

        for my $m (sort keys $all_methods->%*) {
            for my $n (($all_methods->{$m}{nodes} // [])->@*) {
                next unless ($n->{op} // '') eq 'AnonSub';
                next unless (($n->{fields} // {})->{name} // '') eq $sub;
                my @in = ($n->{inputs} // [])->@*;
                next unless defined $in[$idx];
                for my $c (($all_methods->{$m}{nodes} // [])->@*) {
                    next unless $c->{id} == $in[$idx];
                    return $c if ($c->{op} // '') eq 'MakeCell';
                    return $self->_cell_for_param($c, $m) if ($c->{op} // '') eq 'CellParam' && $m ne $sub;
                }
            }
        }
        return undef;
    }

    # Every cell in the program, declared before the subs that close over it.
    #
    # A NAMED SUB IS EMITTED ABOVE THE PROGRAM BODY and can only close over a
    # lexical already in scope, so the declaration is hoisted here while the
    # ASSIGNMENT stays where the chain puts it. A cell allocated inside a loop
    # is a new cell per iteration, and hoisting its value would share one
    # across all of them.
    #
    # EVERY CELL IS DECLARED HERE, including one spelled as the pad slot it
    # shadows -- the sub is emitted ABOVE the program body, so a `my $k` left
    # in the chain comes too late and the closure captures nothing. Measured:
    # the body returned $k correctly and the program still printed nothing,
    # because the sub closed over a $k that did not yet exist.
    #
    # The chain's own `my` for that slot is suppressed in turn (see
    # %cell_slots), since re-declaring it would shadow the captured one and
    # the closure's writes would stop being visible.
    method _emit_cell_declarations () {
        my $out = '';
        %cell_slots = ();
        my $save = $nodes;
        for my $m (sort keys $all_methods->%*) {
            $nodes = { map { $_->{id} => $_ }
                       (($all_methods->{$m}{nodes} // [])->@*) };
            for my $n (sort { $a->{id} <=> $b->{id} }
                       (($all_methods->{$m}{nodes} // [])->@*)) {
                # A FILE LEXICAL SHARED WITH A NAMED SUB is declared here for
                # the same reason a cell is: the subs are emitted above the
                # program body, and must see the one variable.
                if (($n->{op} // '') eq 'LexicalAccess'
                        && ($n->{fields} // {})->{shared}) {
                    # (a followed module's: the module's own, not the program's)
                    next if _module_file_lexical($n);
                    my $v = ($n->{fields}{sigil} // '$') . $n->{fields}{symbol};
                    $out .= sprintf("my %s;\n", $v) unless $cell_slots{$v}++;
                    next;
                }
                next unless ($n->{op} // '') eq 'MakeCell';
                my $v = $self->_cell_var($n);
                next if $cell_slots{$v}++;
                $out .= sprintf("my %s;\n", $v);
            }
        }
        $nodes = $save;
        return $out;
    }


    # Fill %closure_var: every lifted anon body that reads a FIELD, and the
    # variable it is held in. Returns false, with $gap set, for one this
    # cannot place.
    #
    # A FIELD IS THE INSTANCE'S, and a body lifted to file scope has none:
    # `%m` there named nothing (or a stray lexical, `00` for perl's `10`).
    # So the body stays a closure, made at the top of the method that
    # creates it -- once per call, over that call's instance, as perl's is --
    # and its calls and references go through the variable.
    #
    # SO DOES ONE CLOSING OVER ITS SUB'S OWN PARAMETER. A captured lexical is
    # declared at file scope for the lifted body to share, and the sub's own
    # `my` of it is suppressed -- but a signature's cannot be: `method
    # leaves($node_class = undef)` declared its own, and the lifted body read
    # the file-scope one nothing assigned (chalk's Context::leaves; its class
    # filter let every node through).
    method _field_closures () {
        %closure_var = ();
        my %method_key = map {
            my $c = $_;
            map { ($_ => 1) } values(($c->{methods} // {})->%*)
        } grep { ref $_ eq 'HASH' && $_->{is_class} } values $sub_meta->%*;
        for my $k (sort keys $all_methods->%*) {
            my ($outer) = $k =~ /\A(.+)::__ANON__:\d+:\d+\z/ or next;
            my $og = $all_methods->{$outer} or next;
            my $field = grep { ($_->{op} // '') eq 'FieldAccess' }
                (($all_methods->{$k}{nodes} // [])->@*);
            if ($field && !$method_key{$outer}) {
                $gap = "GAP: the anonymous sub `$k` reads a field, and is not"
                     . " made directly in a method of its class\n";
                return 0;
            }
            my $param = !$field && $outer ne 'main::__PROGRAM__'
                && $outer !~ /::__(?:ANON|SORTCMP|SUBSTREPL)__:/
                && $self->_captures_a_parameter($k, $og);
            next unless $field || $param;
            ( my $v = $self->_sub_ident($k) ) =~ s/\A.*__ANON__/closure/;
            $closure_var{$k} = '$' . $v;
        }
        return 1;
    }

    # Does the anon body $k, made in graph $og, capture one of $og's own
    # parameters -- a cell named as a Parameter of $og is?
    method _captures_a_parameter ($k, $og) {
        my @n = (($og->{nodes} // [])->@*);
        my %by = map { $_->{id} => $_ } @n;
        my %param = map { ((($_->{fields} // {})->{name} // '') => 1) }
                    grep { ($_->{op} // '') eq 'Parameter' } @n;
        for my $a (grep { ($_->{op} // '') eq 'AnonSub'
                          && (($_->{fields} // {})->{name} // '') eq $k } @n) {
            for my $c (map { $by{$_} // () } (($a->{inputs} // [])->@*)) {
                return 1 if ($c->{op} // '') eq 'MakeCell'
                    && $param{ ($c->{fields} // {})->{cell_name} // '' };
            }
        }
        return 0;
    }

    # The closures graph $key makes, each `my $var = sub {...};`, in the
    # order of their names -- emitted at the top of $key's body.
    method _closures_for ($key) {
        my $out = '';
        for my $anon (sort grep { /\A\Q$key\E::__ANON__:\d+:\d+\z/ } keys %closure_var) {
            my $sub = $self->_emit_sub($anon, $all_methods->{$anon});
            $sub =~ s/\Asub \S+/my $closure_var{$anon} = sub/;
            $sub =~ s/\n\z/;\n/;
            $out .= $sub;
        }
        return $out;
    }

    method _sub_ident ($name) {
        ( my $short = $name ) =~ s/^main:://;

        # A REAL PACKAGE SUB KEEPS ITS PACKAGE. `xyz::new` is already a legal
        # fully-qualified name, and flattening it to `xyz__new` defined the
        # sub in main:: while the CALL site still emitted `xyz->new()` --
        # which dispatches to the real `xyz` package and found nothing there.
        # Measured on comp/package.t: five packages collapsed into one and
        # `xyz->new` died with "Can't locate object method".
        #
        # The mangling exists for names perl cannot spell as identifiers: an
        # anon sub arrives as `main::__PROGRAM__::__ANON__:1:2`, whose `1:2`
        # tail is not a legal package or sub name. Those still mangle -- the
        # test is whether every segment is an identifier, not whether a `::`
        # is present.
        return $short
            if $short =~ /\A[A-Za-z_]\w*(?:::[A-Za-z_]\w*)+\z/;

        $short =~ s/::/__/g;
        $short =~ s/([^A-Za-z0-9_])/sprintf('_%02x', ord $1)/ge;
        return $short;
    }

    # The Perl for a `sort` Call whose fields are $f, over the rendered $list.
    #
    # A FOLDED comparator is two fields, sort_cmp and sort_order; the string
    # ascending one is perl's default and needs no block.
    #
    # AN UNFOLDABLE comparator is its own `methods` entry, named by
    # sort_cmp_body, and the sort calls it by name. PERL SETS $a AND $b IN THE
    # PACKAGE OF THE SORT'S CALL SITE (sort_package), not the comparator's --
    # measured, `do { package P; sort main::byd (3,1,2) }` with byd reading
    # $main::a leaves the list unsorted. A sub is emitted at file scope, so the
    # sort is wrapped in its own package, and the name is fully qualified so
    # that package does not capture it.
    method _sort_expr ($f, $list) {
        if (defined(my $body = $f->{sort_cmp_body})) {
            die "GAP: a sort comparator `$body`, which is not in the graph,"
              . " cannot be rendered -- sorting without it would use an order"
              . " the program never asked for\n"
                unless exists $all_methods->{$body};
            die "GAP: a sort comparator with no call-site package cannot be"
              . " rendered -- it would read \$a and \$b from the wrong stash\n"
                unless defined $f->{sort_package};
            my $ident = $self->_sub_ident($body);
            $ident = "main::$ident" unless $ident =~ /::/;
            return sprintf('do { package %s; sort %s (%s) }',
                $f->{sort_package}, $ident, $list);
        }
        my $op = ( $f->{sort_cmp} // 'string' ) eq 'numeric' ? '<=>' : 'cmp';
        my $descending = ( $f->{sort_order} // '' ) eq 'descending';
        return sprintf('sort(%s)', $list) if $op eq 'cmp' && !$descending;
        return sprintf('sort { %s } (%s)',
            $descending ? "\$b $op \$a" : "\$a $op \$b", $list);
    }

    # A main:: SUB NAMED FROM ANOTHER PACKAGE keeps `main::`. _sub_ident drops
    # it, which is right at file scope; but a method is emitted inside its
    # `class F { }`, where a bare `c()` is F::c.
    method _call_ident ($name) {
        my ($pkg) = ($current_sub // '') =~ /\A(.*)::[^:]+\z/;
        my $in_package = defined $pkg && $pkg ne 'main';
        return $name
            if $in_package && $name =~ /\Amain::[A-Za-z_]\w*\z/;
        my $ident = $self->_sub_ident($name);
        # SO DOES A MANGLED ONE. An anon sub lifted to file scope -- `my
        # $in_cache = sub {...}` in chalk's IR::Graph::nodes -- is defined in
        # main under its mangled name, and called bare from inside `class
        # Chalk::IR::Graph` it resolved there: "Undefined subroutine".
        return "main::$ident" if $in_package && $ident !~ /::/;
        # A LIFTED BODY IS DEFINED IN main from ANY call site, and the
        # program's own text may sit under `package P;` or `package P { }`,
        # where a bare call to the mangled name was P::... and died.
        return "main::$ident"
            if $ident !~ /::/ && $ident ne $name =~ s/^main:://r;
        return $ident;
    }

    # True when the program defines sub $name while it runs rather than by
    # declaring it: an AUTOLOAD in its package, or a store into its CODE slot
    # -- an EntryWrite whose target is the `&` entry of that name -- in any
    # graph. See the not-in-the-graph refusal in _call_expr.
    method _defined_at_runtime ($name) {
        my ($pkg, $short) = $name =~ /\A(.*)::([^:]+)\z/ or return 0;
        return 1 if exists $all_methods->{"${pkg}::AUTOLOAD"};
        for my $g (values $all_methods->%*) {
            my %by = map { $_->{id} => $_ } ($g->{nodes} // [])->@*;
            for my $w (values %by) {
                next unless ($w->{op} // '') eq 'EntryWrite';
                my $t = $by{ ($w->{inputs} // [])->[0] // -1 } or next;
                my $f = $t->{fields} // {};
                return 1 if ($f->{sigil} // '') eq '&'
                    && ($f->{package} // '') eq $pkg
                    && ($f->{symbol} // '') eq $short;
            }
        }
        return 0;
    }

    # Does this program define anything in $name's package -- a graph, or
    # subs and methods the producer recorded for it?
    method _package_defined_here ($name) {
        my ($pkg) = $name =~ /\A(.*)::[^:]+\z/ or return 1;
        return 1 if grep { /\A\Q$pkg\E::[^:]+\z/ } keys $all_methods->%*;
        my $c = $sub_meta->{$pkg};
        return ref $c eq 'HASH'
            && ( ( $c->{subs} // {} )->%* || ( $c->{methods} // {} )->%* ) ? 1 : 0;
    }

    # ` :prototype(PROTO)` for a sub the source declared with a prototype,
    # else ''. The ATTRIBUTE, not `(PROTO)`: under a bundle with signatures
    # on -- every emission's -- `sub g ($)` is a signature.
    # The metadata is keyed by package and short name; the method key is the
    # fully qualified one, and the last `::` separates them.
    method _sub_prototype ($name) {
        my ($pkg, $short) = $name =~ /\A(.*)::([^:]+)\z/ or return '';
        my $proto = ((($sub_meta->{$pkg} // {})->{subs} // {})->{$short} // {})
            ->{prototype};
        return defined $proto ? " :prototype($proto)" : q{};
    }

    method _emit_sub ($name, $graph) {
        my $body = $self->_closures_for($name)
                 . $self->_render_graph_body($name, $graph);
        my ($pkg, $short) = $name =~ /\A(.*)::([^:]+)\z/;
        my $lvalue = defined $short
            && ((($sub_meta->{$pkg} // {})->{subs} // {})->{$short} // {})->{lvalue}
            ? ' :lvalue' : '';
        return sprintf("sub %s%s%s%s {\n%s}\n", $self->_sub_ident($name),
            $self->_sub_prototype($name), $lvalue,
            $self->_signature_for($name, $graph), $body);
    }

    # THE SOURCE'S SIGNATURE, for a sub or method that declared one, else
    # undef. Emitted as a signature, a parameter is checked as perl checked
    # it -- too many or too few arguments die -- and named as the source
    # named it. Spelled as `$_[N]` under no signature, the emission took any
    # count, and a reader of the source (chalk, reading its own lib/) saw no
    # parameters at all.
    method _signature_of ($key) {
        my ($pkg, $short) = ($key // '') =~ /\A(.*)::([^:]+)\z/ or return undef;
        my $c = $sub_meta->{$pkg};
        return undef unless ref $c eq 'HASH';
        my $sig;
        if ((($c->{methods} // {})->{$short} // '') eq $key) {
            $sig = ($c->{method_signatures} // {})->{$short};
        }
        else {
            my $s = ($c->{subs} // {})->{$short};
            $sig = $s->{signature}
                if ref $s eq 'HASH' && ($s->{graph} // '') eq $key;
        }
        return ref $sig eq 'HASH' && ($sig->{kind} // '') eq 'declared'
            ? $sig : undef;
    }

    # `($a, $b = D, @rest)` for the declared signature of graph $key, or ''.
    # Perl's own counts: `mandatory` is every scalar parameter (the invocant
    # too, for a method) and the last `optional` of them take defaults. A
    # default is the input its Parameter node carries, under the operator
    # its `default_when` names; an optional parameter the body never reads
    # has no node, and only its optionality is observable, so `= undef`.
    method _signature_for ($key, $graph) {
        my $sig = $self->_signature_of($key) // return '';
        return $self->_in_graph($key, $graph, sub {
            # EVERY POSITION, from perl's own counts -- a placeholder (`$`,
            # `$=`, `@`) has no record, only its place.
            my $scalars  = $sig->{mandatory} // 0;
            my $required = $scalars - ($sig->{optional} // 0);
            my %named = map { ($_->{index} // -1) => $_ } ($sig->{params} // [])->@*;
            my %node = map { ((($_->{fields} // {})->{index}) // -1) => $_ }
                       grep { ($_->{op} // '') eq 'Parameter' }
                       $self->_nodes_in_order;
            my @parts;
            for my $i (0 .. $scalars - 1) {
                my $p = $named{$i};
                if ($i < $required) {
                    push @parts, $p ? $p->{name} : '$';
                    next;
                }
                unless ($p) { push @parts, '$='; next }
                my $n    = $node{$i};
                my $when = (($n // {})->{fields} // {})->{default_when} // 'absent';
                my $in   = $n ? ($n->{inputs} // [])->[0] : undef;
                my $d    = defined $in ? $self->_expr($in) : 'undef';
                push @parts, sprintf('%s %s %s', $p->{name},
                    $when eq 'undef' ? '//=' : $when eq 'false' ? '||=' : '=', $d);
            }
            if (my $slurpy = $sig->{slurpy}) {
                my ($p) = grep { ($_->{sigil} // '$') ne '$' } values %named;
                push @parts, $p ? $p->{name} : $slurpy;
            }
            '(' . join(', ', @parts) . ')';
        });
    }

    # The program's feature classes, declared, and the set of graph keys they
    # own (methods, field defaults, ADJUST blocks), which must not also be
    # emitted as named subs. Returns (undef) with $gap set when a part does
    # not render.
    #
    # Parents first: `:isa(P)` needs P declared. A field's default is its
    # default graph's VALUE; a method or ADJUST is its graph's statements.
    method _emit_classes () {
        my %owned;
        %class_parts = ();
        # A CLASS FROM ANOTHER FILE is the source's `use`, not ours to
        # declare: re-declaring it is "Cannot reopen existing class". Its
        # graphs are owned all the same, so none is emitted as a named sub.
        for my $c (grep { ref $_ eq 'HASH' && $_->{is_class} && $_->{external} }
                   values $sub_meta->%*) {
            $owned{$_} = 1 for grep { defined }
                ( values %{ $c->{methods} // {} } ),
                ( map { ref $_ eq 'HASH' ? $_->{graph} : $_ } values %{ $c->{subs} // {} } ),
                ( @{ $c->{adjusts} // [] } ),
                ( map { $_->{default_ref} } @{ $c->{fields} // [] } );
        }
        # A CLASS'S CONSTRUCTOR (its record's `constructor`, K::new) is
        # perl's to make from the class declaration: emitted, it was a sub
        # over the construction nodes.
        $owned{$_} = 1 for grep { defined } map { $_->@{qw(constructor init_fields)} }
            grep { ref $_ eq 'HASH' } values $sub_meta->%*;
        # A SUB FROM A FOLLOWED MODULE (its wire entry names the module) is
        # the module's to define: the source's `use` loads it.
        $owned{$_} = 1 for grep { ref $all_methods->{$_} eq 'HASH'
                                  && defined $all_methods->{$_}{module} }
                           keys $all_methods->%*;
        # (and the bodies its file-level code lifts, which `use` runs)
        $owned{$_} = 1 for grep { /::__FILE__::__(?:ANON|SORTCMP|SUBSTREPL)__:/ } keys $all_methods->%*;
        # AND WHAT THOSE GRAPHS LIFT: an anon or `my sub` body is keyed
        # under the graph it was lifted from, and reads that file's lexicals
        # by name, which this file does not declare. The loaded module
        # defines it; emitted here it was a dead sub over a stray `my`.
        if (%owned) {
            my $lifted = join '|', map { quotemeta } keys %owned;
            # A sort comparator or s///e replacement body is lifted the same
            # way, under its own marker.
            $owned{$_} = 1 for grep { /\A(?:$lifted)::__(?:ANON|SORTCMP|SUBSTREPL)__:/ }
                keys $all_methods->%*;
        }
        my %cls = map { $_->{name} => $_ }
                  grep { ref $_ eq 'HASH' && $_->{is_class} && defined $_->{name}
                         && !$_->{external} }
                  values $sub_meta->%*;
        return ('', \%owned) unless %cls;

        my (@order, %placed);
        my $place; $place = sub ($name) {
            return if $placed{$name}++;
            my $parent = ( $cls{$name}{parents} // [] )->[0];
            $place->($parent) if defined $parent && $cls{$parent};
            push @order, $name;
        };
        $place->($_) for sort keys %cls;

        my $text = "use feature 'class';\nno warnings 'experimental::class';\n";
        for my $name (@order) {
            my $c = $cls{$name};
            my $body = '';
            for my $f (sort { ($a->{fieldix} // 0) <=> ($b->{fieldix} // 0) }
                       ($c->{fields} // [])->@*) {
                my $decl = "field $f->{name}";
                # `:param` BARE when its name is the field's own, as the
                # source writes it; `:reader` rather than the accessor it
                # synthesizes (skipped below) -- chalk reads the attributes.
                $decl .= defined $f->{param_name}
                         && $f->{param_name} ne substr($f->{name}, 1)
                    ? " :param($f->{param_name})" : ' :param'
                    if $f->{is_param};
                $decl .= ' :reader' if $f->{is_reader};
                if ($f->{default_unmodeled}) {
                    $gap = "GAP: the default of field `$f->{name}` in class $name"
                         . " is not a constant, and the wire does not carry it\n";
                    return (undef);
                }
                if ($f->{has_default} && defined $f->{default_ref}) {
                    my $key = $f->{default_ref};
                    $owned{$key} = 1;
                    my $v = eval { $self->_render_graph_value($key,
                                       $all_methods->{$key} // {}) };
                    unless (defined $v) { $gap = $@ || "failed to render $key"; return (undef) }
                    $decl .= " = $v";
                }
                $body .= "$decl;\n";
            }
            for my $key (($c->{adjusts} // [])->@*) {
                $owned{$key} = 1;
                my $b = eval { $self->_render_graph_body($key,
                                   $all_methods->{$key} // {}) };
                unless (defined $b) { $gap = $@ || "failed to render $key"; return (undef) }
                $body .= "ADJUST {\n" . _indent($b) . "}\n";
            }
            # A `:reader` field's accessor is the attribute's, not written out.
            my %reader = map { (substr($_->{name}, 1) => 1) }
                         grep { $_->{is_reader} } ($c->{fields} // [])->@*;
            # IN THE SOURCE'S ORDER, by the line each was declared on; the
            # name only breaks a tie.
            my $mline = $c->{method_lines} // {};
            for my $m (sort { ($mline->{$a} // 1e9) <=> ($mline->{$b} // 1e9) || $a cmp $b }
                        keys(($c->{methods} // {})->%*)) {
                my $key = $c->{methods}{$m};
                $owned{$key} = 1;
                next if $reader{$m};
                my $b = eval { $self->_render_graph_body($key,
                                   $all_methods->{$key} // {}) };
                unless (defined $b) { $gap = $@ || "failed to render $key"; return (undef) }
                # ITS CLOSURES FIRST, made afresh on each call, so each closes
                # over the instance and the parameters this call has.
                $owned{$_} = 1 for grep { /\A\Q$key\E::__ANON__:/ } keys %closure_var;
                my $cl = eval { $self->_closures_for($key) };
                unless (defined $cl) { $gap = $@ || "failed to render $key"; return (undef) }
                $b = $cl . $b;
                my $sig = $self->_signature_for($key, $all_methods->{$key} // {});
                $body .= "method $m$sig {\n" . _indent($b) . "}\n";
            }
            # A PLAIN SUB DECLARED IN THE CLASS BLOCK goes back in it, by its
            # short name. Outside, fully qualified, it is the same sub to perl
            # and a top-level one to a reader of the source.
            my $sline = sub ($s) { my $r = $c->{subs}{$s}; ref $r eq 'HASH' ? $r->{line} // 1e9 : 1e9 };
            for my $s (sort { $sline->($a) <=> $sline->($b) || $a cmp $b }
                        keys(($c->{subs} // {})->%*)) {
                my $rec = $c->{subs}{$s};
                my $key = ref $rec eq 'HASH' ? $rec->{graph} : $rec;
                next unless defined $key && $all_methods->{$key};
                $owned{$key} = 1;
                my $sub = eval { $self->_emit_sub($key, $all_methods->{$key}) };
                unless (defined $sub) { $gap = $@ || "failed to render $key"; return (undef) }
                $sub =~ s/\Asub \Q$key\E\b/sub $s/;
                $body .= $sub;
            }
            my $isa = ( $c->{parents} // [] )->@* ? " :isa($c->{parents}[0])" : '';
            $text .= "$CLASS_PLACEHOLDER$name$CLASS_PLACEHOLDER\n";
            $class_parts{$name} = { open => "class $name$isa {\n", body => _indent($body) };
        }
        return ($text, \%owned);
    }

    # The first PackageMark for the package a qualified name (`%P::X`) is in,
    # or undef.
    method _package_mark_for ($spelled) {
        my ($pkg) = $spelled =~ /\A[\$\@%](.+)::[^:]+\z/ or return undef;
        for my $m ($self->_nodes_in_order) {
            next unless ($m->{op} // '') eq 'PackageMark';
            return $m->{id} if (($m->{fields} // {})->{package} // '') eq $pkg;
        }
        return undef;
    }

    # _place_package_regions($text) -> the program body with each region of
    # statements that ran in another package enclosed where it ran.
    #
    # A CLASS OR PACKAGE BLOCK'S OWN STATEMENTS -- `our %X = ...` in a class
    # body -- were emitted at file level in main, so every such variable was
    # spelled fully qualified: `%Chalk::IR::NodeFactory::STATEMENT_EFFECT_OPS
    # = (...)`. Correct Perl, but chalk's grammar has no package-qualified
    # aggregate, and chalk's perl-recognize-phase5.t, reading lib/ as source,
    # rejected the module. The producer marks where the package changes
    # (PackageMark); here a region in a class this file declares becomes that
    # class's block, at that point -- its fields and methods, then the
    # statements -- and any other becomes `package P { ... }`. Inside, the
    # package's own variables are spelled bare and declared `our`.
    #
    # AT THE POINT IT RAN, not with the classes above everything: the
    # statements may read file-level code that runs before them.
    method _place_package_regions ($text) {
        %placed_class = ();
        return $text unless index($text, $PKG_SENTINEL) >= 0;
        my @parts = split /^\Q$PKG_SENTINEL\E([^\x00\n]+)\Q$PKG_SENTINEL\E\n/m, $text;
        my $out = shift @parts;
        while (@parts) {
            my ($pkg, $region) = splice @parts, 0, 2;
            $region //= '';
            if ($pkg eq 'main' || !length $region) { $out .= $region; next }

            # THE PACKAGE'S OWN VARIABLES, bare, each declared once. The sigil
            # declared is the variable's: `$X{k}` is %X, `$X[0]` and `$#X`
            # are @X.
            my %our;
            $region =~ s{(\$\#|[\$\@%])\Q$pkg\E::([A-Za-z_]\w*)(?=(\s*[\[\{])?)}{
                my ($sig, $name, $sub) = ($1, $2, $3 // '');
                my $decl = $sig eq '$#' ? '@'
                         : $sig eq '$'  ? ($sub =~ /\[/ ? '@' : $sub =~ /\{/ ? '%' : '$')
                         : $sig eq '@'  ? ($sub =~ /\{/ ? '%' : '@')
                         : '%';
                $our{"$decl$name"} = 1;
                "$sig$name";
            }ge;
            my $decls = join '', map { "our $_;\n" } sort keys %our;

            if ($class_parts{$pkg} && !$placed_class{$pkg}++) {
                $out .= $class_parts{$pkg}{open}
                      . "$CLASS_PLACEHOLDER$pkg$CLASS_PLACEHOLDER BODY\n"
                      . $decls . $region . "}\n";
            }
            else {
                $out .= "package $pkg {\n" . $decls . $region . "}\n";
            }
        }
        return $out;
    }

    # _module_file_lexical($node) -> true for a LexicalAccess of a followed
    # module's file lexical (B::SoN's `file` its path; 1 is the program's).
    sub _module_file_lexical ($n) {
        return 0 unless ( $n->{op} // '' ) eq 'LexicalAccess';
        my $f = ( $n->{fields} // {} )->{file};
        return $f && $f ne '1' ? 1 : 0;
    }

    # A BEGIN or END block: the same body rendering as a sub, under the phase
    # keyword instead of a name.
    # `use Module LIST` / `no Module LIST` for a BEGIN block that is exactly
    # what perl lowers one to -- `require "Module.pm"`, then Module->import
    # (or unimport) with constant arguments, or the require alone for
    # `use Module ()` -- else undef. The same program either way; chalk reads
    # its lib/ as source and looks for the statement.
    method _use_statement ($effects, $by) {
        my ($req, $imp, @rest) = $effects->@*;
        return undef if @rest || !$req || ($req->{op} // '') ne 'Call'
            || (($req->{fields} // {})->{name} // '') ne 'require';
        my $path = $by->{ ($req->{inputs} // [])->[0] // -1 } // {};
        return undef unless ($path->{op} // '') eq 'Constant'
            && ((($path->{fields} // {})->{value} // '') =~ m{\A([\w/]+)\.pm\z});
        (my $module = $1) =~ s{/}{::}g;
        return "use $module ();\n" unless $imp;

        my $f = $imp->{fields} // {};
        return undef unless ($imp->{op} // '') eq 'Call'
            && ($f->{dispatch_kind} // '') eq 'method'
            && ($f->{name} // '') =~ /\A(un)?import\z/;
        my $word = $1 ? 'no' : 'use';
        my ($class, @args) = map { $by->{$_} // {} } ($imp->{inputs} // [])->@*;
        return undef unless ($class->{op} // '') eq 'Constant'
            && (($class->{fields} // {})->{value} // '') eq $module;
        return undef if grep { ($_->{op} // '') ne 'Constant'
            || (($_->{fields} // {})->{const_type} // '') !~ /\A(?:string|integer|number)\z/ } @args;
        return sprintf("%s %s%s;\n", $word, $module,
            @args ? ' ' . join(', ', map { $self->_constant($_) } @args) : '');
    }

    # _constants_named($graph) -> the names that a `use constant` in this block gives:
    # the first argument, or each key of a hash.
    sub _constants_named ($graph) {
        my %by = map { $_->{id} => $_ } ( $graph->{nodes} // [] )->@*;
        my @names;
        for my $call ( grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'import' } values %by ) {
            my ( $class, $first ) = map { $by{$_} // {} } ( $call->{inputs} // [] )->@*;
            next unless $first && ( ( $class->{fields} // {} )->{value} // '' ) eq 'constant';
            my @key = $first;
            if ( $first->{op} eq 'HashLiteral' ) {
                my @in = ( $first->{inputs} // [] )->@*;
                @key = map { $by{ $in[ 2 * $_ ] } // {} } 0 .. $#in / 2;
            }
            push @names, map { ( $_->{fields} // {} )->{value} // () } grep { ( $_->{op} // '' ) eq 'Constant' } @key;
        }
        return @names;
    }

    method _emit_phase_block ($phase, $graph) {
        # `use VERSION` IS A BEGIN BLOCK WHOSE ONE EFFECT IS `require VERSION`
        # -- and it is more than that require: it turns on the version's
        # feature bundle (strict, warnings, say, module_true, ...), which the
        # optree records as hints rather than as ops. Spelled as the bare
        # require it checks the version and drops the bundle; a module ending
        # in a class then "did not return a true value" (chalk's lib/: 77
        # modules). The emission opens with $TARGET_BUNDLE, so a version at or
        # below it is already said and drops out; a higher one stays a `use`.
        if ($phase eq 'BEGIN') {
            my @n = ($graph->{nodes} // [])->@*;
            my %by = map { $_->{id} => $_ } @n;
            my @effects = grep { defined $_->{control_in}
                                 && ($_->{op} // '') ne 'Return' } @n;
            if (@effects == 1 && ($effects[0]{op} // '') eq 'Call'
                && (($effects[0]{fields} // {})->{name} // '') eq 'require') {
                my $v = $by{ ($effects[0]{inputs} // [])->[0] // -1 } // {};
                my $f = $v->{fields} // {};
                if (($v->{op} // '') eq 'Constant'
                    && ($f->{const_type} // '') =~ /\A(?:number|integer)\z/
                    && ($f->{value} // '') =~ /\A\d+(?:\.\d+)?\z/) {
                    return '' if version->parse($f->{value})
                                 <= version->parse($TARGET_BUNDLE);
                    return "use $f->{value};\n";
                }
            }
            my $use = $self->_use_statement(\@effects, \%by);
            return $use if defined $use;
        }
        return sprintf("%s {\n%s}\n", $phase,
            $self->_render_graph_body("main::__$phase", $graph));
    }

    # _declare_undeclared($text) -> $text with a `my` for every lexical it names
    # and never declares.
    #
    # EVERY EMISSION RUNS UNDER STRICT (see $TARGET_BUNDLE), and some lexicals
    # reach the text with no `my` at all -- a slot spelled by name where the
    # source declared it inside an expression (`open(my $fh, ...)` emits
    # `open($fh, ...)`), a renderer temporary assigned before any statement
    # declares it. Without strict each silently became ONE package global;
    # declared once at the top of its graph it becomes one lexical instead,
    # which is never less right than what ran before.
    #
    # Only names this graph owns: its own pad variables (LexicalAccess) and the
    # renderer's numbered temporaries. `$self` is a method's, not ours; a
    # capture cell or a file lexical shared with a named sub is declared once
    # above every sub (_emit_cell_declarations), and a second `my` here would
    # be a different variable.
    method _declare_undeclared ($text) {
        my %names;
        for my $n ($self->_nodes_in_order) {
            my $op = $n->{op} // '';
            # A NAMED PAD AGGREGATE is the variable too: `my %h; $h{k} = ...`
            # reaches here as a HashLiteral carrying `%h`, not a LexicalAccess.
            next unless $op eq 'LexicalAccess'
                || ($op =~ /\A(?:Array|Hash)Literal\z/
                    && !$self->_agg_is_package($n));
            my $f = $n->{fields} // {};
            my $v = ($f->{sigil} // '') . ($f->{symbol} // '');
            $names{$v} = 1 if $v =~ /\A[\$\@%][A-Za-z]\w*\z/;
        }
        my %temps;
        # AN ELEMENT NAMES ITS AGGREGATE: `$stale3{a}` is `%stale3`, and read
        # as `$stale3` it declared a stray scalar beside the hash.
        while ( $text =~ /([\$\@%])((?:phi|eff|stale|ret|latch|exit|inv)\d+)\b(?!_)(?=(\s*[\[{])?)/g ) {
            my ( $sg, $name, $sub ) = ( $1, $2, $3 );
            my $v = ( $sg eq '$' && defined $sub ? ( $sub =~ /\{/ ? '%' : '@' ) : $sg ) . $name;
            $temps{$v} = $names{$v} = 1;
        }
        # A CLASS BODY'S, that is -- a method's, an ADJUST's: a plain sub's
        # `$self` is its own lexical.
        delete $names{'$self'} unless do {
            my ($pkg, $short) = ($current_sub // '') =~ /\A(.*)::([^:]+)\z/;
            my $s = defined $short
                ? ((($sub_meta->{$pkg} // {})->{subs} // {})->{$short}) : undef;
            ref $s eq 'HASH' && ($s->{graph} // '') eq $current_sub;
        };
        delete @names{ keys %cell_slots };
        # A signature's parameters are declared by the signature.
        if (my $sig = $self->_signature_of($current_sub)) {
            delete @names{ map { $_->{name} } ($sig->{params} // [])->@* };
        }
        return $text unless %names;

        my %declared;
        $declared{$1} = 1 while $text =~ /\bmy\s+([\$\@%]\w+)/g;
        while ($text =~ /\bmy\s*\(([^)]*)\)/g) {
            $declared{$_} = 1 for $1 =~ /([\$\@%]\w+)/g;
        }
        # USED, BY ANY SPELLING: an aggregate is read through its elements --
        # `%h` as `$h{k}` or `@h{...}`, `@a` as `$a[0]` or `$#a`.
        my $used = sub ($v) {
            my ($sigil, $id) = $v =~ /\A(.)(.*)\z/;
            return $text =~ /\Q$v\E\b/ if $sigil eq '$';
            return $text =~ /(?:%\Q$id\E\b|[\$\@]\Q$id\E\s*\{)/ if $sigil eq '%';
            return $text =~ /(?:\@\Q$id\E\b|[\$\@]\Q$id\E\s*\[|\$#\Q$id\E\b)/;
        };
        my @missing = grep { !$declared{$_} && $used->($_) } sort keys %names;

        # A TEMPORARY DECLARED DEEPER THAN IT IS READ. A value bound on one arm
        # of a branch and read after the join -- `if ($a) { my $eff6 = c() }
        # return ($a && $eff6)` -- is out of scope at the read. Its `my` moves
        # to the top and the assignment stays where it is. Only the
        # renderer's own temporaries: a source lexical keeps its scope. The
        # renderer opens a block at the end of a line and closes one at the
        # start of one, so the open blocks at a line are its scope -- and a
        # use outside the declaring block, shallower OR in a sibling arm
        # (base/rs.t), is out of scope.
        my @lines = split /\n/, $text, -1;
        my (%decl_scope, %decl_line, %escapes);
        # A SOURCE SCALAR TOO, when a bare `my $so;` left no node: the first
        # store became its `my`, inside the arm that made it -- and a read
        # after the branch was undeclared. Hoisted, every `my` of the name
        # goes: two sibling-block lexicals of one name become one variable,
        # which no read can tell apart.
        my %hoistable = (%temps, map { $_ => 1 } grep { /\A\$/ } keys %names);
        # A SOURCE SCALAR READ BEFORE ITS FIRST STORE: a bare `my $x;` left
        # no node, so the store that declares it can follow a read --
        # `f($x); $x = 3` emitted `f($x); my $x = 3`. Read in the same block
        # as that store, its `my` moves up to the read's line, so a loop body
        # still gets a fresh variable each pass; read anywhere else, it is
        # hoisted to the top like an escaping one.
        my (%first_use, %early);
        my ($next_block, @open) = (0);
        for my $i (0 .. $#lines) {
            my $l = $lines[$i];
            pop @open if $l =~ /\A\s*\}/;
            my $scope = join '/', @open;
            for my $t (sort keys %hoistable) {
                next unless $l =~ /\Q$t\E\b(?!_)/;
                # `my ($a, $b)` DECLARES TOO: a list assign pinned in one arm
                # declared both there, and the other arm's was undeclared.
                if (!exists $decl_scope{$t}
                    && $l =~ /\bmy\s+\Q$t\E\b(?!_)|\bmy\s*\([^)]*\Q$t\E\b(?!_)/) {
                    ($decl_scope{$t}, $decl_line{$t}) = ($scope, $i);
                    if (my $u = $first_use{$t}) {
                        if ($u->[0] eq $scope) { $early{$t} = $u->[1] }
                        else                   { $escapes{$t} = 1 }
                    }
                    next;
                }
                $first_use{$t} //= [$scope, $i]
                    if !exists $decl_scope{$t} && $names{$t} && !$temps{$t}
                    && $l !~ /\bmy\s*\([^)]*\Q$t\E\b(?!_)/;
                next unless exists $decl_scope{$t};
                my $d = $decl_scope{$t};
                $escapes{$t} = 1
                    unless $d eq '' || $scope eq $d || index("$scope/", "$d/") == 0;
            }
            push @open, ++$next_block if $l =~ /\{\s*\z/;
        }
        my @hoist = sort keys %escapes;
        my %hoisted = map { $_ => 1 } @hoist;
        for my $t (@hoist) {
            for my $i (grep { $lines[$_] =~ /\bmy\s+\Q$t\E\b(?!_)/ } 0 .. $#lines) {
                $lines[$i] =~ s/\bmy\s+(\Q$t\E\b)(?!_)/$1/;
                $lines[$i] = '' if $lines[$i] =~ /\A\s*\Q$t\E\s*;\s*\z/;
            }
            # A LIST DECLARATION loses its `my` whole, so every name in it is
            # hoisted with the one that escaped.
            for my $i (grep { $lines[$_] =~ /\bmy\s*\([^)]*\Q$t\E\b(?!_)/ } 0 .. $#lines) {
                $lines[$i] =~ s/\bmy\s*(\([^)]*\Q$t\E\b(?!_)[^)]*\))/$1/;
                my ($list) = $lines[$i] =~ /\(([^)]*\Q$t\E\b(?!_)[^)]*)\)/;
                $hoisted{$_}++ or push @hoist, $_ for ($list // '') =~ /([\$\@%]\w+)/g;
                $lines[$i] = '' if $lines[$i] =~ /\A\s*\([^)]*\)\s*;\s*\z/;
            }
        }
        my @early = grep { !$escapes{$_} } sort keys %early;
        for my $t (@early) {
            $lines[ $decl_line{$t} ] =~ s/\bmy\s+(\Q$t\E\b)(?!_)/$1/;
            $lines[ $early{$t} ] = "my $t;\n$lines[ $early{$t} ]";
        }
        $text = join("\n", @lines) if @hoist || @early;

        my @decl = (@missing, @hoist);
        return $text unless @decl;
        return join('', map { "my $_;\n" } @decl) . $text;
    }

    # One graph's statements, with the renderer's per-graph state saved and
    # restored around it -- node ids and every table keyed on them are local
    # to the graph.
    method _render_graph_body ($name, $graph) {
        return $self->_in_graph($name, $graph,
            sub { $self->_declare_undeclared($self->_slurpy_params($graph)
                                              . $self->_emit_control_chain($graph)) });
    }

    # A SLURPY PARAMETER OUTSIDE A RENDERED SIGNATURE -- an anonymous sub's
    # `sub ($id, @rest)` -- is what perl lowers it to: `my @rest` from the
    # rest of @_, declared first. Its Parameter then reads as the name.
    method _slurpy_params ($graph) {
        return '' if $self->_signature_of($current_sub);
        my $text = '';
        for my $n (sort { ($a->{fields}{index} // 0) <=> ($b->{fields}{index} // 0) }
                   grep { ($_->{op} // '') eq 'Parameter'
                          && (($_->{fields} // {})->{sigil} // '$') ne '$' }
                   ($graph->{nodes} // [])->@*) {
            my $f = $n->{fields};
            die "GAP: a slurpy Parameter with no name is not yet rendered\n"
                unless ($f->{name} // '') =~ /\A[\@%]\w+\z/;
            $text .= sprintf("my %s = \@_[%d .. \$#_];\n", $f->{name}, $f->{index} // 0);
        }
        return $text;
    }

    # A graph whose job is ONE VALUE -- a field's default initialiser --
    # rendered as the expression its Return carries, not as statements.
    method _render_graph_value ($name, $graph) {
        return $self->_in_graph($name, $graph, sub {
            my ($ret) = grep { ($_->{op} // '') eq 'Return' }
                         ($graph->{nodes} // [])->@*;
            die "GAP: a value graph with no Return is not yet rendered\n"
                unless $ret && ($ret->{inputs} // [])->@*;
            $self->_expr($ret->{inputs}[0]);
        });
    }

    # Run $code with the renderer's per-graph state switched to $graph, and
    # put the enclosing graph's state back afterwards, error or not.
    method _in_graph ($name, $graph, $code) {
        my $save_nodes = $nodes;
        my %save_rendered = %rendered;
        # NODE IDS ARE PER-SUB, so the bindings are too -- node 3 in one sub is
        # a different node from node 3 in another. Carrying them over emitted
        # `my shift(@_) = shift(@_)`, the caller's binding read as this sub's.
        my %save_bound = %bound;
        my %save_after = %after_effect;
        my %save_top   = %loop_top_bind;
        my %save_ptn   = %pass_top_node;
        my %save_region = %after_region;
        my %save_hoist = %hoisted;
        my %save_declared = %pad_declared;
        my %save_mem   = %mem_cache;
        my %save_inline = %inline_return;
        my %save_spine = %spine_memo;
        my $save_sub = $current_sub;
        $current_sub = $name;
        $nodes = { map { $_->{id} => $_ } ($graph->{nodes} // [])->@* };
        %rendered = ();
        %bound    = ();
        %alias_refs = ();
        %after_effect = ();
        %loop_top_bind = ();
        %pass_top_node = ();
        %after_region = ();
        %hoisted  = ();
        %pad_declared = ();
        %mem_cache = ();
        %inline_return = ();
        %subst_count_var = ();
        %spine_memo = ();

        my $body = eval { $code->() };
        my $err = $@;
        $current_sub = $save_sub;
        $nodes = $save_nodes;
        %rendered = %save_rendered;
        %bound    = %save_bound;
        %after_effect = %save_after;
        %loop_top_bind = %save_top;
        %pass_top_node = %save_ptn;
        %after_region = %save_region;
        %hoisted  = %save_hoist;
        %pad_declared = %save_declared;
        %mem_cache = %save_mem;
        %inline_return = %save_inline;
        %spine_memo = %save_spine;
        die $err unless defined $body;
        return $body;
    }

    # THE CONTROL CHAIN IS THE STATEMENT ORDER. Measured: `control_in` is a
    # total order over effects, with pure values hanging off it as a DAG. So
    # there is no scheduling pass -- walk the chain, and emit each effect's
    # operand tree as an expression.
    method _emit_control_chain ($graph) {
        # CONTROL FLOWS BY TWO MECHANISMS and the index must see both.
        # An EFFECT names its predecessor in `control_in`; a CFG node names
        # its predecessor as a DATA input -- measured, a Proj carries
        # inputs=[If] with control_in absent, and a Region carries
        # inputs=[arm, arm]. Indexing only control_in found an If with "0 Proj
        # arms", because the Projs hang off the data edge.
        my %next_of;
        my %is_cfg = map { $_ => 1 } qw(Proj Region);
        for my $n (($graph->{nodes} // [])->@*) {
            my $ci = $n->{control_in};
            push $next_of{$ci}->@*, $n if defined $ci;
            next unless $is_cfg{ $n->{op} };
            push $next_of{$_}->@*, $n for (($n->{inputs} // [])->@*);
        }

        $self->_split_rebound_aggregates;

        my ($start) = grep { $_->{op} eq 'Start' } $self->_nodes_in_order;
        die "no Start node\n" unless $start;

        # AN EFFECT IS RUN ONCE, AND ITS VALUE IS READ, NOT RE-RUN. A node on
        # the control chain happens where the chain puts it; inlining it again
        # at a use runs it a SECOND time. Measured on `sub foo { my $s = shift }`:
        #
        #     sub foo { shift(@_); return (shift(@_) + 1) }
        #
        # two shifts off a one-element @_, so the answer was 1 instead of 42.
        # The `Return` case of this was already special-cased; the general one
        # is any effect whose value another node reads.
        #
        # SSA HAS NO NAME FOR IT, so the emitter makes one: the effect is bound
        # at its chain position and every read renders the variable. That is
        # the same device _emit_loop uses for a Phi, and for the same reason --
        # Perl needs a place to put a value that SSA keeps in an edge.
        #
        # ONLY WHEN SOMETHING READS IT. An effect nobody reads stays a bare
        # statement, so the common case emits exactly as before.
        my %reads;
        for my $n ($self->_nodes_in_order) {
            # A CFG NODE NAMES CONTROL AS A DATA INPUT, not a value. Proj and
            # Region take only predecessors; an If takes [predecessor,
            # condition] and a Loop takes [predecessor] -- measured on
            # base/if.t, `If(11) in=[9,10]` where 9 is the EntryWrite it
            # follows. Counting input 0 bound that effect and then asked for
            # an `EntryWrite` as an expression.
            #
            # _emit_if already reads inputs[1] for the condition, so the
            # condition is still counted; only the control edge is skipped.
            my $cfg = ($n->{op} // '');
            if ($cfg =~ /\A(?:Proj|Region|Loop)\z/) { next }

            # A MEMORY PHI MERGES CHAINS, NOT VALUES. Where a branch stores on
            # both arms the two memory chains join, and every input is an
            # effect -- measured on base/num.t, `Phi(603) in=[577,591]` with
            # both an EntryWrite. Counting those bound the writes and then
            # asked for an `EntryWrite` as an expression.
            #
            # A VALUE Phi still counts, which is what makes a loop-carried
            # variable work; _is_memory is what separates them.
            # A MERGE OF A MEMORY POINT AND A VALUE THAT IS READ AS A VALUE is
            # a value: a Delete and an allocation, passed as an argument.
            next if $cfg eq 'Phi' && $self->_is_memory($n->{id})
                && !$self->_read_as_value($n->{id});
            if ($cfg eq 'If') {
                my @cin = ($n->{inputs} // [])->@*;
                $reads{ $cin[1] }++ if @cin > 1;
                next;
            }

            # A MEMORY EDGE IN THE LAST POSITION IS NOT A READ. Counting one
            # binds the effect it names, and something then tries to render
            # that effect as a value -- measured, `EntryDef $main::"` carries
            # inputs=[Assign] purely to order the read of `$"` against an
            # element store, and counting it asked for `Assign` as an
            # expression.
            #
            # ONLY THE NODES THE PRODUCER GIVES ONE. Asking "is the last input
            # a memory node" of EVERY node is too broad: a Coerce over a
            # `shift` has exactly that shape and its one input IS the value.
            # These are the kinds that take a memory edge, from the producer.
            my @in = ($n->{inputs} // [])->@*;
            # A CALL SAYS WHETHER IT HAS ONE (memory_input): a `shift` passed
            # as its last argument is a memory point too, and is an argument.
            pop @in if defined $self->_mem_input($n);

            $reads{$_}++ for @in;
        }
        for my $id (sort { $a <=> $b } keys %reads) {
            my $n = $nodes->{$id} or next;
            next unless defined $n->{control_in};
            next if ($n->{op} // '') =~ /\A(?:Proj|Region|Loop|If|Start)\z/;
            # A PINNED NAMED AGGREGATE IS ITS OWN NAME: the chain emits its
            # `my @a = (...)` and every read spells `@a`.
            next if $self->_is_pinned_aggregate($n);

            # THE BINDING MUST NOT IMPOSE A CONTEXT. `my $x = readline(FH)`
            # reads ONE line; the same call in list context reads them all,
            # and the graph says which -- measured, `my @got = <R>` gives the
            # readline Call stamp=List feeding an ArrayLiteral. Binding it to
            # a scalar silently dropped every line after the first.
            #
            # A CALL SAYS SO DIRECTLY, in `want`: the context perl compiled the
            # call in is the fact, whatever type its stamp gives the result.
            # (`caller`: the context its own caller hands on -- none the
            # walk knows, as no `want` was before it was said)
            my $want = ($n->{fields} // {})->{want} // '';
            $want = '' if $want eq 'caller';
            # A CALL'S RECORDED CONTEXT OUTRANKS ITS STAMP. A sub returning
            # `$r->@*` is stamped List, and `my $n = items(...)` in scalar
            # context bound it to an ARRAY temporary -- which ran the call in
            # list context and gave the elements where perl gives the count.
            my $is_call = ($n->{op} // '') eq 'Call';
            # A CALL IN THE CALLER'S CONTEXT, RETURNED AT ONCE, IS NOT BOUND:
            # a temporary has one context, and the call has whichever the
            # caller gives. `my $eff = $self->walk_all(...); return $eff` gave
            # a list caller the last element (chalk's Context::leaves). Read
            # only by the Return that follows it, it is spelled in that
            # `return`, where perl ran it.
            if ($is_call && $want eq '') {
                # A Region or Loop names it as a predecessor, not a value.
                # NOR DOES A MERGE OF MEMORY read its value: it says what ran.
                my @readers = grep {
                    ($_->{op} // '') !~ /\A(?:Region|Loop|Proj|If)\z/
                    && !($_->{fields} // {})->{memory}
                    && grep { defined && $_ == $id } ($_->{inputs} // [])->@*
                } $self->_nodes_in_order;
                # SO IS ONE AN ARM ENDS ON, merged at a join the function's
                # Return follows at once: the arm returns it there itself
                # (_join_phis), and the path has nothing after it to skip.
                # EXITS MERGE TWO AT A TIME: an inner merge read only by the
                # outer exit merge (its region an input of the outer's) is
                # an exit merge as well.
                my $exit_merge;
                $exit_merge = sub ($p, $ctrl = $id, $seen = {}) {
                    return 0 unless ($p->{op} // '') eq 'Phi' && !$seen->{ $p->{id} }++;
                    my $r = $nodes->{ ($p->{fields} // {})->{region} // -1 } // {};
                    return 0 unless ($r->{op} // '') eq 'Region'
                        && grep { defined && $_ == $ctrl } ($r->{inputs} // [])->@*;
                    return 1 if grep { ($_->{op} // '') eq 'Return'
                        && ($_->{control_in} // -1) == $r->{id}
                        && grep { defined && $_ == $p->{id} } ($_->{inputs} // [])->@*
                    } $self->_nodes_in_order;
                    my @up = grep { !($_->{fields} // {})->{memory} && grep { defined && $_ == $p->{id} } ($_->{inputs} // [])->@* }
                        $self->_nodes_in_order;
                    return @up && !grep { !$exit_merge->($_, $r->{id}, { %$seen }) } @up;   # per path: a shared set made order matter
                };
                if (@readers && !grep { !( ( ($_->{op} // '') eq 'Return'
                            && ($_->{control_in} // -1) == $id )
                        || $exit_merge->($_) ) } @readers) {
                    $inline_return{$id} = 1;
                    next;
                }
                # ...ELSE A CALL OF AN UNKNOWN CALLEE has no temporary of its
                # context: `return $w ? $x : $o->m` bound $o->m to a `$eff`,
                # one element for m's () (the producer lowers it; chalk keeps
                # its count).
                die "GAP: a call of an unknown callee made in the caller's context, read other than by the exit, is not yet deparsed\n"
                    if (($n->{fields} // {})->{dispatch_kind} // '') =~ /\A(?:indirect|method|dynamic_method)\z/
                    && (($n->{fields} // {})->{want} // '') eq 'caller';
            }
            # AN :lvalue CALL A STORE IS THROUGH -- `slot() = 42` -- is spelled
            # where that Assign stands, its target, as perl runs it: bound to
            # a temporary, the store went into the temporary (audit 3: the
            # call is on the chain now, corpus 398). It is the Assign's only
            # reader, and the Assign follows it.
            if ($is_call && (($n->{fields} // {})->{dispatch_kind} // '') eq 'direct') {
                my @readers = grep { grep { defined && $_ == $id } ($_->{inputs} // [])->@* } $self->_nodes_in_order;
                if (@readers == 1 && ($readers[0]{op} // '') eq 'Assign' && ($readers[0]{inputs}[0] // -1) == $id
                        && ($readers[0]{control_in} // -1) == $id) {
                    $inline_return{$id} = 1;
                    next;
                }
            }
            # A CONDITIONAL REBIND OF A WHOLE AGGREGATE is that aggregate:
            # `my @e = (1); if ($k) { @e = (0,4) }` is a TernaryExpr stamped
            # Array, and a `$eff` held its count -- `"@e"` printed 2.
            my $agg = defined $self->_rebind_arm($n) ? $n->{stamp} // '' : '';
            if ($agg eq 'Array' || $agg eq 'Hash') {
                $bound{$id} = sprintf('%seff%d', $agg eq 'Array' ? '@' : '%', $id);
                next;
            }
            # A WHOLE ARRAY OR HASH READ THROUGH A REFERENCE, pinned where it
            # stands (it may die), is an aggregate: a `$eff` held its count. A
            # copy, as the read at that version is (keys read inside a block
            # a `local` restores are the keys there).
            # shortcut: `keys %$r` of an undef $r makes it a hash in perl; the
            # copy of an undef reference dies under strict refs instead.
            if (($n->{op} // '') eq 'PostfixDeref' && (my $sg = ($n->{fields} // {})->{sigil} // '') =~ /\A[\@%]\z/) {
                $bound{$id} = sprintf('%seff%d', $sg, $id);
                next;
            }
            # (in its caller's context any call is stamped List: the callee says)
            my $callers = $is_call && ( ( $n->{fields} // {} )->{want} // '' ) eq 'caller';
            $bound{$id} = ( $callers              ? $self->_callee_returns_list($n)
                          : $is_call && $want ne '' ? $want eq 'list'
                          :                         ($n->{stamp} // '') eq 'List' )
                ? sprintf('@eff%d', $id) : sprintf('$eff%d', $id);
            # A SLICE WHOSE SCALARS A LOOP WALKS is bound as references to
            # them: an array of copies would take the loop's stores.
            $alias_refs{$id} = "eff$id"
                if $n->{op} eq 'Slice' && ( $n->{fields} // {} )->{vivify} && grep { $_->{op} eq 'AliasList' && $_->{inputs}[0] == $id } $self->_nodes_in_order;
        }

        my ( @local_saves, @late_saves );
        # A `local` RESTORE READS AN EARLIER VALUE OF THE SAME NAME, and a
        # package variable has only one spelling. `local $v = "inner"` in a sub
        # produces
        #
        #     4 EntryWrite(EntryDef $v, Constant "inner", MemStart)
        #     6 EntryDef $v  in=[MemStart]          <- the value ON ENTRY
        #     7 EntryWrite(EntryDef $v, 6, Call)    <- the restore
        #
        # which is the right graph -- node 6 reads at the PRE-local memory
        # version. But `$main::v` is all the deparser can spell for a read, so
        # the restore emitted `$main::v = $main::v`, a no-op, and the outer
        # value stayed clobbered.
        #
        # perl's savestack is a TEMPORARY, and that is the spelling: bind the
        # read where it happens and assign the temporary back.
        #
        #     my $saved = $v; $v = "inner"; show(); $v = $saved;
        #
        # KEYED ON "same name, earlier memory version", not on the op kinds
        # alone: an EntryWrite whose VALUE is an EntryDef for the variable it
        # WRITES is a self-assignment unless the read is pinned, and that is
        # exactly the restore shape. An ordinary `$a = $b` names two different
        # variables and is untouched.
        for my $n (sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order) {
            next unless ( $n->{op} // '' ) eq 'EntryWrite';
            my @in = ( $n->{inputs} // [] )->@*;
            next unless @in >= 2;
            my ( $slot, $val ) = ( $nodes->{ $in[0] }, $nodes->{ $in[1] } );
            next unless $slot && $val;

            # A GLOB LOCAL SAVES A REF TO THE SLOT, so the value is
            # `Ref(EntryDef)` rather than the EntryDef itself -- `local *v`
            # rebinds the slot, and only a reference to the OLD one can point
            # the name back at it. Look through the Ref to find the read that
            # needs binding; without this the restore emitted
            # `*main::v = \($main::v)`, which re-reads the slot the local just
            # replaced and rebinds it to itself.
            my $ref;
            if ( ( $val->{op} // '' ) eq 'Ref' ) {
                my $inner = $nodes->{ ( $val->{inputs} // [] )->[0] // -1 };
                # AN AGGREGATE'S SAVE is taken at its swap (see EntryWrite).
                next if $inner && ( ( $inner->{fields} // {} )->{sigil} // '' ) =~ /\A[\@%]\z/;
                ( $ref, $val ) = ( $val, $inner ) if $inner;
            }
            next unless ( $val->{op} // '' ) eq 'EntryDef';

            my $sf = $slot->{fields} // {};
            my $vf = $val->{fields}  // {};
            next unless defined $sf->{symbol} && defined $vf->{symbol};
            next unless $sf->{symbol} eq $vf->{symbol}
                     && ( $sf->{package} // '' ) eq ( $vf->{package} // '' )
                     && ( $sf->{sigil}   // '' ) eq ( $vf->{sigil}   // '' );

            # The read must observe an EARLIER memory version, which is what
            # makes it a saved value rather than the slot itself. A bare
            # EntryDef with no memory input is the slot, not a read of it.
            next unless ( $val->{inputs} // [] )->@*;

            # EMITTED AS A PROLOGUE, not from the chain. The read has no
            # control_in -- a read is not an effect -- so the chain walker
            # never reaches it, and %bound alone left `$saved6` used and
            # undeclared. A `local` save reads the value ON ENTRY, so the top
            # of the sub is exactly where it belongs.
            next if exists $bound{ $val->{id} };
            # A SCALAR'S `local` (a new scalar bound to the name) SAVES THE
            # SCALAR ITSELF, by reference: an alias to it (`f($x)`'s `$_[0]`)
            # keeps it, and a copy put back would be another scalar -- and the
            # old one, its last reference the glob's, freed under the alias.
            if ( $ref && ( $n->{fields} // {} )->{binds}
                && !defined( ( $nodes->{ ( $val->{inputs} // [] )->[-1] } // {} )->{control_in} )
                && ( ( $nodes->{ ( $val->{inputs} // [] )->[-1] } // {} )->{op} // '' ) ne 'Phi' ) {
                $bound{ $ref->{id} } = sprintf( '$saved%d', $ref->{id} );
                $bound{ $val->{id} } = sprintf( '${$saved%d}', $ref->{id} );
                push @local_saves, [ $ref->{id}, $val->{id} ];
                next;
            }
            $bound{ $val->{id} } = sprintf( '$saved%d', $val->{id} );
            # UNLESS AN EFFECT CAME FIRST: a call may have written the name,
            # and the save reads what it left. `g(); local $c = 5` saved $c
            # above g() and the restore undid g's increment. Such a save is
            # anchored as a stale read is, below.
            my $ver = $nodes->{ ( $val->{inputs} // [] )->[-1] } // {};
            if ( defined $ver->{control_in} || ( $ver->{op} // '' ) eq 'Phi' ) {
                push @late_saves, $val;
                next;
            }
            push @local_saves, $val->{id};
        }

        # SPELLED FROM THE SLOT, not through _expr. The read is ALREADY in
        # %bound by the time this runs, so asking the expression printer for it
        # returns the temporary's own name and emits `my $main::v = $main::v` --
        # which is not even legal (`my` on a package name). The value being
        # saved is the variable, and _slot_name is what spells a variable.
        my $save_prologue = join '', map {
            ref $_ ? sprintf( "my %s = \\%s;\n", $bound{ $_->[0] }, $self->_slot_name( $nodes->{ $_->[1] } ) )
                   : sprintf( "my %s = %s;\n", $bound{$_}, $self->_slot_name( $nodes->{$_} ) )
        } @local_saves;

        # A READ PINNED BEFORE A STORE TO THE SAME NAME NEEDS A TEMPORARY.
        # This is the `local` save rule above, generalised: an EntryDef renders
        # as the variable's NAME, so it reads whatever the variable holds AT THE
        # POINT IT IS SPELLED -- while the node stands for the version its
        # memory input names. When a store to that name lands between the two,
        # the spelling reads the wrong value.
        #
        # The `local` restore is one instance and was keyed on its own shape.
        # `$n++` on a package scalar is another: the increment reads at the
        # pre-store version and the print that consumes it is emitted after the
        # store. Measured on
        #   our $n = 10; print "a ", $n++, "\n"; print "b ", $n++, "\n"
        # the reads spelled `$main::n` and the program printed 11 and 12 for
        # perl's 10 and 11.
        #
        # THE STORE IS FOUND ON THE MEMORY CHAIN, not by op kinds: an
        # EntryWrite naming this variable whose own memory input is the read's
        # version (or any version reachable from it) is a store the read must
        # not see. Bound at the read's version and emitted right after the node
        # that produced it, which is where the value is still correct.
        my %mem_next;
        for my $n ($self->_nodes_in_order) {
            my $m = $self->_mem_input($n) // next;
            next unless $self->_is_memory($m);
            push $mem_next{$m}->@*, $n;
        }
        # A READ THE LOOP RE-READS CANNOT BE CAPTURED ONCE. A `while` or C-style
        # `for` evaluates its condition every pass -- the Loop says so with
        # `bound => 'each'` -- so binding a read it consumes to ONE temporary
        # freezes the condition and the loop never terminates. This is the same
        # defect `_loop_invariant_roots` keys its hoist on, arrived at from the
        # other side: measured on `for ($i = 0; $i <= 3; $i++)`, the emission was
        #
        #     $stale10 = $main::i;
        #     while (($stale10 <= 3)) { ... $main::i = ($stale10 + 1); }
        #
        # which spins forever. A read under a loop is left alone -- it is stale
        # for the reason [[2026-09-26-a-package-scalar-is-not-loop-carried]]
        # describes, and a temporary is the wrong answer to it.
        my %under_loop;
        for my $n ( $self->_nodes_in_order ) {
            next unless ( $n->{op} // '' ) eq 'Loop';
            my ( @queue, %seen ) = ( $n->{id} );
            # Everything the loop's own control reaches, plus every value those
            # nodes read: a condition operand has no control edge of its own.
            for my $c ( $self->_nodes_in_order ) {
                push @queue, $c->{id}
                    if defined $c->{control_in} && $c->{control_in} == $n->{id};
            }
            push @queue, map { $_->{id} }
                grep { ( $_->{op} // '' ) eq 'Proj'
                       && grep { $_ == $n->{id} } ( $_->{inputs} // [] )->@* }
                $self->_nodes_in_order;
            while ( @queue ) {
                my $id = shift @queue;
                next if !defined $id || $seen{$id}++;
                $under_loop{$id} = 1;
                my $c = $nodes->{$id} or next;
                # NOT THE LOOP'S OWN INPUT: that is the control it is entered
                # from, which runs once, before it -- a package iterator's
                # restore after one loop was taken for a read under the next.
                # NOR THE MEMORY A NODE READS AT: what a store before the loop
                # read, it read once (`($x, $y) = ($y, $x); for ($x, $y) {...}`).
                my $mem = $self->_mem_input($c);
                push @queue, grep { !defined $mem || $_ != $mem } ( $c->{inputs} // [] )->@*
                    unless $id == $n->{id};
                for my $d ( $self->_nodes_in_order ) {
                    push @queue, $d->{id}
                        if defined $d->{control_in} && $d->{control_in} == $id;
                    # AND A BRANCH ARM IN THE BODY, through its Proj and its
                    # join -- but never a loop's exit, this one's or an
                    # enclosing one's: a walk that reached the outer Loop
                    # through an input left by its exit Proj and marked the
                    # code after both loops (`for { for { h() } } my $m =
                    # $n; $n = 7` lost its stale binding).
                    push @queue, $d->{id}
                        if ( $d->{op} // '' ) =~ /\A(?:Proj|Region)\z/
                        && ( ( $nodes->{ $d->{head} // -1 } // {} )->{op} // '' ) ne 'Loop'
                        && !( ( $d->{op} // '' ) eq 'Proj'
                              && ( ( $d->{fields} // {} )->{index} // 0 ) == 1
                              && ( ( $c->{op} // '' ) eq 'Loop' ) )
                        && grep { $_ == $id } ( $d->{inputs} // [] )->@*;
                }
            }
        }

        my %ctrl_next;
        for my $c ( $self->_nodes_in_order ) {
            push $ctrl_next{ $c->{control_in} }->@*, $c
                if defined $c->{control_in};
            # A BRANCH IS ON THE CHAIN TOO: an If reaches its arms through
            # their Proj, and each arm reaches the join Region it feeds.
            # Without these edges a store in an arm was never "later", and
            # `my $y = $a[0]; if ($c) { $a[0] = 7 }` spelled $y after it.
            my $op = $c->{op} // q{};
            my @ci = ( $c->{inputs} // [] )->@*;
            push $ctrl_next{ $ci[0] }->@*, $c
                if $op eq q{Proj} && @ci
                && ( ( $nodes->{ $ci[0] } // {} )->{op} // q{} ) eq q{If};
            if ( $op eq q{Region} ) { push $ctrl_next{$_}->@*, $c for @ci }
        }
        #
        # BOUND ONLY WHERE EVERY CONSUMER IS KNOWN TO BE SAFE, because the
        # failure is asymmetric. A consumer that rewrites its operand in place
        # -- tr///, s///, chomp, a user sub through @_ -- would rewrite the
        # TEMPORARY: corpus 191's `$t =~ tr/./Z/` did exactly that, `a.c` for
        # `aZc`. So the list is of consumers that either read a value or spell
        # a location by name (Assign's targets, Ref, a 4-argument substr's
        # string); anything unlisted leaves the read unbound, which is the
        # behaviour this pass replaces rather than a new wrong answer.
        # Chomp and ChompValue trim or measure a COPY (`do { my $c = $t;
        # chop($c) }`); the store back is an Assign of their own.
        state $VALUE_CONSUMER = { map { $_ => 1 } keys %BINOP, qw(
            Assign Ref Coerce Print Interpolate Length Not Negate Defined
            DefinedOr And Or TernaryExpr UnaryPlus Increment Return Phi If
            Chomp ChompValue Copy ReadOnly
        ) };
        my %consumers;
        for my $c ( $self->_nodes_in_order ) {
            push $consumers{$_}->@*, $c for ( $c->{inputs} // [] )->@*;
        }
        # A VALUE COPIED OUT OF @_ (`my ($n) = @_`), not an alias handed on
        # (that one is a `place`): its temporary is the `my` perl has, so any
        # consumer may take it.
        my $args_copy = sub ($n) {
            ( $n->{op} // '' ) eq 'Subscript' && !( $n->{fields} // {} )->{place}
                && ( ( $nodes->{ ( $n->{inputs} // [] )->[0] // -1 } // {} )->{op} // '' ) eq 'ArgsSource'
                && ( ( $nodes->{ ( $n->{inputs} // [] )->[1] // -1 } // {} )->{op} // '' ) eq 'Constant';
        };
        my $safe_read = sub ($id) {
            for my $c ( ( $consumers{$id} // [] )->@* ) {
                my $op = $c->{op} // '';
                # A TERNARY HANDS ON ITS ARMS, so an arm is as safe as what
                # consumes the ternary: a call's argument is its alias.
                if ( $op eq 'TernaryExpr'
                     && ( ( $c->{inputs} // [] )->[0] // -1 ) != $id ) {
                    next if __SUB__->( $c->{id} );
                    return 0;
                }
                next if $VALUE_CONSUMER->{$op};
                # A LIST IS AS SAFE AS WHAT CONSUMES IT, and a NAMED one is an
                # array's copy of its elements: `my @b = ($a[0], 5); $a[0] =
                # 9; print "@b"` spelled `$a[0]` at the print, after the store.
                # An anonymous one -- a ternary's list arm -- may still be
                # aliased (`for`, a user sub's @_), so it asks its consumers.
                # A HASH LITERAL IS THE SAME: `{ id => $n }` copies its values.
                if ( $op =~ /\A(?:Array|Hash)Literal\z/ ) {
                    next if defined( ( $c->{fields} // {} )->{symbol} )
                        || __SUB__->( $c->{id} );
                    return 0;
                }
                # substr at every arity: two or three operands only READ the
                # string, and the four-operand write spells it by name.
                # sprintf only reads its arguments.
                # join reads its separator and its list; keys and values
                # read the aggregate; sort and reverse copy their list.
                next if $op eq 'Call'
                    && ( ( $c->{fields} // {} )->{name} // '' ) =~ /\A(?:substr|sprintf|join|keys|values|sort|reverse)\z/;
                # push and unshift copy every operand after the array.
                next if $op eq 'Call'
                    && ( ( $c->{fields} // {} )->{name} // '' ) =~ /\A(?:push|unshift)\z/
                    && ( ( $c->{inputs} // [] )->[0] // -1 ) != $id;
                # A s/// OR tr/// ON A PAD SUBJECT spells it by name, through
                # _subst_lvalue's _location, so a binding never becomes what
                # the operator rewrites.
                next if $op =~ /\A(?:RegexSubst|Transliterate)\z/
                    && ( ( $c->{inputs} // [] )->[0] // -1 ) == $id
                    && ( ( $nodes->{$id} // {} )->{op} // '' ) eq 'LexicalAccess';
                # AN ELEMENT'S INDEX OR KEY is read; the element is another scalar.
                next if $op =~ /\A(?:Subscript|Exists|Delete)\z/
                    && ( ( $c->{inputs} // [] )->[0] // -1 ) != $id;
                # A MATCH WITHOUT /g only reads: its captures are its own. A /g
                # match sets pos, which is state on the variable.
                next if $op eq 'RegexMatch'
                    && ( ( $c->{fields} // {} )->{flags} // '' ) !~ /g/;
                return 0;
            }
            return 1;
        };

        # THE CONTROL SUCCESSORS, ARMS INCLUDED: a branch's Proj and its
        # join Region name their predecessor as an input, not as control_in,
        # so %ctrl_next stops at an If. `my $m = $n; if (...) { g() }` must
        # see the call in the arm.
        my %cfg_next = map { $_ => [ $ctrl_next{$_}->@* ] } keys %ctrl_next;
        for my $c ( $self->_nodes_in_order ) {
            my $op = $c->{op} // '';
            next unless $op eq 'Proj' || $op eq 'Region';
            my @in = ( $c->{inputs} // [] )->@*;
            push $cfg_next{$_}->@*, $c for $op eq 'Proj' ? ( $in[0] // () ) : @in;
        }

        # Is this control node inside a block eval's body: reachable from the
        # eval's entry, and reaching its join?
        my $reaches = sub ( $from, $to ) {
            my ( @q, %seen ) = ( $from );
            while ( defined( my $id = shift @q ) ) {
                return 1 if $id == $to;
                next if $seen{$id}++;
                push @q, map { $_->{id} } ( $cfg_next{$id} // [] )->@*;
            }
            return 0;
        };
        my $in_eval_body = sub ($id) {
            for my $r ( $self->_nodes_in_order ) {
                my $entry = ( $r->{fields} // {} )->{eval_entry};
                next unless ( $r->{op} // '' ) eq 'Region' && defined $entry;
                return 1 if $id != $entry
                    && $reaches->( $entry, $id ) && $reaches->( $id, $r->{id} );
            }
            return 0;
        };

        # THE LOOPS WHOSE BODY HOLDS A CONTROL NODE, by node id. The producer
        # threads no memory Phi through a loop, so a read after one names the
        # body's last version -- a call or store inside it -- and a walk from
        # there ends with the body. Walked from the body Proj, stopping at the
        # loop's join.
        my %in_loop_body;
        for my $l ( grep { ( $_->{op} // '' ) eq 'Loop' } $self->_nodes_in_order ) {
            my $join = $self->_loop_join( $l->{id} ) // next;
            my %seen;
            my @q = map { $_->{id} }
                grep { ( $_->{op} // '' ) eq 'Proj'
                       && ( ( $_->{fields} // {} )->{index} // -1 ) == 0 }
                ( $cfg_next{ $l->{id} } // [] )->@*;
            while ( defined( my $id = shift @q ) ) {
                next if $id == $join || $seen{$id}++;
                push $in_loop_body{$id}->@*, $l->{id};
                push @q, map { $_->{id} } ( $cfg_next{$id} // [] )->@*;
            }
        }
        # Does $id feed a Phi of loop $l -- is it read inside that loop?
        my $feeds_loop_phi = sub ( $id, $l ) {
            my ( @q, %seen ) = map { ( $_->{inputs} // [] )->@* }
                grep { ( $_->{op} // '' ) eq 'Phi'
                       && ( ( $_->{fields} // {} )->{region} // -1 ) == $l }
                $self->_nodes_in_order;
            while ( defined( my $m = shift @q ) ) {
                return 1 if $m == $id;
                next if $seen{$m}++;
                push @q, ( ( $nodes->{$m} // {} )->{inputs} // [] )->@*;
            }
            return 0;
        };

        # A read whose version is a merge is bound where the merge happens:
        # read id -> the join Region. The backward anchor walk below takes the
        # first write it meets on any arm, and a binding in one arm is undef
        # on the other -- `if (@ARGV) { $n = 1 } my $m = $n; $n = 2`.
        my %stale_join;

        my @stale_reads;
        # A CLASS FIELD'S READ is versioned the same way, and goes stale on
        # an Assign into the same field or a call.
        for my $n ( sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order ) {
            next unless ( $n->{op} // '' ) =~ /\A(?:EntryDef|FieldAccess)\z/;
            next if exists $bound{ $n->{id} };
            next if $under_loop{ $n->{id} };
            # (a read at a loop's memory Phi is the value its pass starts
            # from: bound at the top of the pass, below, or spelled by name)
            next if $self->_reads_loop_memory($n);
            my @in = ( $n->{inputs} // [] )->@*;
            # A barrier call is a version too, made without consuming one --
            # but not one inside a block eval: the binding lands right after
            # the call, and a call that dies skips it. `$@` read after
            # `eval { P->new->run(1); 1 }` was bound there and stayed undef.
            next unless @in == 1
                && ( $self->_is_memory( $in[0] )
                     || ( $self->_is_barrier_call( $in[0] )
                          && !$in_eval_body->( $in[0] ) ) );
            my $f = { ( $n->{fields} // {} )->%*, _stamp => $n->{stamp} };
            next unless defined $f->{symbol} || defined $f->{field_index};

            # Walk forward from the read's version looking for a store to this
            # same name. Anything else on the chain cannot change what this
            # read sees.
            my ( @queue, %seen, $shadowed ) = ( $in[0] );
            while ( @queue ) {
                my $m = shift @queue;
                next if $seen{$m}++;
                for my $c ( ( $mem_next{$m} // [] )->@* ) {
                    $shadowed = 1 if $self->_writes_this_name( $c, $f );
                    push @queue, $c->{id};
                }
                last if $shadowed;
            }
            # A CALL MAY WRITE ANY PACKAGE SCALAR, and it advances memory
            # without consuming a version, so the walk above never reaches it.
            # `my $m = $n; print "$m|", g()` with g bumping $n spelled the read
            # at the print, after the call. Followed on control, as the lexical
            # pass below does, and only where every consumer just reads: a
            # call handed the read itself aliases it through @_.
            #
            # WHERE THE READ HAPPENS: after its version on the chain; after the
            # join for a merge (a Phi of an if); after the loop for the body's
            # last version, unless the loop itself reads it. From there a store
            # to the name counts too -- one whose memory is a call is not on
            # the memory walk above.
            my $version = $nodes->{ $in[0] } // {};
            my $region  = ( $version->{op} // '' ) eq 'Phi'
                ? $nodes->{ ( $version->{fields} // {} )->{region} // -1 } : undef;
            $region = undef
                unless $region && ( $region->{op} // '' ) eq 'Region';
            # The outermost loop whose body holds the version, or its merge, and
            # no use of the read (one in an outer loop's body, after an inner
            # loop: bound where the inner one ends).
            my ( @uq, %us, %used_in ) = ( $n->{id} );
            while ( defined( my $id = shift @uq ) ) {
                next if $us{$id}++;
                for my $c ( ( $consumers{$id} // [] )->@* ) {
                    if ( defined $c->{control_in} ) { $used_in{$_} = 1 for ( $in_loop_body{ $c->{id} } // [] )->@* }
                    elsif ( ( $c->{op} // '' ) ne 'Phi' ) { push @uq, $c->{id} }
                }
            }
            my @loops  = grep { !$used_in{$_} } ( $in_loop_body{ $region ? $region->{id} : $in[0] }
                           // [] )->@*;
            my %inside = map { $_ => 1 } @loops;
            my ($loop) = grep {
                !grep { $inside{$_} } ( $in_loop_body{$_} // [] )->@*
            } @loops;
            my $join = defined $loop && !$feeds_loop_phi->( $n->{id}, $loop )
                         ? $self->_loop_join($loop)
                     : $region ? $region->{id}
                     : undef;            if ( $safe_read->( $n->{id} ) || defined $join ) {
                my $from = defined $join ? $join
                         : defined $version->{control_in} ? $version->{id}
                         : ( $version->{op} // '' ) eq 'MemStart' ? $start->{id}
                         : undef;
                my ( @cq, %cseen ) = ( $from // () );
                while ( @cq && !$shadowed ) {
                    my $id = shift @cq;
                    next if $cseen{$id}++;
                    for my $c ( ( $cfg_next{$id} // [] )->@* ) {
                        $shadowed = 1 if $self->_writes_this_name( $c, $f )
                            || ( $self->_is_barrier_call( $c->{id} )
                                 && $safe_read->( $n->{id} ) );
                        push @cq, $c->{id};
                    }
                }
            }
            next unless $shadowed;
            $stale_join{ $n->{id} } = $join if defined $join;

            # A package or field aggregate read whole is held in an aggregate
            # (W10: `$stale = @main::g` kept its count).
            my $sg = ( $f->{sigil} // '$' ) =~ /\A[\@%]\z/ ? $f->{sigil}
                   : defined $f->{field_index} && ( $f->{_stamp} // '' ) eq 'Array' ? '@'
                   : defined $f->{field_index} && ( $f->{_stamp} // '' ) eq 'Hash'  ? '%'
                   : '$';
            $bound{ $n->{id} } = sprintf( '%sstale%d', $sg, $n->{id} );
            push @stale_reads, $n;
        }
        # A `local` save behind an effect, placed as a stale read is: after
        # the nearest write or call, or after the join a merged version
        # names.
        for my $n ( @late_saves ) {
            my $ver = $nodes->{ ( $n->{inputs} // [] )->[-1] } // {};
            # A SAVE MADE IN A LOOP BODY, of a scalar the loop carries in
            # memory, reads the loop's memory Phi: the value the pass starts
            # from. It is taken at the top of each pass. Anchored as a stale
            # read, with no join to stand at, it was assigned at the END of
            # the pass -- `for (1..2) { local $g = $g + $i; ... }` computed
            # the local from an undefined `$saved` and restored one.
            if ( $self->_reads_loop_memory($n) ) {
                my $loop = $nodes->{ $ver->{fields}{region} };
                $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
                push $loop_top_bind{ $loop->{id} }->@*, $n;
                $pass_top_node{ $n->{id} } = 1;
                next;
            }
            if ( ( $ver->{op} // '' ) eq 'Phi' ) {
                my $r = $nodes->{ ( $ver->{fields} // {} )->{region} // -1 } // {};
                $stale_join{ $n->{id} } = $r->{id}
                    if ( $r->{op} // '' ) eq 'Region';
            }
            push @stale_reads, $n;
        }

        # A DEMOTED LEXICAL IS READ BY NAME TOO, and goes stale the same way.
        # `my $before = $x; $$r = 2; print "$before $x"` printed `2 2` for
        # perl's `1 2`: the read carries its memory version, and the emission
        # spelled it `$x` at the print, after the store. Pre-existing, found
        # through `substr($s, 1, 1) = "X"` once that became a real store.
        #
        # TWO DIFFERENCES FROM THE PACKAGE CASE. A pad store is ordered by
        # CONTROL, not by a memory input, so the walk follows the chain; and a
        # lexical can be written through a reference, which no name comparison
        # sees, so ANY later store or call counts. Over-binding costs a
        # temporary; under-binding is the wrong answer above.
        #
        # A LexicalAccess that is ALSO a location -- a store target, a referent, the
        # string a substr rewrites -- is still bound: a read and its location
        # at one memory version are one hash-consed node. The location sites
        # spell it by name through _location, so the binding reaches only the
        # reads.
        # A BRANCH ARM IS REACHED THROUGH ITS Proj, and the code after a join
        # through its Region: neither carries a control_in, and a store inside
        # an `if` arm went unseen by the scalar walk below.
        my %arm_next = map { $_ => [ $ctrl_next{$_}->@* ] } keys %ctrl_next;
        # A PACKAGE SCALAR READ AT A LOOP'S MEMORY Phi -- what a written package
        # scalar's read in a loop body is, now that no loop carries one on a
        # value Phi (audit 2026-11-19, W1) -- is the value its pass starts
        # from. A store later in the pass shadows it, so it is read once at
        # the top of the pass, as a shared lexical's is (_bind_at_pass_top).
        for my $n ( sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order ) {
            next unless ( $n->{op} // '' ) eq 'EntryDef' && !exists $bound{ $n->{id} };
            $self->_bind_at_pass_top( $n, 0, \%arm_next ) if $self->_reads_loop_memory($n);
        }
        for my $c ( $self->_nodes_in_order ) {
            next unless ( $c->{op} // '' ) =~ /\A(?:Proj|Region)\z/;
            push $arm_next{$_}->@*, $c for ( $c->{inputs} // [] )->@*;
        }

        # $used_in_arm->($anchor, $read): is a chain use of $read (through
        # pure nodes) inside an arm of an `if` that comes after $anchor --
        # between the arm's Proj and its join? A binding placed at the anchor
        # would run on the path the arm's test skips, and before anything the
        # arm declares. A use after the join is not in the arm.
        my $used_in_arm = sub ($anchor, $read) {
            my ( @fwd, %reach, %arm ) = ($anchor);
            while ( defined( my $id = shift @fwd ) ) {
                next if $reach{$id}++;
                push @fwd, map { $_->{id} } ( $ctrl_next{$id} // [] )->@*;
            }
            # EACH IF WALKS ITS OWN ARMS, with its own visited set. One set
            # shared across them, taken in hash order, let an inner `if`
            # walked first stop the enclosing one at its arm, so what follows
            # the inner join was in or out of the outer arm by PERL_HASH_SEED.
            for my $if ( grep { ( ( $nodes->{$_} // {} )->{op} // '' ) eq 'If' } keys %reach ) {
                my @q = map { $_->{id} }
                    grep { ( $_->{op} // '' ) eq 'Proj' } ( $ctrl_next{$if} // [] )->@*;
                my %walked;
                while ( defined( my $id = shift @q ) ) {
                    next if $walked{$id}++;
                    $arm{$id} = 1;
                    # Up to THIS if's join: a nested if's join is still
                    # inside the arm.
                    push @q, map { $_->{id} }
                        grep { !( ( $_->{op} // '' ) eq 'Region'
                                  && ( $_->{head} // ( $_->{fields} // {} )->{head} // -1 ) == $if ) }
                        ( $ctrl_next{$id} // [] )->@*;
                }
            }
            # EVERY use in an arm: one on the path past the join -- `my $y =
            # $h{a}; if (...) {...} elsif ($y) {...} print $y` -- reads it
            # unconditionally, and the binding is what keeps it right.
            my ( @use, %seen, $inside, $outside ) = ($read);
            while ( defined( my $id = shift @use ) ) {
                next if $seen{$id}++;
                for my $c ( ( $consumers{$id} // [] )->@* ) {
                    if ( defined $c->{control_in} ) {
                        $arm{ $c->{id} } ? ( $inside = 1 ) : ( $outside = 1 );
                        next;
                    }
                    push @use, $c->{id};
                }
            }
            return $inside && !$outside;
        };

        # A SCALAR READ AT SUB ENTRY AND STORED IN A LOOP IS NOT CARRIED. Inside
        # a named sub, a package scalar or a shared file lexical has no binding
        # for the loop scout to give a header Phi, so the body's read names the
        # ENTRY memory version on every pass. The emission spells it by name
        # and is right only while nothing reads it after the body's store:
        #
        #     my $n=0; sub f { my @r; for (1..3) { push @r, $n++ } "@r" }
        #     perl 0 1 2      emitted 1 2 3
        #
        # A read whose every use flows into the store of its own name (`$n++`
        # in void, `$n += 2`) spells correctly; any other use is refused.
        #
        # A STORE IS IN THE LOOP only on its body's own control: %under_loop
        # also takes in the loop's entry and what follows its exit, and a
        # `$n = 0` just before the loop was refused as though it ran each pass.
        my ( %in_body, %body_of );
        for my $l ( grep { ( $_->{op} // '' ) eq 'Loop' } $self->_nodes_in_order ) {
            my ( @queue, %seen ) = map { $_->{id} } grep {
                ( defined $_->{control_in} && $_->{control_in} == $l->{id} )
                || ( ( $_->{op} // '' ) eq 'Proj'
                     && !( ( $_->{fields} // {} )->{index} // 0 )
                     && grep { $_ == $l->{id} } ( $_->{inputs} // [] )->@* )
            } $self->_nodes_in_order;
            while ( @queue ) {
                my $id = shift @queue;
                next if $seen{$id}++;
                $in_body{$id} = $body_of{ $l->{id} }{$id} = 1;
                push @queue, map { $_->{id} }
                    grep { ( $_->{head} // -1 ) != $l->{id} }
                    ( $arm_next{$id} // [] )->@*;
            }
        }
        # THE STORES A LOOP IS ENTERED AFTER, outside every body: a scalar
        # stored there is read in the loop at that store's version, so a read
        # at the entry version is one made before the loop, once.
        my %before_loop;
        for my $l ( grep { ( $_->{op} // '' ) eq 'Loop' } $self->_nodes_in_order ) {
            my ( @back, %walked ) = ( $l->{control_in} );
            while ( @back ) {
                my $b = shift @back;
                next if !defined $b || $walked{$b}++;
                my $bn = $nodes->{$b} or next;
                $before_loop{$b} = 1
                    if ( $bn->{op} // '' ) eq 'Assign' && !$in_body{$b};
                push @back, $bn->{control_in};
                push @back, ( $bn->{inputs} // [] )->@*
                    if ( $bn->{op} // '' ) =~ /\A(?:Proj|Region)\z/;
            }
        }
        my ( %loop_store_of, %read_before_loop );
        for my $c ( $self->_nodes_in_order ) {
            next unless $in_body{ $c->{id} };
            my $op = $c->{op} // '';
            my @ci = ( $c->{inputs} // [] )->@*;
            $loop_store_of{ $ci[0] }{ $c->{id} } = 1
                if $op eq 'Assign' && @ci;
        }
        for my $n ( $self->_nodes_in_order ) {
            my $op = $n->{op} // '';
            my $f  = $n->{fields} // {};
            next unless ( $op eq 'LexicalAccess' && $f->{shared} )
                     || ( $op eq 'EntryDef' && defined $f->{package} );
            next if $pass_top_node{ $n->{id} };   # (read once at the top of its pass)
            next unless $under_loop{ $n->{id} };
            my @in = ( $n->{inputs} // [] )->@*;
            next unless @in == 1 && $self->_is_memory( $in[0] );
            # AT A VERSION FROM BEFORE THE LOOP -- the entry, or a store ahead
            # of it: `$n = 0; for (...) { push @r, $n++ }` reads the `$n = 0`.
            my $version = $nodes->{ $in[0] } // {};
            my $at_entry = ( $version->{op} // '' ) eq 'MemStart';
            # OR AT THE LOOP'S OWN MEMORY Phi, once the loop carries memory:
            # the pass's starting value, which the body's store overwrites
            # before a later use spells it.
            my $at_loop_phi = ( $version->{op} // '' ) eq 'Phi'
                && ( ( $nodes->{ ( $version->{fields} // {} )->{region} // -1 } // {} )->{op} // '' )
                    eq 'Loop';
            next unless $at_entry || $at_loop_phi
                || ( defined $version->{control_in} && !$in_body{ $in[0] } );
            # READ BEFORE A STORE THE LOOP FOLLOWS: not a read in the loop. A
            # shared lexical's is bound at entry below, as a read outside any
            # loop is; spelled by name, `my $c = $n; $n = 0; for (1..$c) {...}`
            # read the 0.
            if ( $at_entry && $op eq 'LexicalAccess' && grep {
                    my $t = $nodes->{ ( $nodes->{$_}{inputs} // [] )->[0] // -1 } // {};
                    ( $t->{op} // '' ) eq 'LexicalAccess' && ( $t->{fields} // {} )->{shared}
                    && ( ( $t->{fields} // {} )->{symbol} // '' ) eq ( $f->{symbol} // '' )
                    && ( ( $t->{fields} // {} )->{sigil} // '' ) eq ( $f->{sigil} // '' )
                } keys %before_loop ) {
                $read_before_loop{ $n->{id} } = 1;
                next;
            }
            my %store = %{ $loop_store_of{ $n->{id} } // {} };
            if ( $op eq 'EntryDef' ) {
                $store{ $_->{id} } = 1 for grep {
                    $in_body{ $_->{id} } && $self->_writes_this_name( $_, $f )
                } $self->_nodes_in_order;
            }
            # A READ AT A LOOP'S MEMORY Phi is shadowed only by a store in THAT
            # loop's body: an earlier loop's store is behind it, not ahead.
            # `while (1) { $x = $x + 1; last if ... } $x = 0; while ($x != 3)
            # { $x = $x + 1 }` took the first loop's store for one the second
            # loop's condition read past, and refused.
            if ( $at_loop_phi ) {
                my $body = $body_of{ ( $version->{fields} // {} )->{region} // -1 } // {};
                delete @store{ grep { !$body->{$_} } keys %store };
            }
            next unless %store;
            # A loop that DOES carry it -- the read is a header Phi's init.
            next if grep {
                ( $_->{op} // '' ) eq 'Phi'
                && ( ( $nodes->{ ( $_->{fields} // {} )->{region} // -1 } // {} )->{op} // '' ) eq 'Loop'
            } ( $consumers{ $n->{id} } // [] )->@*;
            my ( @queue, %seen ) = ( $n->{id} );
            while ( @queue ) {
                my $id = shift @queue;
                next if $seen{$id}++;
                for my $c ( ( $consumers{$id} // [] )->@* ) {
                    next if $store{ $c->{id} };
                    # AN `if` ARM'S MERGE takes its value in the arm, so it
                    # stands at its join; a loop header's is carried past the
                    # store, and is refused below.
                    my $at = $c->{control_in};
                    if ( ( $c->{op} // '' ) eq 'Phi' ) {
                        my $r = $nodes->{ ( $c->{fields} // {} )->{region} // -1 } // {};
                        $at = $r->{id} if ( $r->{op} // '' ) eq 'Region';
                    }
                    if ( defined $at ) {
                        # A use ordered BEFORE the store spells the value the
                        # pass began with; one after it reads the store.
                        my ( @back, %walked, $after ) = ( $at );
                        while ( @back && !$after ) {
                            my $b = shift @back;
                            next if !defined $b || $walked{$b}++;
                            $after = 1 if $store{$b};
                            my $bn = $nodes->{$b} or next;
                            # PAST A LOOP'S EXIT, after every store in its body
                            # -- unless the read is at that loop's memory Phi,
                            # which IS the carried value once the loop ends.
                            if ( !$at_loop_phi && ( $bn->{op} // '' ) eq 'Proj'
                                && ( ( $bn->{fields} // {} )->{index} // 0 ) == 1 ) {
                                my $body = $body_of{ ( $bn->{inputs} // [] )->[0] // -1 } // {};
                                $after = 1 if grep { $body->{$_} } keys %store;
                            }
                            push @back, $bn->{control_in};
                            push @back, ( $bn->{inputs} // [] )->@*
                                if ( $bn->{op} // '' ) =~ /\A(?:Proj|Region)\z/;
                        }
                        next unless $after;
                    }
                    die "GAP: `$f->{sigil}$f->{symbol}` is read at entry"
                      . " and stored in a loop with no carried value; a use"
                      . " after the store would see it\n"
                        if defined $at || ( $c->{op} // '' ) eq 'Phi';
                    # A DECLARED AGGREGATE holds the value under its own name:
                    # `my @a = (1) x $n` is not spelled again where @a is read.
                    next if ( $c->{op} // '' ) =~ /\A(?:Array|Hash)Literal\z/
                        && defined( ( $c->{fields} // {} )->{symbol} );
                    push @queue, $c->{id};
                }
            }
        }

        for my $n ( sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order ) {
            # A CELL READ IS A SHARED LEXICAL READ BY NAME, and goes stale
            # the same way: `my $v = $s; $s = "z"; "$v $s"` in a closure
            # printed `z z` for perl's `a z`. Its cell input is not a version.
            my $is_cell = ( $n->{op} // '' ) eq 'CellRead';
            next unless $is_cell || ( $n->{op} // '' ) eq 'LexicalAccess';
            next if exists $bound{ $n->{id} };
            # A READ UNDER A LOOP is bound at the top of its pass, or not at
            # all -- see _bind_at_pass_top, which asks its own consumers.
            if ( $under_loop{ $n->{id} } ) {
                $self->_bind_at_pass_top($n, $is_cell, \%arm_next)
                    unless $read_before_loop{ $n->{id} };
                next if !$read_before_loop{ $n->{id} };
            }
            next unless $is_cell || $safe_read->( $n->{id} );
            # A LOCATION ONLY IS NOT A READ: a LexicalAccess whose every use is a
            # store target or a referent needs no stale temporary -- binding it
            # emitted `$stale6 = $k;` ahead of the `my $k` it named.
            # EVERY TARGET OF A LIST ASSIGN IS A LOCATION, not only the first:
            # `my ($c, $i) = @{g()}` bound `$i` and read it above its `my`.
            next unless grep {
                my $c = $_;
                my @ci = ( $c->{inputs} // [] )->@*;
                my $targets = ( $c->{fields} // {} )->{targets} // 1;
                !( ( $c->{op} // '' ) eq 'Ref'
                   || ( ( $c->{op} // '' ) eq 'Assign'
                        && grep { ( $ci[$_] // -1 ) == $n->{id} }
                               0 .. ( $targets < @ci ? $targets : @ci ) - 1 )
                   || ( ( $c->{op} // '' ) =~ /\A(?:RegexSubst|Transliterate)\z/
                        && @ci && $ci[0] == $n->{id} ) )
            } ( $consumers{ $n->{id} } // [] )->@*;
            my @in = ( $n->{inputs} // [] )->@*;
            shift @in if $is_cell;
            # A READ AFTER A CALL takes the call as its version: the callee may
            # have stored a shared lexical, and a store after the read must not
            # reach it. `g(); my $x = $n; $n = 7; $x` returned 7.
            # So does a read after a pinned s/// or tr///, the store it sees:
            # `$s =~ s/a/z/; my $t = $s; $s =~ tr/z/q/` spelled $t after the tr.
            next unless @in == 1 && ( $self->_is_memory( $in[0] )
                || ( ( $nodes->{ $in[0] } // {} )->{op} // '' ) eq 'MakeCell'
                || ( ( ( $nodes->{ $in[0] } // {} )->{op} // '' )
                         =~ /\A(?:Call|RegexSubst|Transliterate)\z/
                     && defined $nodes->{ $in[0] }{control_in} ) );
            my $version = $nodes->{ $in[0] };
            next unless $version;
            # A CELL'S ALLOCATION IS A VERSION WITH NO PLACE: the read is at
            # the store the MakeCell follows (`my %h = (a => 1); my $c = sub
            # {...}; keys %h` read after the closure's later store).
            $version = $nodes->{ ( $version->{inputs} // [] )->[-1] // -1 } // $version
                while ( $version->{op} // '' ) eq 'MakeCell'
                    && !defined $version->{control_in}
                    && @{ $version->{inputs} // [] } > 1;
            # A SHARED LEXICAL READ AT THE ENTRY VERSION -- a file lexical a
            # named sub reads before storing it -- has no effect to follow, so
            # it is bound in the save prologue, as an element read is. Measured
            # on `my $n=0; sub f { my $x = $n++; return $x }`: f() returned 1
            # for perl's 0, the read spelled `$n` after the store. Only a
            # shared lexical: it is declared outside the sub, so its name
            # exists at the prologue; the sub's own lexicals do not yet.
            my $at_entry = ( $version->{op} // '' ) eq 'MemStart';
            next if $at_entry && !$is_cell && !( $n->{fields} // {} )->{shared};
            next unless $at_entry || defined $version->{control_in};

            my ( @queue, %seen, $shadowed )
                = ( $at_entry ? $start->{id} : $version->{id} );
            while ( @queue && !$shadowed ) {
                my $id = shift @queue;
                next if $seen{$id}++;
                for my $c ( ( $arm_next{$id} // [] )->@* ) {
                    # A DESTRUCTIVE s/// OR tr/// on a pad subject is a store
                    # pinned to the chain: `my $t = $s; $s =~ s/1/X/` spelled
                    # $t as `$s` after it and printed the rewritten string.
                    $shadowed = 1 if ( $c->{op} // '' )
                        =~ /\A(?:Assign|EntryWrite|CellWrite|Delete|ElemRestore|Call|RegexSubst|Transliterate)\z/;
                    push @queue, $c->{id};
                }
            }
            next unless $shadowed;

            # AN AGGREGATE'S READ IS HELD IN AN AGGREGATE: `$stale = @p` kept
            # its count, and the join after it printed `2` for `5 1 2`.
            my $sg = ( ( $n->{fields} // {} )->{sigil} // '$' ) =~ /\A[\@%]\z/
                ? $n->{fields}{sigil} : '$';
            $bound{ $n->{id} } = sprintf( '%sstale%d', $sg, $n->{id} );
            if ( $at_entry ) {
                # READ OUT FIRST, as for an element read: _expr_uncached
                # unbinds the node while it spells it.
                my $var = $bound{ $n->{id} };
                $save_prologue .= sprintf( "my %s = %s;\n",
                    $var, $self->_expr_uncached( $n->{id} ) );
                next;
            }
            $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
            push $after_effect{ $version->{id} }->@*, $n;
        }

        my %stale_at_join;   # restored for the re-walk: the first walk deletes what it flushes
        # A LIST READ THROUGH A REFERENCE GOES STALE THE SAME WAY. `my @s =
        # sort @$x; push @$x, 0; print "@s"` sorted the pushed 0 in: the
        # PostfixDeref carries the version it read at, and the emission
        # spelled `$x->@*` at the print. Bound to a list temporary where it
        # was read -- at its version, after the join a merged version names,
        # or on entry when the reference is a parameter.
        #
        # ONLY READERS THAT COPY: sort, reverse, join, a count, a list, a
        # stored value. Anything else -- a loop or map aliasing the elements,
        # a callee aliasing @_ -- keeps the live spelling. A mutator's
        # container is the aggregate itself and is spelled live (_call_expr).
        # A HASH READ THROUGH ONE TOO, by `keys` -- a copy of the keys: `my
        # $k = join ",", sort keys %$h; $h->{b} = 2` spelled the keys after
        # the store (`a,b` for perl's `a`). Not `values`, whose results a
        # loop may alias.
        # RUN TWICE: COPIES FIRST, ahead of the element-in-loop pass, so an
        # element read of `my %p = %$h` it binds reads the copy's temporary
        # (chalk's Elaborate::_elaborate_if); everything else where it was.
        my $list_deref_pass = sub ($copies_only) {
        my %copies = map { $_ => 1 } qw(sort reverse join);
        for my $n ( sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order ) {
            # (AN ALIAS LIST BESIDE OTHER ITEMS is taken as a copy is, its
            # temporary holding references to the scalars)
            my $aliases = ( $n->{op} // '' ) eq 'AliasList'
                && grep { ( $_->{op} // '' ) eq 'ArrayLiteral' } ( $consumers{ $n->{id} } // [] )->@*;
            my $copy = $aliases || ( $n->{fields} // {} )->{copy};
            next if $copies_only && !$copy;
            next unless $aliases || ( $n->{op} // '' ) eq 'PostfixDeref';
            my $dsig = $aliases ? '@' : ( ( $n->{fields} // {} )->{sigil} // '' );
            next unless $dsig eq '@' || $dsig eq '%';
            local $copies{keys} = 1 if $dsig eq '%';
            local @copies{qw(sort reverse join)} = () if $dsig eq '%';
            next if exists $bound{ $n->{id} };
            my @in = ( $n->{inputs} // [] )->@*;
            next unless @in == 2;
            # A COPY IS TAKEN ONCE, at its version: read in a loop after it, it
            # is still the one copy. Not one taken at a loop's own version,
            # which is taken again each pass.
            next if $under_loop{ $n->{id} }
                && !( $copy
                      && !( ( ( $nodes->{ $in[-1] } // {} )->{op} // '' ) eq 'Phi'
                            && ( ( ( $nodes->{ $nodes->{ $in[-1] }{fields}{region} // -1 } // {} )->{op} // '' ) eq 'Loop' ) ) );
            my ( $readers, $other, @arm_lists ) = ( 0, 0 );
            for my $c ( ( $consumers{ $n->{id} } // [] )->@* ) {
                my $op = $c->{op} // '';
                my $cf = $c->{fields} // {};
                my @at = grep { $c->{inputs}[$_] == $n->{id} } 0 .. $#{ $c->{inputs} };
                if ( $op eq 'Call' && $cf->{memory_input}
                     && ( $cf->{name} // '' ) =~ /\A(?:push|unshift|splice|pop|shift)\z/
                     && "@at" eq '0' ) {
                    next;
                }
                # A TERNARY'S ARM LIST is no copy: handed to a call or a loop,
                # it is spelled in place and aliased (`g($c ? @$x : ())`; a
                # snapshot lost the callee's `$_[0] = 9`). It is read where
                # the ternary is, so it keeps the live dereference (below).
                if ( $op eq 'ArrayLiteral'
                     && grep { ( $_->{op} // '' ) eq 'TernaryExpr' }
                             ( $consumers{ $c->{id} } // [] )->@* ) {
                    push @arm_lists, $c;
                    next;
                }
                # A COPY'S ELEMENT is read from the copy: `my %p = %$h` read
                # `$p{a}` after `$h->{a} = 2` (chalk's Elaborate::_elaborate_if).
                # Not one taken a reference to, which would name the copy.
                my $copy_elem = ( $n->{fields} // {} )->{copy}
                    && $op =~ /\A(?:Subscript|Exists)\z/ && "@at" eq '0'
                    && !grep { ( $_->{op} // '' ) eq 'Ref' } ( $consumers{ $c->{id} } // [] )->@*;
                if ( $copy_elem
                     || ( ( $n->{fields} // {} )->{copy} && $op eq 'HashLiteral' )
                     || ( $op eq 'Call' && ( $cf->{dispatch_kind} // '' ) eq 'builtin'
                       && $copies{ $cf->{name} // '' } )
                     || $op eq 'Count' || $op eq 'ArrayLiteral'
                     || ( $op eq 'Assign' && !grep { $_ == 0 } @at ) ) {
                    $readers++;
                    next;
                }
                $other++;
            }
            next if $other || !$readers;
            my $version = $nodes->{ $in[-1] } or next;
            my $join;
            if ( ( $version->{op} // '' ) eq 'Phi' ) {
                my $r = $nodes->{ ( $version->{fields} // {} )->{region} // -1 } // {};
                next unless ( $r->{op} // '' ) eq 'Region';
                $join = $r;
            }
            my $at_entry = !$join && !defined $version->{control_in};
            # AT THE ENTRY VERSION THE REFERENCE IS THE ANCHOR: a parameter
            # exists on entry; one made on the chain (`[2,1]`) or merged at a
            # join (a branched default) is read right after it exists.
            if ( $at_entry ) {
                my $ref = $nodes->{ $in[0] } // {};
                $ref = $nodes->{ $ref->{inputs}[0] } // {} if $aliases && ( $ref->{op} // '' ) eq 'PostfixDeref';
                # AN ELEMENT OF ONE (`@{ $self->{s} }`) is read where its
                # container is: an entry-version element read floats.
                $ref = $nodes->{ $ref->{inputs}[0] } // {}
                    while ( $ref->{op} // '' ) eq 'Subscript'
                       && !defined $ref->{control_in}
                       && !defined( ( $nodes->{ $ref->{inputs}[-1] } // {} )->{control_in} );
                my $rop = $ref->{op} // '';
                if ( defined $ref->{control_in} ) {
                    ( $version, $at_entry ) = ( $ref, 0 );
                }
                elsif ( $rop eq 'Phi' ) {
                    my $r = $nodes->{ ( $ref->{fields} // {} )->{region} // -1 } // {};
                    next unless ( $r->{op} // '' ) eq 'Region';
                    ( $join, $at_entry ) = ( $r, 0 );
                }
                # A PAD VARIABLE A LIST ASSIGNMENT BINDS (`my ($x) = @_`) has
                # its value from the one Assign into it: read after it on the
                # chain, or -- floating, so spelled in the prologue ahead of
                # the save prologue -- at entry, as a parameter is.
                elsif ( $rop eq 'LexicalAccess' ) {
                    my @def = grep { ( $_->{op} // '' ) eq 'Assign'
                                     && ( $_->{inputs}[0] // -1 ) == $ref->{id} }
                              ( $consumers{ $ref->{id} } // [] )->@*;
                    next unless @def == 1;
                    ( $version, $at_entry ) = ( $def[0], 0 )
                        if defined $def[0]{control_in};
                }
                elsif ( $rop ne 'Parameter' ) {
                    next;
                }
            }
            # PAST ENTRY, a reference made or merged elsewhere may not exist
            # yet at the version; left live.
            else {
                my $ref = $nodes->{ $in[0] } // {};
                next if ( ( $ref->{op} // '' ) eq 'Phi'
                          && !( $join && ( ( $ref->{fields} // {} )->{region} // -1 )
                                         == $join->{id} ) )
                    || ( defined $ref->{control_in} && $ref->{id} != $version->{id} );
                # ...AND SO MAY ONE IT IS COMPUTED FROM. `($d->inputs // [])`
                # is a DefinedOr over an allocation pinned in the fallback's
                # arm; anchored at the call, the temporary read that
                # allocation above the branch that makes it. It is read after
                # that branch joins -- still before any later effect -- and
                # left live only when no join can be found.
                my ( @todo, %seen ) = ( ( $ref->{inputs} // [] )->@* );
                my $made;
                while ( defined( my $id = shift @todo ) ) {
                    next if $seen{$id}++ || $id == $version->{id};
                    my $m = $nodes->{$id} or next;
                    if ( defined $m->{control_in} || ( $m->{op} // '' ) eq 'Phi' ) {
                        $made = $m;
                        last;
                    }
                    push @todo, ( $m->{inputs} // [] )->@*;
                }
                # ONLY WHEN THE VERSION COMES FIRST. A join already behind the
                # version (`my $l = $x // []; push @$l, 9; scalar @$l` reads
                # after the push) leaves the anchor at the version. So does one
                # made on the way to it (`$g->{n}->@*` read at the store that
                # vivified `$g->{n}`).
                my ( @ahead, %past ) = $made ? ( $made->{id} ) : ();
                while ( $made && defined( my $id = shift @ahead ) ) {
                    if ( $id == $version->{id} ) { $made = undef; last }
                    next if $past{$id}++;
                    # (into a loop, not round it)
                    push @ahead, map { $_->{id} } grep { ( $_->{op} // '' ) ne 'Loop' || $_->{inputs}[0] == $id }
                        ( $ctrl_next{$id} // [] )->@*;
                }
                if ( $made && !$join ) {
                    my $made_join;
                    if ( ( $made->{op} // '' ) eq 'Phi' ) {
                        $made_join = $nodes->{ ( $made->{fields} // {} )->{region} // -1 };
                    }
                    else {
                        my ( @walk, %been ) = ( $made->{id} );
                        while ( !$made_join && defined( my $id = shift @walk ) ) {
                            next if $been{$id}++;
                            for my $c ( ( $ctrl_next{$id} // [] )->@* ) {
                                if ( ( $c->{op} // '' ) eq 'Region' ) { $made_join = $c; last }
                                push @walk, $c->{id};
                            }
                        }
                    }
                    next unless $made_join && ( $made_join->{op} // '' ) eq 'Region';
                    my ( @walk, %been ) = ( $made_join->{id} );
                    my $version_after;
                    while ( !$version_after && defined( my $id = shift @walk ) ) {
                        next if $been{$id}++;
                        $version_after = 1 if $id == $version->{id};
                        push @walk, map { $_->{id} } ( $ctrl_next{$id} // [] )->@*;
                    }
                    $join = $made_join unless $version_after;
                }
            }
            next if !$at_entry
                && $used_in_arm->( ( $join // $version )->{id}, $n->{id} );

            # A COPY IS SHADOWED BY A STORE ANYWHERE AFTER IT, in an arm or a
            # loop's body too: `my %p = %$h; for (...) { $h->{$k} = ... }`.
            my $next = $copy ? \%arm_next : \%ctrl_next;
            my ( @queue, %seen, $shadowed )
                = ( $at_entry ? $start->{id} : ( $join // $version )->{id} );
            while ( @queue && !$shadowed ) {
                my $id = shift @queue;
                next if $seen{$id}++;
                for my $c ( ( $next->{$id} // [] )->@* ) {
                    $shadowed = 1 if ( $c->{op} // '' )
                        =~ /\A(?:Assign|EntryWrite|CellWrite|Delete|ElemRestore|Call)\z/;
                    push @queue, $c->{id};
                }
            }
            next unless $shadowed || $aliases;

            for my $l ( grep { !exists $bound{ $_->{id} } } @arm_lists ) {
                $bound{ $l->{id} } = sprintf( '(%s)', join ', ', map {
                    $_ == $n->{id} ? $self->_expr_uncached($_) : $self->_expr($_)
                } ( $l->{inputs} // [] )->@* );
            }
            $bound{ $n->{id} } = sprintf( '%sstale%d', $dsig, $n->{id} );
            $alias_refs{ $n->{id} } = "stale$n->{id}" if $aliases;
            if ( $at_entry ) {
                my $var = $bound{ $n->{id} };
                $save_prologue .= sprintf( "my %s = %s;\n",
                    $var, $self->_expr_uncached( $n->{id} ) );
                next;
            }
            $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
            if ( $join ) {
                push $after_region{ $join->{id} }->@*, $n;
                push $stale_at_join{ $join->{id} }->@*, $n;
                next;
            }
            push $after_effect{ $version->{id} }->@*, $n;
        }        };
        $list_deref_pass->(1);

        # AN ELEMENT READ IN A LOOP, SPELLED AFTER A STORE, IS REFUSED. The
        # pass below leaves reads under a loop alone (binding one to a single
        # temporary froze a `while` condition), so a read at the iteration's
        # starting version -- MemStart, or the loop's memory Phi -- is spelled
        # wherever its value is used. When the body stores into the same
        # aggregate and the value is used after that store, the spelling reads
        # the stored element. Measured on
        #   my @a=(3,4); my $s=0; for (@a) { $_ *= 2; $s += $_ }
        # perl's sum is 14; the back edge spelled `$phi + ($a[$i] * 2)` after
        # `$a[$i] = ($a[$i] * 2)` and summed 28. A read the store alone
        # consumes (`$a[$i] = $a[$i] + 1`) is spelled before it and is fine.
        # Where it can, such a read is bound to a per-iteration temporary at
        # the top of the body instead (see $top below); the rest refuse.
        for my $loop ( grep { ( $_->{op} // '' ) eq 'Loop' } $self->_nodes_in_order ) {
            my ($body) = grep {
                ( $_->{op} // '' ) eq 'Proj'
                    && ( ( $_->{fields} // {} )->{index} // -1 ) == 0
                    && ( ( $_->{inputs} // [] )->[0] // -1 ) == $loop->{id}
            } $self->_nodes_in_order;
            next unless $body;
            my ( @queue, %seen, @stores ) = ( $body->{id} );
            while ( @queue ) {
                my $id = shift @queue;
                next if $seen{$id}++;
                for my $c ( ( $ctrl_next{$id} // [] )->@* ) {
                    push @stores, $c if ( $c->{op} // '' ) =~ /\A(?:Assign|Call)\z/;
                    push @queue, $c->{id};
                }
            }
            # A CALL WRITES AN ELEMENT IT IS PASSED, through $_[0]. Its
            # element arguments, through the pure nodes that yield them (a
            # ternary's arms), are its targets -- except the read itself: a
            # foreach or grep topic passed to a call is an alias, and spelled
            # after the call it sees the write, as perl's alias does
            # (`grep { big($_) } @_`, `$c->can(...)`).
            my $targets = sub ($s, $read) {
                my @in = ( $s->{inputs} // [] )->@*;
                return $nodes->{ $in[0] // -1 } // {} if ( $s->{op} // '' ) eq 'Assign';
                my ( @q, %qs, @t ) = @in;
                while ( @q ) {
                    my $id = shift @q;
                    next if !defined $id || $qs{$id}++;
                    my $x = $nodes->{$id} or next;
                    next if defined $x->{control_in};
                    if ( ( $x->{op} // '' ) eq 'Subscript' ) {
                        push @t, $x unless $x->{id} == $read;
                        next;
                    }
                    # A DEREFERENCE hands the call the array's elements, not
                    # the slot holding the reference: `sort { } @{ $r->{f} }`
                    # writes no `$r->{f}` (chalk's LLVM::_emit_class_registry_ir).
                    next if ( $x->{op} // '' ) eq 'PostfixDeref';
                    push @q, ( $x->{inputs} // [] )->@*;
                }
                return @t;
            };
            for my $n ( $self->_nodes_in_order ) {
                next unless ( $n->{op} // '' ) eq 'Subscript';
                # A PINNED READ is bound where it stands and spelled by its
                # binding, never re-read: `next if $s{$x}++` reads the old
                # value into `$eff23` before the store, and round-trips.
                next if defined $n->{control_in} || exists $bound{ $n->{id} };
                my @in = ( $n->{inputs} // [] )->@*;
                next unless defined $self->_mem_input($n);
                # (one copied out of @_ at the sub's entry is bound there, below)
                next if $args_copy->($n) && ( ( $nodes->{ $in[-1] } // {} )->{op} // '' ) eq 'MemStart';
                # A FOREACH ALIAS'S READ BY INDEX -- the arm a hole takes, an
                # `exists` over the same element choosing it -- is perl's alias
                # read where it is used: `$h{ k($x) } = $x` reads the right side
                # after k() changed the element (`1!=1!`), as the emission does
                # (chalk's LLVM::Context::_collect_positional_arg_reads).
                my @uses = ( $consumers{ $n->{id} } // [] )->@*;
                next if @uses && !grep {
                    my $e = $nodes->{ ( $_->{inputs} // [] )->[0] // -1 } // {};
                    !( ( $_->{op} // '' ) eq 'TernaryExpr'
                       && ( $e->{op} // '' ) eq 'Exists'
                       && ( $e->{inputs}[0] // -1 ) == $in[0]
                       && ( $e->{inputs}[1] // -1 ) == $in[1] )
                } @uses;
                my $v = $nodes->{ $in[-1] } or next;
                # A VERSION MADE IN THIS ITERATION -- a store on the body's
                # chain, or the Phi of a join in it -- is read where it is
                # spelled too. Only the stores after it are later than the read:
                # `if ($c) { $a[0] = 7 } my $y = $a[0]; $a[0] = 1` spelled $y
                # after the last store and printed 1 for 7.
                my $from;
                if ( $seen{ $v->{id} } ) { $from = $v->{id} }
                elsif ( ( $v->{op} // '' ) eq 'Phi' ) {
                    my $r = ( $v->{fields} // {} )->{region} // -1;
                    $from = $r if $r != $loop->{id} && $seen{$r}
                        && ( ( $nodes->{$r} // {} )->{op} // '' ) eq 'Region';
                }
                # A VERSION MADE BEFORE THE LOOP -- a package aggregate's
                # initialising store, when the body makes no memory Phi -- is
                # the iteration's starting version too, for a read in the body.
                my $before = !defined $from && $under_loop{ $n->{id} }
                    && defined $v->{control_in} && !$seen{ $v->{id} } && do {
                        my ( @bq, %bs ) = ( $v->{id} );
                        while ( @bq && !$bs{ $loop->{id} } ) {
                            my $id = shift @bq;
                            next if $bs{$id}++;
                            push @bq, map { $_->{id} } ( $ctrl_next{$id} // [] )->@*;
                        }
                        $bs{ $loop->{id} };
                    };
                next unless defined $from || $before
                    || ( $v->{op} // '' ) eq 'MemStart'
                    || ( ( $v->{op} // '' ) eq 'Phi'
                         && ( ( $v->{fields} // {} )->{region} // -1 ) == $loop->{id} );
                my @later = @stores;
                if ( defined $from ) {
                    my ( @fq, %fseen ) = ( $from );
                    while ( @fq ) {
                        my $id = shift @fq;
                        next if $fseen{$id}++;
                        push @fq, map { $_->{id} } ( $ctrl_next{$id} // [] )->@*;
                    }
                    @later = grep { $fseen{ $_->{id} } && $_->{id} != $from } @stores;
                }
                # TWO CONSTANT STRING HASH KEYS THAT DIFFER name two elements.
                # An array index can alias through a negative one, and a number
                # key through its spelling (`1` and `"1"`, `1.0`), so neither.
                my $str_key = sub ($id) {
                    my $k = $nodes->{$id} // {};
                    ( $k->{op} // '' ) eq 'Constant'
                        && ( ( $k->{fields} // {} )->{const_type} // '' ) eq 'string'
                        ? $k->{fields}{value} // '' : undef;
                };
                # ONLY IN A PLAIN HASH: a tie's FETCH and STORE decide which
                # keys alias (a case-folding tie makes `a` and `A` one), and
                # a refalias binds two keys to one scalar. So the hash is a
                # lexical no sub closes over, used by nothing but element
                # accesses, none of which is taken a reference to.
                my $plain_hash = sub ($id) {
                    my $h = $nodes->{$id} // {};
                    return 0 unless ( $h->{op} // '' ) =~ /\A(?:LexicalAccess|HashLiteral)\z/
                        && !( $h->{fields} // {} )->{shared};
                    for my $c ( ( $consumers{$id} // [] )->@* ) {
                        return 0 unless ( $c->{op} // '' ) eq 'Subscript'
                            && ( ( $c->{inputs} // [] )->[0] // -1 ) == $id;
                        return 0 if grep { ( $_->{op} // '' ) eq 'Ref' }
                            ( $consumers{ $c->{id} } // [] )->@*;
                    }
                    return 1;
                };
                # A CALL HANDED THE CONTAINER ITSELF -- the reference, `\@a`, the
                # flattened array -- may write any element through it: `$s =
                # $info->{n}; emit($info)` spelled `$info->{n}` after the call,
                # and printed what the call stored. An element passed is the
                # $targets rule's; a call merely reaching the container some
                # other way is not counted, as before.
                # NOR THE ELEMENT A FOREACH OR GREP READS BY ITS COUNTER: that
                # is perl's alias, and a call writing it through `$_` is seen
                # where it is used (`grep { ok1() } @$x`).
                my $iter_elem = ( ( ( $nodes->{ $in[1] // -1 } // {} )->{op} // '' ) eq 'Phi'
                         && ( $nodes->{ $in[1] }{fields}{region} // -1 ) == $loop->{id}
                         && grep { ( $_->{op} // '' ) eq 'Count'
                                   && ( $_->{inputs}[0] // -1 ) == $in[0] }
                            map { $nodes->{$_} // {} }
                            map { ( $_->{inputs} // [] )->@* }
                            grep { ( $_->{control_in} // -1 ) == $loop->{id} }
                            $self->_nodes_in_order );
                my $cont = $nodes->{ $in[0] } // {};
                my $passes_container = sub ($s) {
                    my ( @q, %qs ) = ( $s->{inputs} // [] )->@*;
                    while ( defined( my $id = shift @q ) ) {
                        next if $qs{$id}++;
                        return 1 if $id == $in[0];
                        my $x = $nodes->{$id} or next;
                        # ONLY THROUGH WHAT HANDS ITS OPERAND ON: a reference,
                        # a list, a ternary's arms, a merge, a lexical. An
                        # `exists` or count of it hands on a number.
                        next if defined $x->{control_in};
                        my $xop = $x->{op} // '';
                        my @xin = ( $x->{inputs} // [] )->@*;
                        if    ( $xop eq 'TernaryExpr' ) { push @q, @xin[ 1 .. $#xin ] }
                        elsif ( $xop =~ /\A(?:Ref|ArrayLiteral|HashLiteral|ListAppend|Phi|LexicalAccess)\z/ ) {
                            push @q, @xin;
                        }
                    }
                    0;
                };
                my %container_call;
                my @same = grep { ( grep {
                    my $t = $_;
                    my $tk = ( $t->{inputs} // [] )->[1] // -1;
                    ( $t->{op} // '' ) eq 'Subscript'
                        && ( ( $t->{inputs} // [] )->[0] // -1 ) == $in[0]
                        && !( ( ( $n->{fields} // {} )->{kind} // '' ) eq 'hash'
                              && $plain_hash->($in[0])
                              && defined $str_key->($in[1]) && defined $str_key->($tk)
                              && $str_key->($tk) ne $str_key->($in[1]) )
                } $targets->($_, $n->{id}) )
                    || ( !$iter_elem && ( $_->{op} // '' ) eq 'Call'
                         && ( ( $_->{fields} // {} )->{dispatch_kind} // '' ) ne 'builtin'
                         && $passes_container->($_)
                         && ++$container_call{ $_->{id} } ) } @later;
                # AN ITEM OF A WRITTEN LIST THAT IS A VARIABLE (`for my $y ($x)`)
                # is stored by the variable's name, in an arm too.
                my %item = map { my $f = $_->{fields}; ( "$f->{sigil}" . ( $f->{package} // '' ) . "::$f->{symbol}" => 1 ) }
                    grep { ( $_->{fields} // {} )->{place} && defined $_->{fields}{symbol} }
                    map { $nodes->{$_} // {} } ( $cont->{op} // '' ) eq 'ArrayLiteral' ? ( $cont->{inputs} // [] )->@* : ();
                my ( @named, %ns );
                my @nq = %item ? $from // $body->{id} : ();
                while ( defined( my $id = shift @nq ) ) {
                    next if $ns{$id}++;
                    for my $c ( grep { $_->{id} != $loop->{id} } ( $arm_next{$id} // [] )->@* ) {
                        push @nq, $c->{id};
                        next unless ( $c->{op} // '' ) =~ /\A(?:Assign|EntryWrite)\z/;
                        my $to = $nodes->{ ( $c->{inputs} // [] )->[0] // -1 } // {};
                        my $f  = $to->{fields} // {};
                        push @named, $c if ( $to->{op} // '' ) =~ /\A(?:LexicalAccess|EntryDef)\z/
                            && $item{ ( $f->{sigil} // '' ) . ( $f->{package} // '' ) . '::' . ( $f->{symbol} // '' ) };
                    }
                }
                push @same, @named;
                next unless @same;

                # Where the value lands: a loop Phi (the back edge, evaluated
                # last) or a chain statement. Pure nodes in between are walked.
                my ( @vq, %vseen, @roots ) = ( $n->{id} );
                my $carried;
                while ( @vq ) {
                    my $id = shift @vq;
                    next if $vseen{$id}++;
                    for my $c ( ( $consumers{$id} // [] )->@* ) {
                        if ( ( $c->{op} // '' ) eq 'Phi' ) {
                            # (an arm's value is spelled at the arm's end)
                            $carried = 1 if @named || ( ( $c->{fields} // {} )->{region} // -1 )
                                == $loop->{id};
                        }
                        # A `local` element's restore spells none of its
                        # inputs: the saved value is perl's to put back.
                        elsif ( ( $c->{op} // '' ) eq 'ElemRestore' ) { next }
                        elsif ( defined $c->{control_in} ) { push @roots, $c->{id} }
                        else                               { push @vq, $c->{id} }
                    }
                }
                my $late;
                for my $s ( @same ) {
                    my ( @aq, %after ) = ( map { $_->{id} } ( $ctrl_next{ $s->{id} } // [] )->@* );
                    while ( @aq ) {
                        my $id = shift @aq;
                        next if $after{$id}++;
                        push @aq, map { $_->{id} } ( $ctrl_next{$id} // [] )->@*;
                    }
                    $late ||= $carried || grep { $after{$_} } @roots;
                }
                next unless $late;
                # SO IT IS READ AT THE TOP OF THE BODY, into a per-iteration
                # temporary, when it reads the iteration's starting version
                # off a plain aggregate by operands that exist there: hoisted
                # out of a guard, a dereference could die, and an operand
                # made in the body is not made yet. NOR WHEN THE LOOP'S TEST
                # READS IT TOO: that runs before the body, and read the
                # temporary of the pass before (`while ($a[0] < 3)` ran once
                # more).
                # NOR WHEN IT IS AN ALIAS'S VALUE, written back to the
                # aggregate, beside another store into it: perl's alias sees
                # that store, the carried value does not (`$x .= "y"; $a[0] =
                # "q"; $s .= $x` gave 1y for q). Any store: one through a
                # reference is the same aggregate too. AN ALIAS IS ALSO THE
                # READ A FOREACH MAKES of the array it counts, by its counter:
                # a `substr($a[0], ...)` before `$s .= $x` is perl's to see.
                my $writeback = sub ($s) { ( $s->{op} // '' ) eq 'Assign'
                    && $vseen{ ( $s->{inputs} // [] )->[1] // -1 } };
                my $alias = ( grep { $writeback->($_) } @same ) || $iter_elem && !@named;
                # AND ONLY OVER A PLAIN AGGREGATE, through its merges: one
                # tied, refaliased or referenced reads elsewhere than its
                # elements say (`\$h{b} = \$h{a}` arrives as a whole-hash
                # store).
                # $plain_with->(1) ALSO PASSES THE CONTAINER, OR A REFERENCE TO
                # IT, HANDED STRAIGHT TO A CALL COUNTED ABOVE (`esc(\@chars)`):
                # its stores are that call's. One handed anywhere else may
                # have tied it (`t(\%h)` before the loop).
                my $plain_with = sub ($whole_ref) {
                    my ( @pq, %ps, $ok ) = ( $in[0] );
                    $ok = 1;
                    while ( $ok && defined( my $id = shift @pq ) ) {
                        next if $ps{$id}++;
                        my $p = $nodes->{$id} // {};
                        $ok = 0, last if ( $p->{fields} // {} )->{shared};
                        push @pq, ( $p->{inputs} // [] )->@* if ( $p->{op} // '' ) eq 'Phi';
                        for my $c ( ( $consumers{$id} // [] )->@* ) {
                            my $cop = $c->{op} // '';
                            if ( $cop eq 'Phi' ) { push @pq, $c->{id}; next }
                            next if $cop =~ /\A(?:Count|ListAppend)\z/;
                            next if $whole_ref && $cop =~ /\A(?:Loop|Region|Proj|PostfixDeref)\z/;
                            # ...NOR A COPY OF IT (`my %then = %pre`) or a read of
                            # its keys or values.
                            next if $whole_ref && $id == $in[0]
                                && ( $cop =~ /\A(?:Array|Hash)Literal\z/
                                     || ( $cop eq 'Call'
                                          && ( ( $c->{fields} // {} )->{dispatch_kind} // '' ) eq 'builtin'
                                          && ( ( $c->{fields} // {} )->{name} // '' ) =~ /\A(?:keys|values)\z/ ) );
                            # ...NOR A STATEMENT FOLLOWING IT ON THE CHAIN, nor a
                            # pure node only a counted call takes.
                            next if $whole_ref && $id == $in[0]
                                && ( ( ( $c->{control_in} // -1 ) == $id
                                       && !grep { $_ == $id } ( $c->{inputs} // [] )->@* )
                                     || ( !defined $c->{control_in}
                                          && ( $consumers{ $c->{id} } // [] )->@*
                                          && !grep { !$container_call{ $_->{id} } }
                                                ( $consumers{ $c->{id} } // [] )->@* ) );
                            next if $whole_ref && $id == $in[0]
                                && ( $container_call{ $c->{id} }
                                     || ( $cop eq 'Ref'
                                          && !grep { !$container_call{ $_->{id} } }
                                                ( $consumers{ $c->{id} } // [] )->@* ) );
                            $ok = 0, last unless $cop eq 'Subscript'
                                && ( $c->{inputs}[0] // -1 ) == $id
                                && !grep { ( $_->{op} // '' ) eq 'Ref' }
                                       ( $consumers{ $c->{id} } // [] )->@*;
                        }
                    }
                    $ok;
                };
                my $plain = $plain_with->(0);
                # A VERSION MADE IN THIS ITERATION anchors it instead: right
                # after that store (or join), where an operand made before it
                # exists too.
                my %past;
                if ( defined $from ) {
                    my ( @fq, %fs ) = ( $from );
                    while ( defined( my $id = shift @fq ) ) {
                        next if $fs{$id}++;
                        push @fq, map { $_->{id} } ( $ctrl_next{$id} // [] )->@*;
                    }
                    %past = map { $_ => 1 } grep { !$fs{$_} } keys %seen;
                    $past{$from} = 1;
                }
                my $top = !( grep { !$seen{$_} } @roots )
                    && !( $alias && grep { !$writeback->($_) } @stores )
                    && $plain && ( ( $nodes->{ $in[0] } // {} )->{op} // '' )
                        =~ /\A(?:LexicalAccess|ArrayLiteral|HashLiteral|Phi)\z/
                    && !grep {
                        my ( @oq, %os, $made ) = ( $_ );
                        while ( defined( my $id = shift @oq ) ) {
                            next if $os{$id}++;
                            my $o = $nodes->{$id} // {};
                            $made = 1, last if defined $o->{control_in} && $seen{$id}
                                && !$past{$id};
                            push @oq, ( $o->{inputs} // [] )->@*
                                unless defined $o->{control_in}
                                    || ( $o->{op} // '' ) eq 'Phi';
                        }
                        $made
                    } @in[ 0 .. $#in - 1 ];
                # OR WHERE ITS LAST OPERAND IS MADE in the iteration, when that
                # is no earlier than its version and no arm stands between:
                # perl reads it there, unguarded, so a dereference that dies
                # dies on perl's path too.
                # REACHED THROUGH ARMS AND NESTED LOOPS: a use in a grep's body
                # inside this one comes after the anchor too.
                my $reach = sub ($a) {
                    my ( @rq, %rs ) = ( $a );
                    while ( defined( my $id = shift @rq ) ) {
                        next if $rs{$id}++;
                        push @rq, map { $_->{id} } ( $arm_next{$id} // [] )->@*;
                    }
                    \%rs;
                };
                if ( !$top && !$alias && $plain_with->(1)
                     && !( grep { !$reach->( $body->{id} )->{$_} } @roots ) ) {
                    my ( @oq, %os, @made ) = @in[ 0 .. $#in - 1 ];
                    while ( defined( my $id = shift @oq ) ) {
                        next if $os{$id}++;
                        my $o = $nodes->{$id} // {};
                        if ( defined $o->{control_in} ) {
                            push @made, $id if $seen{$id} && !$past{$id};
                            next;
                        }
                        push @oq, ( $o->{inputs} // [] )->@* unless ( $o->{op} // '' ) eq 'Phi';
                    }
                    push @made, $from if defined $from && !@made;
                    # NOTHING MADE IN THE ITERATION, over a named lexical
                    # aggregate: read at the top of the body. An element of
                    # one neither dies nor autovivifies, so no guard need
                    # come first (`$chars[$k+1]` before `esc(\@chars, ...)`).
                    if ( !@made && !( $cont->{fields} // {} )->{shared}
                         && ( ( ( $cont->{op} // '' ) eq 'LexicalAccess'
                                && ( ( $cont->{fields} // {} )->{sigil} // '' ) =~ /\A[\@%]\z/ )
                              || ( ( $cont->{op} // '' ) =~ /\A(?:Array|Hash)Literal\z/
                                   && defined( ( $cont->{fields} // {} )->{symbol} ) ) ) ) {
                        $top = 1;
                    }
                    my ($last) = grep { my $m = $_; !grep { !$reach->($_)->{$m} } @made } @made;
                    # ITS VERSION COMES BEFORE THE STORES, so perl read it
                    # before them too: an `if` after the first is no guard of
                    # it, though its use is in the arm (`push @l, "$s = $e" if
                    # defined $e`).
                    my %stop = map { $_->{id} => 1 } @same;
                    my $if_first = defined $last && do {
                        my ( @iq, %is, $hit ) = ( $last );
                        while ( !$hit && defined( my $id = shift @iq ) ) {
                            next if $is{$id}++ || $stop{$id};
                            $hit = 1 if ( ( $nodes->{$id} // {} )->{op} // '' ) eq 'If';
                            push @iq, map { $_->{id} } ( $ctrl_next{$id} // [] )->@*;
                        }
                        $hit;
                    };
                    if ( defined $last && ( ( $nodes->{$last} // {} )->{op} // '' ) ne 'Region'
                         && ( !$if_first || !$used_in_arm->( $last, $n->{id} ) )
                         && !grep { !$reach->($last)->{$_} } @roots ) {
                        $top  = 1;
                        $from = $last;
                    }
                }
                # WITH NO ANCHOR, A CALL HANDED THE CONTAINER is left as it was
                # before the rule existed: such a call more often changes what
                # the element refers to than the element (`$self->{var_table}`
                # read beside `$self->_emit`), and refusing every one took a
                # dozen of chalk's modules out. Only a store or an element
                # passed refuses.
                next if !$top && !grep { !$container_call{ $_->{id} } } @same;
                die "GAP: an element read in a loop is spelled after a store"
                  . " to its aggregate in the same iteration\n" unless $top;
                $bound{ $n->{id} } = sprintf( '$stale%d', $n->{id} );
                $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
                if ( defined $from
                     && ( ( $nodes->{$from} // {} )->{op} // '' ) eq 'Region' ) {
                    push $after_region{$from}->@*, $n;
                }
                else { push $after_effect{ $from // $body->{id} }->@*, $n }
            }
        }

        # AN ELEMENT READ GOES STALE THE SAME WAY. `my $z = $a[0]; $a[0] = 1;
        # print $z` printed 1 for perl's 4: the Subscript carries the memory
        # version it read at, and the emission spelled it `$a[0]` at the
        # print, after the store. An element can be written through a
        # reference or by a callee through @_, so -- as for a demoted lexical
        # -- any later store or call on the chain counts.
        #
        # A read at the ENTRY version has no effect to follow; it is bound in
        # the save prologue, which runs after the aggregate declarations. Its
        # operands must exist there, so only constants and the aggregates the
        # prologue declares are allowed; anything else is left unbound.
        #
        # SO DOES A COUNT. `my $id = scalar @states; push @states, {...};
        # return $id` returned one more than perl: spelled at the return the
        # Count counted the push (chalk's LR0DFA::_register_state). A field
        # aggregate exists in the prologue too, spelled `@states`, and
        # counting it cannot die.
        for my $n ( sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order ) {
            my $rop = $n->{op} // '';
            # SO DOES A KEYS OR VALUES OF A NAMED AGGREGATE, a list: `my $s =
            # join ",", sort keys %h; add(\%h)` spelled the keys after the
            # call wrote through its reference (a dereference is the list
            # pass's, below).
            my $list_call = $rop eq 'Call'
                && ( $n->{fields} // {} )->{memory_input}
                && ( ( $n->{fields} // {} )->{name} // '' ) =~ /\A(?:keys|values)\z/
                && ( ( ( $nodes->{ ( $n->{inputs} // [] )->[0] // -1 } // {} )->{op} // '' )
                     =~ /\A(?:Array|Hash)Literal\z/ );
            # SO DOES A READ OF A REFERENT'S CLASS: `my $r = ref($h); bless $h,
            # "K"; print $r` spelled `ref($h)` at the print, after the bless,
            # and printed K for perl's HASH. The RefType, or the `blessed` or
            # `reftype` Call, carries the memory it read at.
            my $class_read = $rop eq 'RefType'
                || $rop eq 'Call' && ( $n->{fields} // {} )->{memory_input}
                   && B::SoN::EffectTable::reads_at_version( ( $n->{fields} // {} )->{name} );
            next unless $rop eq 'Subscript' || $rop eq 'Count' || $list_call || $class_read;
            # A COUNT OVER A DEREFERENCE is the list-read pass's, below: it
            # binds the list, and the count reads that.
            next if $rop eq 'Count'
                && ( ( $nodes->{ ( $n->{inputs} // [] )->[0] // -1 } // {} )->{op} // '' )
                    eq 'PostfixDeref';
            next if exists $bound{ $n->{id} };
            # A READ NOTHING CONSUMES is dead: bound, its temporary was spelled
            # where its aggregate does not exist.
            next unless ( $consumers{ $n->{id} } // [] )->@*;
            # (a class name is a string of its own: nothing aliases it)
            next unless $class_read || $args_copy->($n) || $safe_read->( $n->{id} );
            # MEMORY BY ITS NAME (memory_input), not by _is_memory: a call
            # that is a memory barrier produces a version without consuming
            # one, so _is_memory does not recognise it, and a read after it is
            # exactly the read that goes stale.
            my @in = ( $n->{inputs} // [] )->@*;
            next unless $list_call || $class_read && $rop eq 'Call' || defined $self->_mem_input($n);
            my $version = $nodes->{ $in[-1] } or next;
            # A READ PINNED WHERE IT STANDS (it may die) is a memory version
            # that changes nothing: the memory it reads is the memory after it.
            # (`my $k = join ",", @$ids; my $n = scalar @states` reads @states
            # at the entry still.)
            # (Not a tied aggregate's, a `my` or package one's: its FETCH is a call.)
            while ( ( $version->{op} // '' ) =~ /\A(?:Subscript|Exists|PostfixDeref|Count|Ref)\z/
                    && defined $version->{control_in}
                    && ( ( $nodes->{ ( $version->{inputs} // [] )->[0] // -1 } // {} )->{op} // '' ) !~ /\A(?:LexicalAccess|EntryDef)\z/ ) {
                my $before = $nodes->{ ( $version->{inputs} // [] )->[-1] // -1 } or last;
                $version = $before;
            }

            # A JOIN'S MEMORY Phi IS NOT THE ENTRY VERSION. It has no
            # control_in either, and taken for entry, `if ($c) { $a[0] = 7 }
            # print $a[0]` bound the read in the prologue, above the store,
            # and printed 1 for 7. The read is correct where the branch has
            # merged, so it is bound at the Region.
            my ($join, $merge);
            if ( ( $version->{op} // q{} ) eq q{Phi} ) {
                my $r = $nodes->{ ( $version->{fields} // {} )->{region} // -1 } // {};
                $join = $r if ( $r->{op} // q{} ) eq q{Region};
                $merge = 1 if $join;
                # NOR IS A LOOP'S. A read of it outside the loop happens at the
                # loop's exit: taken for entry, `push @a, 1; for (...) { $h{a}
                # = 9 } print $h{a}` bound the read in the prologue, above the
                # push, and printed the pre-loop value.
                # A READ INDEXED BY THE LOOP'S OWN Phi is a pass's read -- a
                # map's element, whose body is no chain -- and stays put.
                if ( ( $r->{op} // q{} ) eq q{Loop} ) {
                    my ( @dq, %ds, $per_pass ) = @in[ 0 .. $#in - 1 ];
                    while ( defined( my $id = shift @dq ) ) {
                        next if $ds{$id}++;
                        my $d = $nodes->{$id} // {};
                        $per_pass = 1, last if ( $d->{op} // q{} ) eq q{Phi}
                            && ( ( $d->{fields} // {} )->{region} // -1 ) == $r->{id};
                        push @dq, ( $d->{inputs} // [] )->@* unless defined $d->{control_in};
                    }
                    next if $per_pass;
                    my $exit = $self->_loop_join( $r->{id} );
                    next unless defined $exit;
                    $join = $nodes->{$exit};
                }
            }
            # NOR IS ONE INDEXED BY A LOOP'S Phi read above that loop. At a
            # store before the loop -- one in an eval body -- `$l[$i]` of a
            # foreach was spelled where $i does not exist, and corpus 006 did
            # not compile. Read in the loop, where its index is, unless the
            # version itself is in that loop's body.
            # (At an if's or an eval's merge too: an eval's end is a memory
            # version of its own, and the read was bound there, above the loop.)
            if ( !$join || $merge ) {
                my ( @lq, %ls, @loops ) = @in[ 0 .. $#in - 1 ];
                while ( defined( my $id = shift @lq ) ) {
                    next if $ls{$id}++;
                    my $d = $nodes->{$id} // {};
                    if ( ( $d->{op} // q{} ) eq q{Phi} ) {
                        my $lr = $nodes->{ ( $d->{fields} // {} )->{region} // -1 } // {};
                        push @loops, $lr->{id} if ( $lr->{op} // q{} ) eq q{Loop};
                        next;
                    }
                    push @lq, ( $d->{inputs} // [] )->@* unless defined $d->{control_in};
                }
                if ( @loops ) {
                    # Behind the version, along control: the loops it is inside.
                    my ( @bq, %bs, %behind ) = ( $version->{id} );
                    while ( defined( my $id = shift @bq ) ) {
                        next if $bs{$id}++;
                        my $b = $nodes->{$id} // {};
                        $behind{$id} = 1;
                        push @bq, $b->{control_in} if defined $b->{control_in};
                        push @bq, ( $b->{inputs} // [] )->@*
                            if ( $b->{op} // q{} ) =~ /\A(?:Proj|Region)\z/;
                    }
                    next if grep { !$behind{$_} } @loops;
                }
            }
            my $at_entry = !defined $version->{control_in};
            $at_entry = 0 if $join;
            # AN OPERAND MADE ON THE CHAIN -- an anonymous `[4]` -- is the
            # anchor instead: the read is correct right after it exists.
            my @made = grep { defined( ( $nodes->{$_} // {} )->{control_in} ) }
                @in[ 0 .. $#in - 1 ];
            if ( $at_entry && @made == 1 ) {
                $version  = $nodes->{ $made[0] };
                $at_entry = 0;
            }
            # A COUNT AT THE ENTRY VERSION IS THE SAME ON EVERY PASS: no store
            # has happened by then, and its operand is an aggregate. A loop
            # after it reads the store that took it as a memory version, and
            # that marked the Count as read under the loop.
            # So is a value copied out of @_ there.
            next if $under_loop{ $n->{id} } && !( $at_entry && ( $rop eq 'Count' || $args_copy->($n) ) );
            if ( $at_entry ) {
                my $in_prologue = sub ($id) {
                    my $c  = $nodes->{$id} // {};
                    my $op = $c->{op} // '';
                    # A literal of constants only: one holding an effect's
                    # value is declared after that effect, not in the
                    # prologue (`my @c = caller(0)` was, and the read of
                    # $c[1] landed above it).
                    # A SHARED AGGREGATE a sub closes over is declared above
                    # the subs, so it exists in the sub's prologue.
                    # A PACKAGE one needs no declaration at all.
                    # A REFERENCE to one of these exists there too: `$r->[0]`
                    # over `my $r = \@a` is spelled `(\@a)->[0]`.
                    return 1 if $rop eq 'Count' && $op eq 'FieldAccess'
                        && $self->_expr($id) =~ /\A[\@%]\w+\z/;
                    return ( $op eq 'Constant'
                       || ( $op eq 'ArgsSource' && $args_copy->($n) )
                       || ( $op eq 'LexicalAccess' && ( $c->{fields} // {} )->{shared} )
                       || $op eq 'EntryDef'
                       || ( $op eq 'Ref' && ( $c->{inputs} // [] )->@* == 1
                            && __SUB__->( $c->{inputs}[0] ) )
                       || ( $op =~ /\A(?:Array|Hash)Literal\z/
                            && defined( ( $c->{fields} // {} )->{symbol} )
                            && !$self->_is_pinned_aggregate($c)
                            && !grep { ( ( $nodes->{$_} // {} )->{op} // '' ) ne 'Constant' }
                                   ( $c->{inputs} // [] )->@* ) );
                };
                next if grep { !$in_prologue->($_) } @in[ 0 .. $#in - 1 ];
            }

            # A READ USED ONLY INSIDE AN `if` ARM is not bound ahead of it: the
            # arm may declare what it reads (`my @caller = caller(0)` in an
            # else, read as $caller[1] there), and a store the arm makes is not
            # one the pass before it sees. The anchor's own chain stops at the
            # arm's Proj.
            next if !$at_entry
                && $used_in_arm->( ( $join // $version )->{id}, $n->{id} );

            my ( @queue, %seen, $shadowed )
                = ( $at_entry ? $start->{id} : ( $join // $version )->{id} );
            while ( @queue && !$shadowed ) {
                my $id = shift @queue;
                next if $seen{$id}++;
                # (into a loop's body too: `my $y = $a[0]; for (...) { $a[0]++ } $y`)
                for my $c ( ( $arm_next{$id} // [] )->@* ) {
                    # A COUNT IS SHADOWED ONLY BY A CALL ON THE CHAIN. A call
                    # with no memory input is not one the Count's version
                    # orders it against: `undef *v` carries none, and bound
                    # before it `scalar(@v)` counted the array it cleared.
                    # (A SUB CALL carries none either and IS a version -- the
                    # producer's _call_memory_barrier: `my $a = %g ? 1 : 0;
                    # add("k"); my $b = %g ? 1 : 0` counted %g twice after
                    # the call that stores into it.)
                    $shadowed = 1 if ( $c->{op} // '' )
                        =~ /\A(?:Assign|EntryWrite|CellWrite|Delete|ElemRestore|Call)\z/
                        && !( $rop eq 'Count' && ( $c->{op} // '' ) eq 'Call'
                               && !( $c->{fields} // {} )->{memory_input}
                               && !$self->_is_barrier_call( $c->{id} ) );
                    push @queue, $c->{id};
                }
            }
            next unless $shadowed;

            # AN AGGREGATE'S READ IS HELD IN AN AGGREGATE: `$stale = @p` kept
            # its count, and the join after it printed `2` for `5 1 2`.
            my $sg = ( ( $n->{fields} // {} )->{sigil} // '$' ) =~ /\A[\@%]\z/
                ? $n->{fields}{sigil} : $list_call && ( $n->{fields}{want} // '' ) ne 'scalar' ? '@' : '$';
            $bound{ $n->{id} } = sprintf( '%sstale%d', $sg, $n->{id} );
            if ( $at_entry ) {
                # READ OUT FIRST: _expr_uncached unbinds the node while it
                # spells it, and sprintf would see the alias change.
                my $var = $bound{ $n->{id} };
                $save_prologue .= sprintf( "my %s = %s;\n",
                    $var, $self->_expr_uncached( $n->{id} ) );
                next;
            }
            $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
            if ( $join ) {
                push $after_region{ $join->{id} }->@*, $n;
                push $stale_at_join{ $join->{id} }->@*, $n;
                next;
            }
            push $after_effect{ $version->{id} }->@*, $n;
        }

        # A READ USED IN ONE ARM, OR ONE PASS, AFTER A STORE IN IT, is taken at
        # the top of that arm, where the version it names still stands: `if
        # ($c) { my $i = $a[0]; $a[$i] = 1; $x = $a[$i] }` read $a[0] again
        # after the store, and `for (...) { my $n = keys %h; $h{$_} = 1; print
        # $n }` counted the key just stored. Only a named or freshly made
        # aggregate's, whose read cannot die, and only against a store that
        # names it; the passes above took every other read.
        my @arms;
        for my $p ( grep { ( $_->{op} // '' ) eq 'Proj' } $self->_nodes_in_order ) {
            my $head = $nodes->{ ( $p->{inputs} // [] )->[0] // -1 } // {};
            my $loop = ( $head->{op} // '' ) eq 'Loop';
            next unless $loop ? !( ( $p->{fields} // {} )->{index} // 0 ) : ( $head->{op} // '' ) eq 'If';
            my ( @q, %in ) = ( $p->{id} );
            while ( defined( my $id = shift @q ) ) {
                next if $in{$id}++;
                push @q, map { $_->{id} } grep {
                    $_->{id} != $head->{id}
                    && !( ( $_->{op} // '' ) eq 'Region'
                          && ( $_->{head} // ( $_->{fields} // {} )->{head} // -1 ) == $head->{id} )
                } ( $arm_next{$id} // [] )->@*;
            }
            push @arms, { top => $p->{id}, in => \%in, loop => $loop ? $head->{id} : undef };
        }
        @arms = sort { keys $a->{in}->%* <=> keys $b->{in}->%* || $a->{top} <=> $b->{top} } @arms;
        for my $n ( @arms ? sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order : () ) {
            my ( $rop, $rf ) = ( $n->{op} // '', $n->{fields} // {} );
            my @in = ( $n->{inputs} // [] )->@*;
            next unless @in && $rop =~ /\A(?:Subscript|Count)\z/
                || $rop eq 'Call' && $rf->{memory_input} && ( $rf->{name} // '' ) =~ /\A(?:keys|values)\z/;
            next if defined $n->{control_in} || exists $bound{ $n->{id} } || !$safe_read->( $n->{id} );
            next unless $rop eq 'Call' || defined $self->_mem_input($n);
            my $agg = $nodes->{ $in[0] } // {};
            next unless ( $agg->{op} // '' ) =~ /\A(?:LexicalAccess|ArrayLiteral|HashLiteral|EntryDef)\z/;
            my $store = sub ($s) {
                my $op = $s->{op} // '';
                my $to = ( $s->{inputs} // [] )->[0] // -1;
                return $to == $in[0] if $op eq 'Call' && ( $s->{fields} // {} )->{memory_input};
                return 0 unless $op =~ /\A(?:Assign|Delete|ElemRestore)\z/;
                return $to == $in[0] || ( ( $nodes->{$to} // {} )->{op} // '' ) eq 'Subscript'
                    && ( $nodes->{$to}{inputs}[0] // -1 ) == $in[0];
            };
            # WHERE ITS VALUE IS SPELLED: a statement, or the end of a merge's arm.
            my ( @q, %seen, %use, %end, %carried ) = ( $n->{id} );
            while ( defined( my $id = shift @q ) ) {
                next if $seen{$id}++;
                for my $c ( ( $consumers{$id} // [] )->@* ) {
                    if ( defined $c->{control_in} ) { $use{ $c->{id} } = 1; next }
                    if ( ( $c->{op} // '' ) ne 'Phi' ) { push @q, $c->{id}; next }
                    my $r = $nodes->{ ( $c->{fields} // {} )->{region} // -1 } // {};
                    if ( ( $r->{op} // '' ) eq 'Loop' ) { $carried{ $r->{id} } = 1; next }
                    $end{ $r->{inputs}[$_] // -1 } = 1 for grep { $c->{inputs}[$_] == $id } 0 .. $#{ $c->{inputs} };
                }
            }
            my $version = $nodes->{ $in[-1] } or next;
            my $region  = ( $version->{op} // '' ) eq 'Phi' ? ( $version->{fields} // {} )->{region} : undef;
            my $from = $region // ( defined $version->{control_in} ? $version->{id}
                : ( $version->{op} // '' ) eq 'MemStart' ? $start->{id} : next );
            my $apart;
            for my $arm (@arms) {
                my $inside = $arm->{in};
                next if $inside->{$from} || grep( { !$inside->{$_} } keys %use, keys %end )
                    || grep { $_ != ( $arm->{loop} // -1 ) } keys %carried;
                # (what it reads by must exist there)
                my ( @o, %os, $made ) = @in[ 0 .. $#in - 1 ];
                while ( !$made && defined( my $id = shift @o ) ) {
                    next if $os{$id}++;
                    my $o  = $nodes->{$id} // {};
                    my $at = defined $o->{control_in} ? $id
                        : ( $o->{op} // '' ) eq 'Phi' ? ( $o->{fields} // {} )->{region} : undef;
                    if ( defined $at ) { $made = $inside->{$at}; next }
                    push @o, ( $o->{inputs} // [] )->@*;
                }
                last if $made;
                # (nor may a store stand between its version and the arm)
                my ( @b, %bs, $reached, $stored ) = ( $nodes->{ $arm->{top} }{inputs}[0] );
                while ( defined( my $id = shift @b ) ) {
                    if ( $id == $from ) { $reached = 1; next }
                    next if $bs{$id}++;
                    my $x = $nodes->{$id} // {};
                    $stored = 1 if $store->($x);
                    push @b, $x->{control_in} // (), ( $x->{op} // '' ) =~ /\A(?:Proj|Region)\z/ ? ( $x->{inputs} // [] )->@* : ();
                }
                last unless $reached;
                $apart = 1, next if $stored;
                # AN ELEMENT READ BY A FOREACH'S COUNTER is perl's alias, and sees the store.
                last if $rop eq 'Subscript' && defined $arm->{loop}
                    && ( ( $nodes->{ $in[1] } // {} )->{op} // '' ) eq 'Phi';
                my $late;
                for my $s ( grep { $store->($_) } map { $nodes->{$_} // () } keys %$inside ) {
                    my ( @fq, %after ) = map { $_->{id} } ( $arm_next{ $s->{id} } // [] )->@*;
                    while ( defined( my $id = shift @fq ) ) {
                        next if !$inside->{$id} || $after{$id}++;
                        push @fq, map { $_->{id} } ( $arm_next{$id} // [] )->@*;
                    }
                    $late = 1 if %carried || $end{ $s->{id} } || grep { $after{$_} } keys %use, keys %end;
                }
                last unless $late;
                $bound{ $n->{id} } = sprintf '%sstale%d', ( $rop eq 'Call' && ( $rf->{want} // '' ) ne 'scalar' ? '@' : '$' ), $n->{id};
                $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
                push $after_effect{ $arm->{top} }->@*, $n;
                last;
            }
            # (a store between it and the arm: read at its own version)
            if ( $apart && !exists $bound{ $n->{id} } && !$under_loop{ $n->{id} } && $from != $start->{id} ) {
                $bound{ $n->{id} } = sprintf '%sstale%d', ( $rop eq 'Call' && ( $rf->{want} // '' ) ne 'scalar' ? '@' : '$' ), $n->{id};
                $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
                push( ( defined $region ? $after_region{$from} : $after_effect{$from} )->@*, $n );
                push $stale_at_join{$from}->@*, $n if defined $region;
            }
        }

        # A READ THROUGH A SCALAR REFERENCE GOES STALE THE SAME WAY. `my $a =
        # $$r; $$r += 1; print $a` printed 2 for perl's 1: the PostfixDeref
        # carries the memory version it read at, and the emission spelled it
        # `$$r` at the print, after the store. Only a read at a version on the
        # chain is bound; one at the entry version is left as it was.
        #
        # ANY CONSUMER BUT A USER SUB IS SAFE: the producer pins only a deref
        # perl compiled as an rvalue (no OPf_MOD), so nothing writes through
        # it -- except a callee aliasing it through @_.
        for my $n ( sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order ) {
            next unless ( $n->{op} // '' ) eq 'PostfixDeref';
            next unless ( ( $n->{fields} // {} )->{sigil} // '' ) eq '$';
            next if exists $bound{ $n->{id} };
            next if grep {
                ( $_->{op} // '' ) eq 'Call'
                    && ( ( $_->{fields} // {} )->{dispatch_kind} // '' ) ne 'builtin'
            } ( $consumers{ $n->{id} } // [] )->@*;
            next if $under_loop{ $n->{id} };
            # NOR A GUARDED ONE. Unlike an element read, a deref DIES on a
            # non-reference under strict refs, so hoisting it out of `$r ?
            # $$r : 'n'`, `ref $r && $$r` or `$a = $$r if $r` ran it on the
            # path its guard exists to skip. Any route to a consumer through a
            # conditional operand leaves it where it is.
            my ( @uses, %used, $guarded ) = ( $n->{id} );
            while ( @uses && !$guarded ) {
                my $id = shift @uses;
                next if $used{$id}++;
                for my $c ( ( $consumers{$id} // [] )->@* ) {
                    my $op = $c->{op} // '';
                    my @at = grep { $c->{inputs}[$_] == $id } 0 .. $#{ $c->{inputs} };
                    $guarded = 1 if $op eq 'Phi'
                        || ( $op =~ /\A(?:TernaryExpr|And|Or|DefinedOr)\z/
                             && grep { $_ > 0 } @at );
                    push @uses, $c->{id};
                }
            }
            next if $guarded;
            my @in = ( $n->{inputs} // [] )->@*;
            next unless @in == 2;
            my $version = $nodes->{ $in[-1] } or next;
            next unless defined $version->{control_in};
            # OR GUARDED BY CONTROL: a use in an `if` arm the version's own
            # chain does not reach. `unless (!$r) { print $$r }` was bound
            # before the test and dereferenced undef.
            next if $used_in_arm->( $version->{id}, $n->{id} );

            my ( @queue, %seen, $shadowed ) = ( $version->{id} );
            while ( @queue && !$shadowed ) {
                my $id = shift @queue;
                next if $seen{$id}++;
                for my $c ( ( $ctrl_next{$id} // [] )->@* ) {
                    $shadowed = 1 if ( $c->{op} // '' )
                        =~ /\A(?:Assign|EntryWrite|CellWrite|Delete|ElemRestore|Call)\z/;
                    push @queue, $c->{id};
                }
            }
            next unless $shadowed;

            # AN AGGREGATE'S READ IS HELD IN AN AGGREGATE: `$stale = @p` kept
            # its count, and the join after it printed `2` for `5 1 2`.
            my $sg = ( ( $n->{fields} // {} )->{sigil} // '$' ) =~ /\A[\@%]\z/
                ? $n->{fields}{sigil} : '$';
            $bound{ $n->{id} } = sprintf( '%sstale%d', $sg, $n->{id} );
            $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
            push $after_effect{ $version->{id} }->@*, $n;
        }

        $list_deref_pass->(0);

        # DECLARED AT THE TOP, ASSIGNED AT THE VERSION. The assignment has to
        # land where the value is still correct, and that position can be inside
        # a nested block -- an `eval { }` body, a branch arm -- while the READ is
        # outside it. Declaring with `my` at the site scoped the temporary to
        # that block and the use outside it saw an undeclared package variable:
        # measured on perl's t/base/rs.t, `my $stale17` was declared inside
        # `eval { }` and read in both arms of the `if` that followed, so the
        # test counter printed empty and then restarted at 1.
        #
        # %hoisted is the existing answer to exactly this -- it is what a join
        # Phi uses, for the same reason ("a join outlives the branch that
        # assigns into it") -- so the declaration goes there and the site emits
        # a bare assignment.
        #
        # A read at the ENTRY version has no producing effect on the chain, so
        # it goes in the prologue with the `local` saves, where `my` is safe.
        # ANCHORED TO THE LAST STORE TO THIS NAME, not to whatever produced the
        # read's memory version. The version's producer can be a store to an
        # UNRELATED variable, and pinning there places the assignment somewhere
        # the value was already correct -- possibly inside a block that never
        # completes.
        #
        # Measured on perl's t/base/rs.t: the read of `$test_count` was pinned to
        # the `$/ = \0` store INSIDE `eval { }`, so the assignment landed after a
        # statement that dies. The eval caught it, the assignment never ran, and
        # every test in the sub printed an empty number.
        #
        # The value only stops being correct when the name is written, so the
        # nearest preceding write to THIS name is the only anchor that matters.
        # With no such write the entry value is still live and the prologue is
        # where it belongs.
        for my $n ( @stale_reads ) {
            # Filed after the first walk, which flushes %after_region as it
            # goes: filed now, a re-walk for any other binding dropped it.
            if ( defined $stale_join{ $n->{id} } ) {
                $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
                next;
            }
            my $f = { ( $n->{fields} // {} )->%*, _stamp => $n->{stamp} };
            my ( @queue, %seen, $anchor ) = ( ( $n->{inputs} // [] )->[0] );
            while ( @queue ) {
                my $m = shift @queue;
                next if !defined $m || $seen{$m}++;
                my $c = $nodes->{$m} or next;
                # A CALL IS AN ANCHOR TOO: it may have written the name, and
                # the read is of the value it left.
                if ( $self->_writes_this_name( $c, $f )
                     || $self->_is_barrier_call($m) ) {
                    $anchor = $c;
                    last;
                }
                my @in = ( $c->{inputs} // [] )->@*;
                my $has_mem = @in && $self->_is_memory( $in[-1] );
                push @queue, $in[-1] if $has_mem;
                # (A STORE THAT ONLY FOLLOWS MEMORY -- an Assign, `$_[0] = 7` --
                # carries no memory input on v1: what it follows is its control)
                push @queue, $c->{control_in}
                    if !$has_mem && ( $c->{op} // '' ) eq 'Assign' && defined $c->{control_in};
                push @queue, ( $c->{inputs} // [] )->@*
                    if ( $c->{op} // '' ) eq 'Phi';
            }

            if ( $anchor && defined $anchor->{control_in} ) {
                $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
                push $after_effect{ $anchor->{id} }->@*, $n;
            }
            else {
                # COPIED FIRST: spelling a field read unbinds it for the
                # while, and an argument aliases the hash element.
                my $var = $bound{ $n->{id} };
                $save_prologue .= sprintf( "my %s = %s;\n",
                    $var, $self->_slot_name($n) );
            }
        }

        my %declared_before_walk = %pad_declared;
        my %subst_before_walk = %subst_count_var;
        my $body = $self->_emit_from($start->{id}, \%next_of, undef);
        $body = $save_prologue . $body;
        my %declared_by_walk = %pad_declared;
        push $after_region{ $stale_join{ $_->{id} } }->@*, $_
            for grep { defined $stale_join{ $_->{id} } } @stale_reads;

        # A PAD BINDING IS NOT ON THE CONTROL CHAIN. Measured: `my ($a,$b) =
        # (2,3)` builds an Assign with control_in ABSENT, so a chain walk never
        # reaches it and the emitted program read two undefs. Under SSA a pad
        # binding needs no ordering -- the reads name the same node either way
        # -- but PERL needs the `my` to have happened, so the emitter must
        # place it.
        #
        # Emitted as a PROLOGUE, before the chain. That is sound here because
        # these bindings have no control edge to order them against; a binding
        # that DID need ordering would carry one, and would already be in the
        # chain.
        # A NAMED AGGREGATE MUST EXIST BEFORE IT IS INDEXED. The graph has no
        # node for "declare @a" -- the literal IS the array, holding both its
        # identity and its initial contents -- so the declaration is
        # reconstructed here from the node that carries the name.
        #
        # Emitted before the chain for the same reason the pad bindings are:
        # these carry no control edge, so nothing orders them, and Perl needs
        # the `my` to have happened.
        my @prologue;   # [node, text], ordered below
        for my $n (sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order) {
            next unless ($n->{op} // '') =~ /\A(?:Array|Hash)Literal\z/;
            my $af = $n->{fields} // {};
            next unless defined $af->{symbol};
            # A PINNED ONE IS DECLARED WHERE THE CHAIN REACHES IT -- a `my` in
            # a loop body is a fresh aggregate each iteration.
            next if $self->_is_pinned_aggregate($n);
            next if $self->_is_inline_aggregate($n);
            my $vn = $self->_agg_name($n);

            # A PACKAGE AGGREGATE'S STORE OF ITS OWN LITERAL is where it is
            # spelled: the EntryWrite says nothing (see there), so placed by
            # the rules below `our @a = (1); @a = (5)` came out as
            # `@main::a = (5); @main::a = (1);` -- 1 for perl's 5.
            if ($self->_agg_is_package($n)
                && defined(my $w = $self->_own_store_of($n, $vn))) {
                unshift $after_effect{$w}->@*, $n;   # the store itself: ahead of reads anchored there
                next;
            }

            # A SHORT-CIRCUIT OVER AN ARM'S EFFECT settles at the join.
            if (defined(my $join = $self->_short_circuit_join($n, \%next_of))) {
                push $after_region{$join}->@*, $n;
                next;
            }

            # AN AGGREGATE WHOSE CONTENTS ARE A CHAIN-BOUND EFFECT CANNOT
            # FLOAT EITHER. `my @got = <R>` builds ArrayLiteral(sym=got)
            # holding the readline's value -- measured -- and hoisting the
            # declaration put `my @got = ($eff21)` above the line declaring
            # $eff21. Same rule as the pad bindings below, same reason.
            # THE LAST BOUND INPUT, NOT THE FIRST. Attaching to the first one
            # and stopping places the literal after that binding and BEFORE
            # every later one. Measured on two list-returning calls in one
            # list:
            #
            #     sub two { return (1, 2) }
            #     my @r = (two(0), two(0));   perl: scalar(@r) is 4
            #
            #     my @eff3 = two(0);
            #     my @r = (@eff3, @eff4);     <- the empty PACKAGE array
            #     my @eff4 = two(0);
            #
            # It COMPILES without strict, `perl -w` says only "Name
            # "main::eff4" used only once", and the program printed 2. A silent
            # wrong answer in the path that does not refuse.
            #
            # The literal must follow EVERY binding it reads, so the latest one
            # is the only safe anchor.
            my $defer = $self->_last_bound_input($n);
            # NOR BEFORE A LATER STORE IT READS: `my @l = ($a[0], $a[0]++)`
            # holds the element read after the increment's store and the
            # bound copy read before it; anchored at the copy, the list was
            # spelled above the store and read 1 for perl's 2.
            if ( defined $defer && defined( my $st = $self->_latest_store_read($n) ) ) {
                $defer = $st if $st > $defer && !defined $self->_outermost_loop($st);
            }
            # UNLESS A LOOP OR BRANCH IT HOLDS SETTLES LATER: `@in[grep {...}
            # 0 .. $#in]` in an elsif reads the grep's Phi, and placed after
            # the bound `inputs()` call the slice named it above its loop
            # (chalk's IR::Analysis::_element_repr, `@phi102` undeclared).
            if (defined $defer && defined(my $lj = $self->_loop_phi_join($n))) {
                undef $defer unless grep { $_ == $defer }
                    $self->_control_reachable($lj, \%next_of);
            }
            if (defined $defer) {
                # AHEAD OF THE READS ALREADY ANCHORED HERE, after any other
                # declaration: a stale element read placed at the same effect
                # (`my @c = g(); my $z = $c[0]; $c[0] = 1`) read `$c[0]` above
                # the `my @c` it names.
                $self->_splice_declaration( $after_effect{$defer} //= [], $n );
                next;
            }

            # NOR ONE WHOSE CONTENTS READ A STORE. `my @r = \($x, $y)` over
            # demoted $x and $y holds Ref(LexicalAccess[memory]) -- the memory
            # version is the Assign that declared them -- and hoisting it put
            # `my @r = (\($x), \($y))` above `my $x = 1`, so the references
            # were to the package variables. The dependency is two levels
            # down, where the bound-input rule above cannot see it.
            # NOR ONE HOLDING A LOOP PHI -- the Assign loop's rule, kept
            # identical: `my %h = map { $_ => 1 } @l` holds the map's
            # accumulator, and hoisted it read @phi before the loop filled
            # it (chalk's TypedInvariant.pm, undeclared under strict).
            # BEFORE THE STORE RULE: the Phi settles when its loop ends, which
            # is after any store its inputs read -- placed after such a store,
            # it still came out above the loop.
            if (defined(my $join = $self->_loop_phi_join($n))) {
                push $after_region{$join}->@*, $n;
                next;
            }

            if (defined(my $store = $self->_latest_store_read($n))) {
                # A STORE INSIDE A LOOP settles when the loop ends: `push @r,
                # $_ for 1..3; my @b = reverse @r` read the push, and placed
                # after it the `my @b` was declared inside the loop body.
                # ponytail: the outermost loop around the store; an aggregate
                # declared inside an outer loop is pinned, not placed here.
                if (defined(my $loop = $self->_outermost_loop($store))) {
                    if (defined(my $join = $self->_loop_join($loop))) {
                        push $after_region{$join}->@*, $n;
                        next;
                    }
                }
                # AHEAD OF THE READS ALREADY ANCHORED HERE, as above: a stale
                # read through `${$rs[0]}` placed at the same store read
                # `$rs[0]` above the `my @rs` it names.
                $self->_splice_declaration( $after_effect{$store} //= [], $n );
                next;
            }

            # A PACKAGE AGGREGATE IS NOT DECLARED WITH `my`. `my @main::EST`
            # is a syntax error -- "can't be in a package" -- and the package
            # variable needs no declaration to exist. Same rule the Assign
            # branch applies to EntryDef targets, one node kind over.
            # A SHARED ONE IS DECLARED ABOVE THE SUBS (see
            # _emit_cell_declarations); a `my` here would shadow it.
            # A PACKAGE'S OWN TABLE GOES IN ITS REGION: after the first mark for
            # that package, so _place_package_regions encloses it and it is
            # declared `our` there. Hoisted above every statement, it stayed
            # outside -- `%Chalk::IR::Transform::T2::NOT_A_VALUE = (...)`,
            # which chalk's grammar does not read.
            if ($self->_agg_is_package($n)
                && defined(my $mark = $self->_package_mark_for($vn))) {
                push $after_effect{$mark}->@*, $n;
                next;
            }
            push @prologue, [$n, sprintf("%s%s = (%s);\n",
                ($self->_agg_is_package($n) || $cell_slots{$vn} ? '' : 'my '), $vn,
                join(', ', map { $self->_expr($_) } (($n->{inputs} // [])->@*)))];
        }

        # THE PROLOGUE IS SPELLED ABOVE THE CHAIN, so it declares against what
        # stood before the walk. The walk ran first: a loop's `($x, $y) = ...`
        # had taken the `my` that the prologue's `my ($x, $y) = (0, 0)` owns,
        # and the emission did not compile.
        %pad_declared = %declared_before_walk;
        for my $n (sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order) {
            next unless $n->{op} eq 'Assign';
            next if defined $n->{control_in};   # already emitted in the chain

            # THE AGGREGATE LOOP'S SHORT-CIRCUIT RULE, kept identical.
            if (defined(my $join = $self->_short_circuit_join($n, \%next_of))) {
                push $after_region{$join}->@*, $n;
                next;
            }

            # A BINDING OF A CHAIN-BOUND EFFECT CANNOT FLOAT. The prologue is
            # sound for a pad binding whose value has no control edge -- there
            # is nothing to order it against. But `my @got = <TRY>` binds a
            # READ, which is pinned and bound to a variable at its chain
            # position, so hoisting the binding put `my @got = ($eff21)` above
            # the line that declares $eff21.
            #
            # Deferred to the chain instead, emitted right after the effect it
            # names. Whether it is a `my` is the same question either way; only
            # the PLACE changes.
            # THE LAST BOUND INPUT, for the reason spelled out at the
            # ArrayLiteral loop above: an Assign reading TWO bound effects must
            # follow BOTH, and anchoring to the first places it between them.
            # Same rule, same loop shape, kept identical so the two cannot
            # drift -- this file has lost a day to "one operator, two
            # declaration sites" more than once.
            my $deferred = $self->_last_bound_input($n);
            if (defined $deferred) {
                push $after_effect{$deferred}->@*, $n;
                next;
            }

            # A BINDING OF A LOOP PHI CANNOT FLOAT EITHER, and a loop Phi is
            # not in %bound -- it gets its variable from _emit_loop, not from
            # the chain walker, so the rule above does not see it.
            #
            # `@_ = map { "rhu$_" } "barb2"` is Assign(ArgsSource, Phi) over
            # the map's accumulator. Hoisted, it emitted `@_ = (@phi27);`
            # ABOVE the while loop that fills @phi27, so @_ took the empty
            # initial value and the program printed nothing where perl prints
            # `rhubarb2`.
            #
            # A Phi whose `region` names a Loop settles only when the loop
            # ends, so the binding belongs immediately after it -- NOT at the
            # end of the body. A later read is still on the chain: the `print
            # "@_"` here follows the loop, and an end-of-body epilogue put the
            # assignment after the print, which printed nothing just the same.
            #
            # The loop's exit Proj leads to the Region that joins it, and that
            # Region is walked like any other chain node. Attaching the
            # binding there places it exactly where the loop has closed and
            # nothing has read the target yet.
            my $join = $self->_loop_phi_join($n);
            if (defined $join) {
                push $after_region{$join}->@*, $n;
                next;
            }

            # NOR ONE WHOSE VALUE READS A STORE -- the aggregate loop's rule,
            # kept identical here, and AFTER the
            # loop-Phi rule for the same reason as there. `my ($p, $q) = (\$x, \$y)` over demoted
            # slots reads the Assign that declared them, two levels down.
            if (defined(my $store = $self->_latest_store_read($n))) {
                push $after_effect{$store}->@*, $n;
                next;
            }

            push @prologue, [$n, $self->_emit_statement($n, \%next_of)];
        }
        my %declared_by_prologue = map { $_ => 1 }
            grep { !$declared_before_walk{$_} } keys %pad_declared;
        my $walk_redeclared = grep { $declared_by_walk{$_} }
            keys %declared_by_prologue;
        %pad_declared = (%declared_by_walk, %pad_declared);
        my $prologue = join '', map { $_->[1] } $self->_prologue_order(@prologue);

        # A deferred binding is emitted where its effect was placed, so the
        # chain has to be walked again now that %after_effect is populated.
        # Cheap, and it keeps the placement rule in one direction: the chain
        # decides, the prologue only takes what the chain cannot order.
        # %after_region is populated by the same pass and needs the same
        # re-walk: the first walk ran before the entry existed, so without
        # this the binding was silently DROPPED rather than merely misplaced.
        if (keys %after_effect || keys %after_region || $walk_redeclared) {
            %rendered = ();
            # THE RE-WALK DECLARES WHAT THE FIRST WALK DID. Its text is thrown
            # away, so a demoted slot it declared is undeclared again -- left
            # marked, the re-walk emitted a bare `$h = 5` in a loop body, the
            # `my` went to the top, and every pass shared one variable: `\$h`
            # pushed each pass gave three references to it.
            delete @pad_declared{ grep { !$declared_before_walk{$_}
                                       && !$declared_by_prologue{$_} }
                                   keys %declared_by_walk };
            # SO DOES A COUNTED s/// IT BOUND. The EntryWrite that emits one
            # binds it, and the re-walk -- finding it bound -- spelled the store
            # `$main::warn = $main::warn` and read a `$subst6` never declared
            # (perl's comp/redef.t and comp/fold.t).
            for my $id ( grep { !exists $subst_before_walk{$_} } keys %subst_count_var ) {
                delete $bound{$id};
                delete $subst_count_var{$id};
            }
            for my $j ( keys %stale_at_join ) {
                my %mine = map { $_->{id} => 1 } $stale_at_join{$j}->@*;
                $after_region{$j} = [ $stale_at_join{$j}->@*,
                    grep { !$mine{ $_->{id} } } ( $after_region{$j} // [] )->@* ];
            }
            # THE SAVE PROLOGUE SURVIVES THE RE-WALK. It was prepended to the
            # FIRST walk's text, and assigning the second walk over $body threw
            # it away -- so a `local` save or an entry-version read emitted here
            # was used and never declared, whenever anything else in the same
            # sub happened to need a re-walk.
            # A binding filed after Start reads the save prologue's
            # temporaries -- see _last_bound_input -- so it follows them.
            $body = $save_prologue
                  . join('', map { $self->_emit_statement($_, \%next_of) }
                        ($after_effect{ $start->{id} } // [])->@*)
                  . $self->_emit_from($start->{id}, \%next_of, undef);
        }
        # A READ BOUND AT A JOIN THE WALK NEVER PASSED would be used and never
        # assigned -- undef, silently.
        die "GAP: a package read bound after a merge whose join the walk does"
          . " not reach is not yet lowered -- its binding would never be"
          . " assigned\n"
            if grep { exists $after_region{ $stale_join{ $_->{id} } } }
               grep { defined $stale_join{ $_->{id} } } @stale_reads;

        # JOIN-PHI DECLARATIONS FIRST. They are discovered while walking, so
        # they can only be emitted once the walk is done -- and they must come
        # before it, because a join outlives the branch that assigns into it.
        my $decls = join '',
            map { "my $hoisted{$_};\n" }
            sort keys %hoisted;

        # A PARAMETER USED AS A VARIABLE is one, bound from @_ before anything
        # reads it -- see _param_as_variable.
        my $params = join '', map {
            my $p = $_;
            my $f = $p->{fields} // {};
            my $read = sprintf('$_[%d]', $f->{index} // 0);
            my $when = $f->{default_when};
            if (defined $when) {
                my $d = $self->_expr(($p->{inputs} // [])->[0]);
                my $ix = $f->{index} // 0;
                $read = $when eq 'absent' ? "(\@_ > $ix ? $read : ($d))"
                      : $when eq 'undef'  ? "($read // ($d))"
                      :                     "($read || ($d))";
            }
            sprintf("my %s = %s;\n", $f->{name}, $read);
        } grep { $self->_param_as_variable($_) }
          grep { ($_->{op} // '') eq 'Parameter' }
          # A signature declares them already.
          ($self->_signature_of($current_sub) ? () : $self->_nodes_in_order);

        return $params . $decls . $prologue . $body;
    }

    # Walk forward from $id, emitting a statement per control successor, until
    # the chain ends or reaches $stop (the Region that joins branch arms).
    method _emit_from ($id, $next_of, $stop) {
        my $out = '';
        # A BINDING ANCHORED TO THE Proj THE WALK STARTS FROM -- a loop body's
        # per-iteration read -- comes first: no walk emits the Proj itself.
        $out .= $self->_emit_statement($_, $next_of)
            for ( ( ( $nodes->{$id} // {} )->{op} // '' ) eq 'Proj'
                  ? ( $after_effect{$id} // [] )->@* : () );
        my $cur = $id;
        while (defined $cur) {
            my $succ = $next_of->{$cur} // [];
            last unless $succ->@*;
            die "GAP: a control node with " . scalar($succ->@*)
              . " successors is not yet rendered\n" if $succ->@* > 1;
            my $n = $succ->[0];
            last if defined $stop && $n->{id} == $stop;
            # THE BODY WALK REACHING ITS LOOP'S EXIT IS A BREAK. An If whose
            # arms both leave meets at a region that only feeds the exit, and
            # taken for its join the walk ran on through the exit -- the code
            # after the loop spelled inside the body, an arm's `next` falling
            # into it (chalk's Earley::_run_parse error recovery).
            if (@loop_frames && defined $loop_exit_region
                    && $n->{id} == $loop_exit_region) {
                $out .= $self->_pay_owed(\%break_assign, $cur) . "last;\n";
                last;
            }

            # CLAIMED AT THE ENTRY, NOT AT THE JOIN. A block eval's body is
            # ordinary chain between the two, so by the time the walk ARRIVES
            # at the Region those statements are already emitted -- measured,
            # they appeared both before the `eval {` and inside it, and a
            # `die` among them escaped.
            #
            # So the eval is recognised when the walk is standing ON its
            # entry: the whole construct is emitted, and the walk resumes at
            # the join. A string eval has no entry and is still claimed at its
            # Region, where its one-node body needs no delimiting.
            #
            # AHEAD OF THE If DIAMOND: a body that begins with a branch has the
            # If as the entry's successor, and claiming the If first emitted
            # it -- a guarded die included -- outside the eval as well.
            if ((my $join = $self->_eval_join_entered_at($cur, $next_of))) {
                $out .= $self->_emit_eval($join, $cur, $next_of);
                # A BINDING OF THE EVAL'S Phi goes after it, as an If's does:
                # `my @r = eval { ... }; @r` filed @r's assign at this join,
                # and the walk resumes past it, so nothing else flushes it.
                $out .= $self->_emit_statement($_, $next_of)
                    for (delete($after_region{ $join->{id} }) // [])->@*;
                $cur = $join->{id};
                next;
            }

            # AN `If` IS A DIAMOND, not a statement in the chain. Emit it whole
            # -- both arms and the join -- and resume at the Region, which is
            # where the two arms' control converges.
            if ($n->{op} eq 'If') {
                my ($text, $join) = $self->_emit_if($n, $next_of, $stop);
                $out .= $text;
                last unless defined $join;
                last if defined $stop && $join == $stop;
                # A BINDING OF THE JOIN'S Phi goes here, where the branch has
                # merged: the walk resumes past the Region rather than on it,
                # so the Region branch below never flushes it.
                $out .= $self->_emit_statement($_, $next_of)
                    for (delete($after_region{$join}) // [])->@*;
                $cur = $join;
                next;
            }

            # AN EVAL IS A JOIN WITH ONE CONTROL EDGE. `eval "..."` either
            # yielded its value or caught and returned undef, so the VALUE
            # forks while control does not -- measured on `my $v = eval "1+1"`:
            #
            #     4 Coerce  in=[3]   ci=0  Str->Code   the eval itself
            #     5 Region  in=[4]                     one control input
            #     6 Phi     in=[4,1] region=5          [value, undef]
            #
            # The producer's own words at the construction site: "the eval
            # either yielded its value or caught and returned undef. Two arms
            # merging is the same shape block eval builds."
            #
            # Discharged by placement like every other join: the effect is
            # wrapped in `eval { }` and the Region needs no spelling, because
            # the closing brace IS the merge. Emission resumes after it.

            if ($n->{op} eq 'Region' && $self->_is_eval_join($n)) {
                $out .= $self->_emit_eval($n, $cur, $next_of);
                $out .= $self->_emit_statement($_, $next_of)
                    for (delete($after_region{ $n->{id} }) // [])->@*;
                $cur = $n->{id};
                next;
            }

            # A JOIN THE CHAIN PASSES THROUGH. An early return inside a
            # NESTED branch leaves a Region the walk reaches as a plain
            # statement -- measured on
            # `if ($g) { if ($g>1) { print "a"; return 1 } } return 0`:
            #
            #      7 If     Proj 8 (true) / Proj 14 (false)
            #     11 If     Proj 12 (true) / Proj 15 (false)
            #     16 Region in=[14, 15]      the two FALSE arms
            #     17 Region in=[13, 16]      the function exit
            #     18 Phi    predecessors=[12, 16] region=17
            #
            # The outer If's arms never converge at a Region BETWEEN them: the
            # true arm runs into the inner If and only rejoins at 16, where
            # the outer false arm also lands. So _emit_if resumes at 16 and
            # the chain then meets 17, which nothing claimed.
            #
            # IT NEEDS NO SPELLING, only passing through: the arms were
            # already emitted by the Ifs that own them, and any value merging
            # here is a Phi those Ifs' _join_phis already bound. Emitting
            # anything would duplicate an arm.
            #
            # A MEMORY Region IS ALSO NOTHING TO SAY -- chains merge, and the
            # ordering is the placement.
            # THE FUNCTION'S EXIT REGION, reached along the chain. From inside a
            # loop it is a `return` of this path's value: control cannot fall
            # out of the loop to the single Return. Outside one, an exit Phi
            # nothing bound yet -- its other paths returned from inside a loop
            # -- takes this path's value.
            if ($n->{op} eq 'Region' && $self->_is_fn_exit($n, $next_of)) {
                my @in = ($n->{inputs} // [])->@*;
                my ($k) = grep { $in[$_] == $cur } 0 .. $#in;
                # A RETURNED `shift` is a value as well as a memory version
                # (as at a loop header and a join): the Return reads it.
                my @rphis = grep { ($_->{op} // '') eq 'Phi'
                        && (($_->{fields}{region} // -1) == $n->{id})
                        && (!$self->_is_memory($_->{id})
                            || $self->_read_as_value($_->{id})) } $self->_nodes_in_order;
                # A LIST EXIT CARRIES ITS SCALAR READING beside it: the
                # Return takes [list Phi, scalar Phi], and the caller's
                # context picks, as the Return's own rule does.
                my ($ret) = grep { ($_->{op} // '') eq 'Return'
                        && @rphis == 2 && @{ $_->{inputs} // [] } == 2
                        && $_->{inputs}[0] == $rphis[0]{id}
                        && $_->{inputs}[1] == $rphis[1]{id} }
                    $self->_nodes_in_order;
                if (@loop_frames) {
                    if ($ret && defined $k) {
                        $out .= sprintf("return(wantarray ? %s : %s);\n",
                            $self->_expr($rphis[0]{inputs}[$k]),
                            $self->_expr($rphis[1]{inputs}[$k]));
                        last;
                    }
                    die "GAP: a return from inside a loop whose exit carries"
                      . " more than one value is not yet rendered\n"
                        unless defined $k && @rphis <= 1;
                    # NO PHI: the Return reads one value on every path, and
                    # the walk goes on to it.
                    # THE Return MAY READ AN EXPRESSION OVER THE Phi --
                    # `return "<$y>"`, or `my $r = $n * 2; return $r` --
                    # and then this path binds the Phi and returns that
                    # expression. Returning the Phi's input bare dropped it.
                    my ($fret) = grep { ($_->{op} // '') eq 'Return' }
                                 ($next_of->{ $n->{id} } // [])->@*;
                    if (@rphis && $fret
                        && join(',', @{ $fret->{inputs} // [] }) ne $rphis[0]{id}) {
                        my @rv = map { $nodes->{$_} } @{ $fret->{inputs} // [] };
                        die "GAP: a return from inside a loop whose exit runs"
                          . " code before its Return is not yet rendered\n"
                            if ($fret->{control_in} // -1) != $n->{id}
                            || grep { !$_ || defined $_->{control_in} } @rv;
                        die "GAP: a return from inside a loop whose exit Phi"
                          . " holds an aggregate under an expression is not"
                          . " yet rendered\n"
                            if $self->_exit_input_sigil($rphis[0]{inputs}[$k]) ne '$';
                        my $var = $bound{ $rphis[0]{id} } //= do {
                            my $v = sprintf('$ret%d', $rphis[0]{id});
                            $hoisted{$v} //= $v;
                            $v;
                        };
                        # The Return's own rendering, with the word: one that
                        # fell off the function's end says it bare.
                        my $r = $self->_emit_statement($fret, $next_of);
                        die "GAP: a return from inside a loop whose Return"
                          . " renders as nothing is not yet rendered\n"
                            unless length $r;
                        $r = "return $r" unless $r =~ /\Areturn\b/;
                        $out .= sprintf("%s = %s;\n%s", $var,
                            $self->_expr($rphis[0]{inputs}[$k]), $r);
                        last;
                    }
                    if (@rphis) {
                        $out .= sprintf("return %s;\n",
                                        $self->_expr($rphis[0]{inputs}[$k]));
                        last;
                    }
                }
                if (defined $k) {
                    for my $ph (@rphis) {
                        # BOUND HERE ON AN EARLIER PATH -- an arm that returned
                        # from inside an enclosing if -- this path still pays
                        # its own input; skipping it returned the other's.
                        if (($bound{ $ph->{id} } // '') =~ /\A([\$\@%])ret\d+\z/) {
                            die "GAP: a function exit merges an aggregate with a"
                              . " scalar from inside a loop; which one the"
                              . " caller gets depends on its context\n"
                                if !$ret && $1 ne $self->_exit_input_sigil($ph->{inputs}[$k]);
                            $out .= sprintf("%s = %s;\n", $bound{ $ph->{id} },
                                            $self->_expr($ph->{inputs}[$k]));
                            next;
                        }
                        # BOUND BY AN ENCLOSING JOIN, as a variable the arms
                        # assign: this path reaches the exit by an edge of its
                        # own -- `if (D) { if (E) { return "z3" } } return
                        # "as"` -- that no arm assignment covers, so it pays
                        # here. Skipped, the return read the other path's.
                        # (chalk's Semiring::Structural::add returned undef for
                        # 4 the same way, along a copy of a tail in another arm.)
                        if (exists $bound{ $ph->{id} }) {
                            my $v = $self->_expr($ph->{inputs}[$k]);
                            $out .= "$bound{ $ph->{id} } = $v;\n"
                                if $v ne $bound{ $ph->{id} };
                            next;
                        }
                        # The list half of a list exit is an ARRAY: a scalar
                        # holding `()` returned (undef) to a list caller.
                        my $sigil = ($ret && $ph == $rphis[0]) ? '@' : '$';
                        # AN AGGREGATE EXIT is an aggregate: `my $ret = @o`
                        # returned the count to a list caller. ONLY THE PATHS
                        # THAT REACH THIS BINDING are its kind: an input from
                        # inside a loop was its own `return` there. Another
                        # path of another kind binding here (above) refuses;
                        # only the caller's context could pick between them.
                        $sigil = $self->_exit_input_sigil($ph->{inputs}[$k])
                            unless $ret;
                        my $var = sprintf('%sret%d', $sigil, $ph->{id});
                        # DECLARED AT THE TOP: a path inside an arm may bind
                        # it, and another path assign it outside that arm.
                        $hoisted{$var} //= $var;
                        $out .= sprintf("%s = %s;\n", $var,
                                        $self->_expr($ph->{inputs}[$k]));
                        $bound{ $ph->{id} } = $var;
                    }
                }
            }

            if ($n->{op} eq 'Region') {
                # THE FALL-THROUGH INTO A LATCH pays its Phis their input 0.
                for my $f (@loop_frames) {
                    my $lphis = $f->{latch}{ $n->{id} } or next;
                    $out .= sprintf("%s = %s;\n", $bound{ $_->{id} },
                        $self->_expr($_->{inputs}[0])) for @$lphis;
                }
                # A binding pinned to this Region goes here -- the loop it
                # reads from has closed. This branch returns early, so the
                # flush at the bottom of the walk never sees a Region.
                $out .= $self->_emit_statement($_, $next_of)
                    for (delete($after_region{ $n->{id} }) // [])->@*;
                $cur = $n->{id};
                next;
            }

            # A LOOP IS A DIAMOND THAT COMES BACK. Same discharge-by-placement
            # as `If`: two Projs, one for the body and one for the exit, and
            # emission resumes after the exit. The difference is the BACK EDGE,
            # which is what the loop-carried Phis express.
            if ($n->{op} eq 'Loop') {
                my ($text, $after) = $self->_emit_loop($n, $next_of);
                $out .= $text;
                # A binding that reads this loop's Phi goes HERE -- right
                # after the closing brace, where the accumulator has settled
                # and nothing has read the target yet. Pinned to the loop's
                # join Region, which _emit_loop steps over rather than
                # walking, so the Region branch below never sees it.
                my $join = $self->_loop_join($n->{id});
                $out .= $self->_emit_statement($_, $next_of)
                    for (delete($after_region{ $join // -1 }) // [])->@*;
                # SO DOES ONE PINNED TO THE EXIT the walk resumes from, which
                # it steps over too: a `while (1)` left only by a `last` has
                # no join of its own Projs, and a read after it, at the
                # exit's memory merge, was bound there and never assigned.
                $out .= $self->_emit_statement($_, $next_of)
                    for (delete($after_region{ $after // -1 }) // [])->@*;
                last unless defined $after;
                last if defined $stop && $after == $stop;
                $cur = $after;
                next;
            }

            # A BOUND EFFECT BINDS AT ITS CHAIN POSITION. `_emit_statement`
            # would emit it bare, and the reads would then have nothing to
            # name -- so the value is captured here, once, where it happens.
            if (exists $bound{ $n->{id} }) {
                # A COUNTED DESTRUCTIVE s/// ON A LEXICAL RUNS EXACTLY ONCE.
                # The RegexSubst has two consumers -- the binding here, and the
                # RegexSubstCount over it -- and rendering each independently
                # runs the substitution twice. The second sees the already-
                # substituted string. Measured on
                # `my $s="aaa"; my $n = ($s =~ s/a/b/g); print "$s $n"`:
                #
                #     perl   bbb 3
                #     before " "     -- both halves lost
                #
                # The DESTRUCTIVE form does both jobs: it mutates the slot in
                # place and yields the count. So emit it here, bound to the
                # count temporary, and let the count read that binding while
                # later reads of the subject name the variable itself.
                #
                # THE SAME SPLIT `EntryWrite` MAKES for a package scalar, one
                # binding mechanism over. A pad has no EntryWrite -- the rebind
                # IS the mechanism -- so the arm has to live here, where a pad
                # binding is emitted.
                if (my $c = $self->_counted_lexical_subst($n)) {
                    $out .= $c;
                    $out .= $self->_emit_statement($_, $next_of)
                        for (($after_effect{ $n->{id} } // [])->@*);
                    $out .= $self->_emit_statement($_, $next_of)
                        for (delete($after_region{ $n->{id} }) // [])->@*;
                    $cur = $n->{id};
                    next;
                }

                # THE VARIABLE IS READ OUT FIRST. Passing `$bound{...}` to
                # sprintf passes the hash element as an ALIAS, and
                # _expr_uncached deletes and restores that very element -- so
                # the alias resolved to the restored value and the binding
                # emitted `my shift(@_) = shift(@_)`.
                my $var  = $bound{ $n->{id} };
                if (defined(my $arm = $self->_rebind_arm($n))) {
                    # A STATEMENT'S CONDITIONAL REBIND reads as the statement:
                    # the value before it, then the guarded assignment --
                    # `if` when the arm is input 1, `unless` when it is 2.
                    my ($c, $t, $f) = ($n->{inputs} // [])->@*;
                    my ($before, $after) = $arm == 1 ? ($f, $t) : ($t, $f);
                    my $before_text = $self->_expr($before);
                    my $cond_text   = $self->_expr($c);
                    # INSIDE THE GUARD THE OLD VALUE IS THE VARIABLE --
                    # `$v = $v . $q` -- but only there: neither the name nor
                    # any text cached under it may outlive this statement,
                    # or a later read would see the variable after it moved.
                    my %save_rendered = %rendered;
                    my $was_bound = exists $bound{$before};
                    $bound{$before} = $var unless $was_bound;
                    my $after_text = eval { $self->_expr($after) };
                    my $err = $@;
                    delete $bound{$before} unless $was_bound;
                    %rendered = %save_rendered;
                    die $err if $err;
                    $out .= sprintf("my %s = %s;\n%s (%s) {\n%s = %s;\n}\n",
                        $var, $before_text,
                        ($arm == 1 ? 'if' : 'unless'), $cond_text,
                        $var, $after_text);
                }
                else {
                    my $expr = $self->_expr_uncached($n->{id});
                    $expr = "\\($expr)" if ( $alias_refs{ $n->{id} } // '' ) =~ /\Aeff/;
                    $out .= sprintf("my %s = %s;\n", $var, $expr);
                }
            }
            # An unread rebind is a value nobody takes: nothing to say.
            elsif (defined $self->_rebind_arm($n)) { }
            else {
                $out .= $self->_emit_statement($n, $next_of);
            }

            # A DEFERRED BINDING FOLLOWS ITS EFFECT WHETHER OR NOT THE EFFECT
            # ITSELF WAS BOUND. This flush sat inside the bound branch only, so
            # anything anchored to an UNBOUND chain node was silently dropped
            # rather than misplaced -- a stale package read anchored to the
            # EntryWrite that produced its memory version is exactly that shape,
            # and its `my $stale7 = $main::n;` never appeared while `$stale7`
            # was used twice.
            $out .= $self->_emit_statement($_, $next_of)
                for $self->_after_their_inputs( ($after_effect{ $n->{id} } // [])->@* );

            # A binding pinned to this Region goes here: the loop it reads
            # from has closed, and nothing after it has read the target yet.
            $out .= $self->_emit_statement($_, $next_of)
                for (delete($after_region{ $n->{id} }) // [])->@*;
            $cur = $n->{id};
        }
        return $out;
    }

    # _emit_loop($n, $next_of) -> (source, id to resume from)
    #
    # A LOOP'S PIECES ARE ALL IN THE GRAPH. Measured on `while ($i < 3) {...}`:
    #
    #     3 Loop    in=[0]     ci=0
    #     4 Proj    in=[3]     index=1      the EXIT
    #    12 Proj    in=[3]     index=0      the BODY
    #     9 Phi     in=[8,18]  region=3     [on entry, at the bottom]
    #    11 NumLt   in=[9,10]  ci=3         the condition, pinned on the Loop
    #
    # so the condition is whatever the Loop controls, the body is Proj 0's
    # chain, and the exit is Proj 1's.
    #
    # A PHI BECOMES A VARIABLE, which is the whole reason a loop needs more
    # than `If` does. In a diamond both arms' values can be inlined at the
    # join; across a back edge they cannot, because the value at the top of an
    # iteration is the value the PREVIOUS one left. The Phi's first input is
    # its value on entry -- emitted before the loop -- and its second is the
    # value at the bottom, assigned at the end of the body.
    #
    # THE PHIS ARE ASSIGNED TOGETHER, AT THE BOTTOM, and that is not a style
    # choice. Measured on two carried values:
    #
    #     14 Phi  in=[3,19]   $i     19 = Add(14, 1)
    #      5 Phi  in=[3,23]   $sum   23 = Add(5, 14)    reads $i's PHI
    #
    # `$sum`'s next value reads `$i`'s phi, not `$i`'s next value. Updating $i
    # first would feed the already-incremented value into $sum -- an
    # off-by-one that still prints a plausible number. Computing every next
    # value into temporaries before assigning any of them is what preserves the
    # simultaneity SSA means by a Phi.
    #
    # A PHI OUTLIVES THE LOOP. Measured, `print "final $sum"` after the loop
    # reads the Phi node itself, so the variable is declared BEFORE the loop
    # rather than inside it -- a `my` in the body would go out of scope exactly
    # where the graph still needs it.
    # _refuse_copied_aliases($node) -- an AliasList's source, down through the
    # calls that hand scalars on: a list a loop collected (a grep's) is an
    # array of copies as rendered, and a store through one would be lost.
    method _refuse_copied_aliases ($l) {
        for my $in ( grep { defined } map { $nodes->{$_} } $l->{inputs}->@* ) {
            die "GAP: an AliasList of a list a loop collected (a grep's) is not yet rendered\n"
                if $in->{op} eq 'Phi' && !$self->_is_memory( $in->{id} ) && !$alias_refs{ $in->{id} };
            $self->_refuse_copied_aliases($in) if $in->{op} eq 'Call';
        }
        return;
    }

    # _collects_places($phi) -> true for the list a grep's loop builds of its
    # elements' places: an array of references to them, as rendered.
    method _collects_places ($p) {
        my $add = $nodes->{ $p->{inputs}[1] // -1 } // {};
        return ( $add->{op} // '' ) eq 'ListAppend' && $add->{inputs}[0] == $p->{id}
            && ( ( ( $nodes->{ $add->{inputs}[1] // -1 } // {} )->{fields} // {} )->{place} ) && ( ( $add->{fields} // {} )->{collector} // '' ) eq 'grep';
    }

    method _emit_loop ($n, $next_of) {
        my @projs = ($next_of->{ $n->{id} } // [])->@*;
        @projs = grep { $_->{op} eq 'Proj' } @projs;

        # NO PROJS IS `while (1)`. There is no header condition to test, so
        # the producer emits no arms and the EXIT LIVES INSIDE THE BODY as an
        # If hanging off the Loop -- measured on
        # `my $x=0; while (1) { $x = $x+1; last if $x == 3 }`:
        #
        #      4 Loop  in=[0]      ci=0        NO Projs
        #      5 Phi   in=[3, 7]   region=4    the induction
        #     14 If    in=[4, 13]  ci=4        the exit test
        #     15 Proj  in=[14] index=0         LEAVES, to the continuation
        #     19 Proj  in=[14] index=1         ITERATES
        #
        # So the If's index-0 arm is what FOLLOWS the loop, not an arm of a
        # branch within it -- which is why this cannot be left to _emit_if:
        # it would emit the continuation inside the loop body and run it every
        # iteration.
        return $self->_emit_endless_loop($n, $next_of) unless @projs;

        die "GAP: a Loop with " . scalar(@projs) . " Proj arms is not yet"
          . " rendered\n" unless @projs == 2;

        my %arm = map { ($_->{fields}{index} // 0) => $_ } @projs;
        die "GAP: a Loop whose Projs are not indexed 0 and 1 is not yet"
          . " rendered\n" unless exists $arm{0} && exists $arm{1};

        # THE CONDITION IS WHAT THE LOOP CONTROLS. It is pinned on the Loop
        # rather than reached through a Proj, so it is found by control_in --
        # and it is the only such node, because the body hangs off Proj 0.
        my @cond = grep { ($_->{control_in} // -1) == $n->{id}
                       && $_->{op} ne 'Proj' } $self->_nodes_in_order;
        die "GAP: a Loop with no condition node is not yet rendered\n"
            unless @cond;

        # Effects pinned on the loop that are not the test: they run once per
        # iteration, before it.
        my @pre_cond;
        # A BRANCH IN THE TEST is pinned on the Loop too: `while ($n &&
        # $n->op eq "C" && $h++ < 8)` calls on the right of `&&`, so the call
        # gets an If of its own, and the test reads that diamond's join Phis.
        # It is control, not a value -- no Phi consumes it -- so it is not a
        # candidate for the test, and it is emitted, like an effect, at the
        # top of each pass.
        my @pre_ctl = grep { ($_->{op} // '') eq 'If' } @cond;
        @cond = grep { ($_->{op} // '') ne 'If' } @cond;
        die "GAP: a Loop whose only pinned node is a branch is not yet"
          . " rendered\n" unless @cond;

        # MORE THAN ONE PINNED NODE IS AN EFFECT PLUS A TEST, not two tests.
        # Measured on `while (my $line = <R>) { ... }`:
        #
        #     Loop 22
        #       cond: 30 Call    [9]   name=readline
        #       cond: 31 Defined [30]
        #
        # The readline is an EFFECT that must run once per iteration -- it
        # advances the handle -- and the Defined OVER it is the test. They are
        # one expression, and rendering the test alone re-runs the effect
        # wherever its value is read.
        #
        # THE TEST IS THE ONE NOTHING ELSE PINNED HERE CONSUMES. Ordering by
        # id would be a guess; this is the graph saying which is the root of
        # the expression.
        if (@cond > 1) {
            # CONSUMED THROUGH A VALUE TOO: `while (my $n = shift @q)` tests
            # Not(Not(shift)), and only the outer Not is pinned -- the shift
            # is read through the inner one.
            my %consumed;
            my @todo = map { (($_->{inputs} // [])->@*) } @cond;
            while (defined(my $id = shift @todo)) {
                next if $consumed{$id}++;
                my $v = $nodes->{$id} or next;
                next if defined $v->{control_in} || ($v->{op} // '') eq 'Phi';
                push @todo, (($v->{inputs} // [])->@*);
            }
            my @root = grep { !$consumed{ $_->{id} } } @cond;
            die "GAP: a Loop with " . scalar(@cond) . " pinned nodes and "
              . scalar(@root) . " of them unconsumed is not yet rendered\n"
                unless @root == 1;

            # THE EFFECT RUNS ONCE PER ITERATION, INSIDE THE LOOP. It is
            # bound to a variable (an effect whose value is read always is),
            # and that binding has to be emitted where the effect happens --
            # at the TOP of the body, before the test reads it.
            #
            # Emitting `while (defined($eff30))` with the binding left to the
            # chain walk gave a condition over a variable nothing assigned,
            # and the loop never ran.
            #
            # A `do { } while` shape, testing at the BOTTOM, would run the
            # body once before the first test -- which is a different program.
            # So the effect is emitted at the top and the test is negated into
            # a `last`, which runs it before every iteration including the
            # first.
            @pre_cond = grep { $_->{id} != $root[0]{id} } @cond;
            @cond = @root;
        }
        # A TEST WHOSE VALUE IS ALSO READ ELSEWHERE IS BOUND TO A VARIABLE --
        # `while ($s =~ /(\w)/g) { push @p, $1 }`, whose capture reads the
        # match -- and the header rendered that variable without ever
        # assigning it: `while ($eff15)`, a loop that never ran. It is the
        # per-iteration effect above with no separate test: assign it at the
        # top of each pass and test the variable.
        # NOT A JOIN: a Phi's binding is the variable its diamond assigns at
        # the top of each pass (@pre_ctl), and a second walk of the body
        # found it bound by the first -- spelled as an effect, it refused.
        elsif (defined $bound{ $cond[0]{id} } && ($cond[0]{op} // '') ne 'Phi') {
            @pre_cond = @cond;
        }

        # A MEMORY PHI CARRIES THE CHAIN, NOT A VALUE. Measured on
        # comp/retainedlines.t, three nested loops each with one:
        #
        #     13 MemStart
        #     14 Phi in=[13, 14] region=4     region 4 is a Loop
        #     15 Phi in=[14, 15] region=7
        #     16 Phi in=[15, 16] region=10
        #
        # The second input is the Phi ITSELF -- correct SSA for a back edge,
        # since at the header memory is either the entry value or what the body
        # left. Declaring a variable for it asked for a MemStart as an
        # expression, and a MemStart has no spelling.
        #
        # _join_phis already skips these at a branch join; a loop header is the
        # same question. A VALUE Phi still gets its variable, which is what
        # makes a loop-carried counter work.
        my @phis = sort { $a->{id} <=> $b->{id} }
                   grep { ($_->{op} // '') eq 'Phi'
                       && (($_->{fields}{region} // -1) == $n->{id})
                       # A CALL IS BOTH a value and a memory version, so a slot
                       # carrying `shift` asks _is_memory yes; read as a value,
                       # it is a variable all the same (as at a join).
                       && (!$self->_is_memory($_->{id})
                           || $self->_read_as_value($_->{id})) }
                   $self->_nodes_in_order;
        for my $p (@phis) {
            die "GAP: a loop Phi with " . scalar(($p->{inputs} // [])->@*)
              . " inputs is not yet rendered\n"
                unless ($p->{inputs} // [])->@* == 2;
        }

        my $init = '';
        $alias_refs{ $_->{id} } = "phi$_->{id}" for grep { $self->_collects_places($_) } @phis;
        $init .= sprintf("my %s = %s;\n", $self->_phi_var($_),
                         $self->_expr($_->{inputs}[0])) for @phis;

        # AN ALIAS LIST THE LOOP WALKS IS TAKEN ONCE, AT ENTRY: references to
        # its scalars, which its items are read and stored through.
        my %index = map { $_->{id} => 1 } @phis;
        my %walks = map { $_->{inputs}[0] => 1 }
            grep { $_->{op} eq 'Subscript' && $index{ $_->{inputs}[1] } } $self->_nodes_in_order;
        for my $l ( grep { $walks{ $_->{id} } && $_->{op} eq 'AliasList' } $self->_nodes_in_order ) {
            $self->_refuse_copied_aliases($l);
            my $refs = $self->_expr( $l->{inputs}[0] );
            # (`\(@a)` is a reference to each element, but `\(@a, 4)` one to @a)
            my $lit  = $nodes->{ $l->{inputs}[0] };
            my @each = $lit->{op} eq 'ArrayLiteral' && !defined $lit->{fields}{symbol} && $lit->{inputs}->@* > 1 ? map { $self->_expr($_) } $lit->{inputs}->@* : ();
            $refs = grep( { /\A[\@%]/ } @each ) ? '(' . join( ', ', map { "\\($_)" } @each ) . ')' : "\\($refs)";
            $refs = "\@$alias_refs{ $lit->{id} }" if ( $alias_refs{ $lit->{id} } // '' ) =~ /\Aeff/;
            $alias_refs{ $l->{id} } = "aliases$l->{id}";
            $init .= "my \@aliases$l->{id} = $refs;\n";
        }

        # A LOOP-INVARIANT PART OF THE TEST IS COMPUTED ONCE, AT ENTRY.
        #
        # `foreach $t ($c .. $c+3)` iterates a list perl builds when the loop
        # is ENTERED, so its bound is fixed even if the body assigns to $c.
        # The graph says so: the bound hangs off the EntryDef naming the
        # version of $c that existed at entry, and nothing in it comes from
        # this loop's Phis.
        #
        # An EntryDef renders as the variable's NAME, though, not as the
        # version it stands for. Re-rendering the test each iteration therefore
        # re-READ a global the body increments, and on base/rs.t
        # `while ((($main::test_count + 3) + 1) > $phi226)` advanced its bound
        # in step with its counter: the file spun at 97% CPU printing
        # `ok 2106390 # skipped on non-VMS system` where perl prints four
        # lines.
        #
        # Binding the maximal Phi-free subtrees of the test to temporaries
        # emitted before the loop pins them to their entry values, and _expr
        # returns the temporary everywhere the test is rendered afterwards.
        #
        # THE BINDING IS SCOPED TO THE LOOP. %bound is read by every later
        # _expr, and an `$inv` temporary is only in scope between this loop's
        # `my` and its closing brace. Leaving the binding behind spelled a
        # node as `$inv26` in a statement AFTER the loop -- and, on a second
        # loop over the same node, produced `my $inv26 = $inv26;`.
        # HOISTING IS FORM-DEPENDENT, and the Loop says which form it is.
        # A foreach fixes its bound at entry, so pinning it to a temporary is
        # what makes `foreach my $i (1..$n) { $n = 10 }` iterate twice rather
        # than chase the counter. A `while` or C-style `for` RE-READS its
        # condition every pass, and the same hoist never terminates --
        # measured, `for ($i=0; $i<3; $i++)` emitted
        # `my $inv = $main::i; while ($inv <= 3)` and spun forever.
        #
        # Three graph-derived discriminators were tried and none separated
        # the forms (see SoN::IR::Node::Loop's `bound`), so the producer
        # marks it.
        my @invariant =
            ( ( $n->{fields} // {} )->{bound} // 'each' ) eq 'entry'
            ? $self->_loop_invariant_roots($cond[0], $n->{id})
            : ();
        my %save_inv;
        for my $inv (@invariant) {
            my $var  = sprintf('$inv%d', $inv->{id});
            my $text = $self->_expr($inv->{id});
            $init .= sprintf("my %s = %s;\n", $var, $text);
            $save_inv{ $inv->{id} } = $bound{ $inv->{id} };
            $bound{ $inv->{id} } = $var;
        }

        # SCOPED TO THIS LOOP'S BODY, and saved/restored so a nested loop's
        # break does not read the outer loop's exit as its own.
        # THE REGION, NOT THE PROJ. Both the header-false Proj and any break
        # Proj feed the SAME exit Region -- measured, Proj 8 and Proj 16 are
        # both consumed by Region 17 -- so the Region is what a break arm
        # lands on and what identifies one.
        my ($exit_rgn) = grep { ( $_->{op} // '' ) eq 'Region' }
            ( $next_of->{ $arm{1}{id} } // [] )->@*;
        my $save_exit = $loop_exit_region;
        $loop_exit_region = $exit_rgn ? $exit_rgn->{id} : undef;

        # AN EXIT PHI IS THE VALUE FROM WHICHEVER EXIT RAN. A loop with a
        # mid-body `last` has TWO exits, and a slot whose value differs
        # between them gets a Phi regioned on the exit Region -- the
        # producer's _bind_break_exit_phis, over [header-Phi, break-binding],
        # paired positionally with the Region's predecessors (header-false
        # first, then each break).
        #
        # IT READS AS THE LOOP VARIABLE. Input 0 IS the loop's header Phi, and
        # that Phi already owns a variable holding the header-false value when
        # the loop falls out the bottom. So only the BREAK path is missing:
        # assign the break's value to that same variable just before the
        # `last`, and every later read is right on both paths with no new
        # declaration.
        #
        # COMPUTED BEFORE THE BODY WALK because the `last` is emitted during
        # it. Without this the Phi reached _expr, found no variable for a
        # non-Loop-regioned Phi, and refused.
        #
        # ONE INPUT PER EXIT, in the Region's order: input 0 is the
        # header-false edge, and each later input is what ITS break pays --
        # so a payment is keyed on the Region input the break arrives by, and
        # a `last` pays only its own. A Phi whose inputs do not line up with
        # the Region's is left unbound, and reading it refuses.
        %break_assign = ();
        if ($exit_rgn) {
            my @preds = ($exit_rgn->{inputs} // [])->@*;
            # AN EXIT PHI NOTHING READS AS A VALUE IS OWED NOTHING. A `my` in
            # the body gets one too, over the value it last held in the body --
            # and seeding a variable with that, before the loop, read a join
            # the body had not reached yet. So does a merge of method calls
            # that only memory merges read: a call is a memory version too,
            # and chalk's LR0DFA::_compute_prediction_closure seeded `my
            # $exit87 = $eff82` above `my $eff82`.
            for my $ph ($self->_nodes_in_order) {
                next unless ($ph->{op} // '') eq 'Phi';
                next unless (($ph->{fields} // {})->{region} // -1)
                            == $exit_rgn->{id};
                next unless $self->_read_as_value($ph->{id});
                my @pin = ($ph->{inputs} // [])->@*;
                next unless @pin == @preds && @pin >= 2
                    && $preds[0] == $arm{1}{id};
                # A MEMORY Phi merges the exit's chains, not a value: the store
                # before the `last` is already on its path.
                next if $self->_is_memory($ph->{id});
                my $header = $nodes->{ $pin[0] // -1 } or next;

                # A LOOP-CARRIED SLOT REUSES ITS OWN VARIABLE. When input 0 is
                # the loop's header Phi, that Phi already owns a variable and
                # it already holds the right value on the fall-out path, so
                # only the break needs to assign.
                #
                # A SLOT WRITTEN ONLY ON THE BREAK PATH HAS NO HEADER PHI.
                # `my $found = 0; foreach (..) { if (C) { $found = 1; last } }`
                # never touches $found in the body, so its exit Phi is
                # [Constant 0, Constant 1] and input 0 is not a Phi at all.
                # That one needs a variable of its own, declared before the
                # loop and seeded with input 0 -- which is exactly the
                # fall-out value.
                my $var;
                if (($header->{op} // '') eq 'Phi') {
                    $var = $self->_phi_var($header);
                }
                else {
                    $var = sprintf('$exit%d', $ph->{id});
                    $init .= sprintf("my %s = %s;\n",
                        $var, $self->_expr($pin[0]));
                }
                $bound{ $ph->{id} } = $var;
                for my $k (1 .. $#pin) {
                    next if $pin[$k] == $pin[0];
                    $break_assign{ $preds[$k] }{ $ph->{id} }
                        = [ $var, $pin[$k] ];
                }
            }
        }

        # A LATCH PHI IS A VARIABLE BOTH PATHS ASSIGN: the fall-through where
        # the walk reaches the latch, the `next LABEL` just before it jumps.
        # Input 0 is the fall-through and input 1 the edge -- the order the
        # producer's merge builds, body first.
        my %latch;
        for my $r ($self->_nodes_in_order) {
            next unless ($r->{op} // '') eq 'Region'
                && ($r->{head} // -1) == $n->{id}
                && !($exit_rgn && $r->{id} == $exit_rgn->{id});
            my @lphis = sort { $a->{id} <=> $b->{id} }
                grep { ($_->{op} // '') eq 'Phi'
                    && (($_->{fields}{region} // -1) == $r->{id})
                    && !$self->_is_memory($_->{id}) } $self->_nodes_in_order;
            for my $ph (@lphis) {
                # AN ARRAY'S LATCH IS AN ARRAY: `$latchN = @phi` took a count.
                my $var = $self->_phi_var($ph) =~ s/phi/latch/r;
                $init .= "my $var;\n";
                $bound{ $ph->{id} } = $var;
            }
            $latch{ $r->{id} } = \@lphis;
        }

        my $frame = {
            loop   => $n->{id},
            exit   => ($exit_rgn ? $exit_rgn->{id} : undef),
            label  => sprintf('LOOP%d', $n->{id}),
            used   => 0,
            breaks => { %break_assign },
            latch  => \%latch,
        };
        push @loop_frames, $frame;
        # Before the body: the body and the step read the diamond's Phis.
        my $pre_ctl = '';
        for my $if (@pre_ctl) {
            my ($t) = $self->_emit_if($if, $next_of);
            $pre_ctl .= $t;
        }
        my $body = $self->_emit_from($arm{0}{id}, $next_of, undef);
        # A READ AT THE TOP OF THE PASS that a later store in it shadows is
        # read first, each pass (see _bind_at_pass_top).
        $body = join('', map {
            my $var = $bound{ $_->{id} };
            sprintf("%s = %s;\n", $var, $self->_expr_uncached($_->{id}))
        } ( $loop_top_bind{ $n->{id} } // [] )->@*) . $body;
        pop @loop_frames;
        $loop_exit_region = $save_exit;
        # An inner loop resets the break payments for its own body; the
        # enclosing loop's are its again once the inner loop is closed.
        %break_assign = ( @loop_frames ? $loop_frames[-1]{breaks}->%* : () );
        my $label = $frame->{used} ? "$frame->{label}: " : '';

        # Next values into temporaries first, then assign: see above.
        my $step = '';
        if (@phis) {
            $step .= sprintf("my %s_next = %s;\n", $self->_phi_var($_),
                             $self->_expr($_->{inputs}[1])) for @phis;
            $step .= sprintf("%s = %s_next;\n", $self->_phi_var($_),
                             $self->_phi_var($_)) for @phis;
        }

        # A PER-ITERATION EFFECT TURNS THE HEADER TEST INTO A `last`. The
        # effect must run before each test, including the first, so it cannot
        # sit in a `while (COND)` header -- and a bottom-tested loop would run
        # the body once before testing, a different program.
        # AN EFFECT CHAINED ON A CONDITION EFFECT runs with it, each pass: the
        # store of `while (my $n = shift @w)` into a demoted $n hangs off the
        # shift, not the Loop, and the body read a $n nothing assigned.
        my @chained;
        {
            my %on = map { $_->{id} => 1 } @pre_cond;
            my %skip = map { $_->{id} => 1 } @cond, @pre_cond;
            my $grew = 1;
            while ($grew) {
                $grew = 0;
                for my $c ($self->_nodes_in_order) {
                    next if $skip{ $c->{id} } || !defined $c->{control_in}
                        || !$on{ $c->{control_in} }
                        || ($c->{op} // '') =~ /\A(?:Proj|If|Region|Loop|Phi)\z/;
                    push @chained, $c;
                    $on{ $c->{id} } = $skip{ $c->{id} } = $grew = 1;
                }
            }
        }
        my $text;
        if (@pre_cond || @pre_ctl) {
            my $pre = $pre_ctl;
            for my $e (@pre_cond) {
                my $var = $bound{ $e->{id} };
                $pre .= defined $var
                    ? sprintf("my %s = %s;\n", $var,
                              $self->_pass_top_free($n->{id}, sub { $self->_expr_uncached($e->{id}) }))
                    : sprintf("%s;\n", $self->_pass_top_free($n->{id}, sub { $self->_expr_uncached($e->{id}) }));
            }
            $pre .= $self->_emit_statement($_, $next_of) for @chained;
            # The effect sits at the top, so a `next` still reaches it after
            # the continue block; only the step moves.
            my $top = $pre . sprintf("last unless %s;\n",
                                     $self->_pass_top_free($n->{id}, sub { $self->_expr($cond[0]{id}) }));
            $text = $frame->{nexted}
                ? $init . $label . sprintf("while (1) {\n%s} continue {\n%s}\n",
                    _indent($top . $body), _indent($step))
                : $init . $label . sprintf("while (1) {\n%s}\n",
                    _indent($top . $body . $step));
        }
        else {
            # A TEST THAT READS A VALUE THE BODY BINDS reads it before its
            # `my`: a condition reading an element the body then stores was
            # bound at the top of the body, after the test (`while
            # ((!(!$eff23)))` over `my $eff23 = $h{"n"}` inside).
            my $test = $self->_pass_top_free($n->{id}, sub { $self->_expr($cond[0]{id}) });
            for my $v ($test =~ /(\$(?:eff|stale)\d+)\b/g) {
                die "GAP: a loop condition reads a value its body binds, ahead"
                  . " of the binding\n" if $body =~ /^\s*my \Q$v\E\b/m;
            }
            # A `next LABEL` INTO THIS LOOP SKIPS THE REST OF ITS BODY, and
            # the step is not the rest of the body: it is what perl's own
            # latch runs, so it goes where a `next` still reaches it.
            $text = $frame->{nexted}
                ? $init . $label . sprintf("while (%s) {\n%s} continue {\n%s}\n",
                    $self->_pass_top_free($n->{id}, sub { $self->_expr($cond[0]{id}) }), _indent($body), _indent($step))
                : $init . $label . sprintf("while (%s) {\n%s}\n",
                    $self->_pass_top_free($n->{id}, sub { $self->_expr($cond[0]{id}) }), _indent($body . $step));
        }

        for my $id (sort { $a <=> $b } keys %save_inv) {
            if (defined $save_inv{$id}) { $bound{$id} = $save_inv{$id} }
            else                        { delete $bound{$id} }
        }

        # RESUME AT THE EXIT'S REGION, not at the Proj. `If` resumes at the
        # Region that joins its arms and never emits it; a loop's exit Proj
        # feeds a Region of its own, and returning the Proj would leave that
        # Region to be reached as a STATEMENT, which has no spelling. A
        # one-input Region here is the loop's exit join.
        my $after = $arm{1}{id};
        my ($exit_region) = grep { ($_->{op} // '') eq 'Region' }
                            (($next_of->{ $arm{1}{id} } // [])->@*);
        $after = $exit_region->{id} if $exit_region;

        return ($text, $after);
    }

    # _bind_at_pass_top($n, $is_cell, \%arm_next) -- bind read $n to a
    # temporary assigned at the top of each pass of the loop whose header
    # memory it reads, when a store later in the pass shadows it.
    #
    # A READ UNDER A LOOP IS LEFT UNBOUND by the stale pass, because one
    # temporary assigned before the loop froze a re-read condition. A read in
    # the BODY, at the version the pass starts from, is the value before any
    # store of the pass -- and spelled where it is used, after `$pos++`, it
    # read the next one (`=1;` for `x=1;`). Bound at the top of the pass it is
    # read once each pass, where its version is. The condition's own reads are
    # not bound here: the condition runs before the body's top.
    method _bind_at_pass_top ($n, $is_cell, $arm_next) {
        my @in = ( $n->{inputs} // [] )->@*;
        shift @in if $is_cell;
        return unless @in == 1;
        my $v = $nodes->{ $in[0] } or return;
        return unless ( $v->{op} // '' ) eq 'Phi' && ( $v->{fields} // {} )->{memory};
        my $loop = $nodes->{ $v->{fields}{region} // -1 } or return;
        return unless ( $loop->{op} // '' ) eq 'Loop';
        # NOT A READ THE CONDITION MAKES: the nodes pinned on the Loop and
        # every value they read.
        my ( @q, %cond ) = map { $_->{id} } grep {
            ( $_->{control_in} // -1 ) == $loop->{id} && ( $_->{op} // '' ) ne 'Proj'
        } $self->_nodes_in_order;
        while ( defined( my $id = shift @q ) ) {
            next if $cond{$id}++;
            my $m = $nodes->{$id} // {};
            push @q, ( $m->{inputs} // [] )->@*;
        }
        # A CONSUMER THAT ALIASES the variable needs it by name, and a value
        # use may take the binding: a user call's argument is spelled by name
        # (see _call_expr), a store's target is a location. A reference, an
        # anonymous list (a foreach's or a call's), an s/// or tr///, a /g
        # match all alias, and are not spelled by name: no binding.
        for my $c ( $self->_consumers_of( $n->{id} ) ) {
            my $op = $c->{op} // '';
            return if $op =~ /\A(?:Ref|RegexSubst|Transliterate)\z/;
            return if $op =~ /\A(?:Array|Hash)Literal\z/
                && !defined( ( $c->{fields} // {} )->{symbol} );
            return if $op =~ /\A(?:RegexMatch|Match)\z/
                && ( ( $c->{fields} // {} )->{flags} // '' ) =~ /g/;
        }
        # SOME USE IN THE BODY, beyond the condition's own -- and beyond a
        # store's target, which is the location, not a read.
        return unless grep { !$cond{ $_->{id} }
                             && !( ( $_->{op} // '' ) eq 'Assign'
                                   && ( $_->{inputs}[0] // -1 ) == $n->{id} ) }
                           $self->_consumers_of( $n->{id} );
        my ($body) = grep {
            ( $_->{op} // '' ) eq 'Proj' && ( ( $_->{fields} // {} )->{index} // -1 ) == 0
                && ( ( $_->{inputs} // [] )->[0] // -1 ) == $loop->{id}
        } $self->_nodes_in_order;
        return unless $body;
        # SHADOWED: a store on the pass's own control after the top.
        my ( @queue, %seen, $shadowed ) = ( $body->{id} );
        while ( @queue && !$shadowed ) {
            my $id = shift @queue;
            next if $seen{$id}++;
            for my $c ( ( $arm_next->{$id} // [] )->@* ) {
                # (through a nested loop and past its exit: a store after it
                # is later in this pass too)
                $shadowed = 1 if ( $c->{op} // '' )
                    =~ /\A(?:Assign|EntryWrite|CellWrite|Delete|ElemRestore|Call|RegexSubst|Transliterate)\z/;
                push @queue, $c->{id};
            }
        }
        return unless $shadowed;
        my $sg = ( ( $n->{fields} // {} )->{sigil} // '$' ) =~ /\A[\@%]\z/
            ? $n->{fields}{sigil} : '$';
        $bound{ $n->{id} } = sprintf( '%sstale%d', $sg, $n->{id} );
        $hoisted{ $bound{ $n->{id} } } //= $bound{ $n->{id} };
        push $loop_top_bind{ $loop->{id} }->@*, $n;
        $pass_top_node{ $n->{id} } = 1;
        return;
    }

    # _reads_loop_memory($n) -> true for a one-input read whose memory version
    # is a Loop's memory Phi: the value the loop's pass starts from.
    method _reads_loop_memory ($n) {
        my @in = ( $n->{inputs} // [] )->@*;
        return 0 unless @in == 1;
        my $v = $nodes->{ $in[0] } or return 0;
        return 0 unless ( $v->{op} // '' ) eq 'Phi' && ( $v->{fields} // {} )->{memory};
        my $loop = $nodes->{ $v->{fields}{region} // -1 } or return 0;
        return ( $loop->{op} // '' ) eq 'Loop' ? 1 : 0;
    }

    # _pass_top_free($loop_id, $code) -> what $code renders with this loop's
    # pass-top bindings lifted: the condition runs before the body's top, and
    # re-reads the variable each pass. Rendered fresh, and not cached for the
    # body after.
    method _pass_top_free ($loop_id, $code) {
        my @ids = map { $_->{id} } ( $loop_top_bind{$loop_id} // [] )->@*;
        return $code->() unless @ids;
        delete local @bound{@ids};
        my %save = %rendered;
        %rendered = ();
        my $t = $code->();
        %rendered = %save;
        return $t;
    }

    # The nodes whose consumer list names $id.
    method _consumers_of ($id) {
        return grep { grep { $_ == $id } ( $_->{inputs} // [] )->@* }
               $self->_nodes_in_order;
    }

    # _loop_invariant_roots($test, $loop_id) -- the maximal subtrees of a
    # loop's test whose value is fixed when the loop is entered.
    #
    # Maximal, so one temporary covers a whole bound rather than one per
    # operand. The test itself is never a root: a test that depended on
    # nothing in the loop would never change, and hoisting it would turn the
    # loop into `while ($tmp)`.
    #
    # NOT-INVARIANT IS REACHING A PHI OF THIS LOOP. That is the graph's own
    # statement of what the iteration carries; anything else was computed
    # before the Loop node and cannot change while it runs.
    #
    # ONLY SUBTREES CONTAINING AN EntryDef ARE HOISTED. An EntryDef is the one
    # node whose rendering is a NAME rather than a value -- it spells the
    # variable, so it reads whatever that variable holds NOW, while the node
    # stands for the version at entry. A subtree of constants renders the same
    # text every iteration, and giving it a temporary would add a variable
    # that buys nothing.
    method _loop_invariant_roots ($test, $loop_id) {
        my %carried;
        my $carries; $carries = sub ($id, $seen) {
            return $carried{$id} if exists $carried{$id};
            return 0 if $seen->{$id}++;
            my $n = $nodes->{$id} or return 0;
            return $carried{$id} = 1
                if ($n->{op} // '') eq 'Phi'
                && ($n->{fields}{region} // -1) == $loop_id;
            my $any = 0;
            $any ||= $carries->($_, $seen) for ($n->{inputs} // [])->@*;
            return $carried{$id} = $any;
        };

        my %has_entry;
        my $names; $names = sub ($id, $seen) {
            return $has_entry{$id} if exists $has_entry{$id};
            return 0 if $seen->{$id}++;
            my $n = $nodes->{$id} or return 0;
            return $has_entry{$id} = 1 if ($n->{op} // '') eq 'EntryDef';
            my $any = 0;
            $any ||= $names->($_, $seen) for ($n->{inputs} // [])->@*;
            return $has_entry{$id} = $any;
        };

        my @roots;
        my %seen;
        my @queue = (($test->{inputs} // [])->@*);
        while (@queue) {
            my $id = shift @queue;
            next if $seen{$id}++;
            my $n = $nodes->{$id} or next;
            if ( !$carries->($id, {}) ) {
                # AN AGGREGATE IS NOT A ROOT: the hoist binds a scalar, and
                # `keys %main::` hoisted as `my $inv4 = %main::` became
                # `keys($inv4)`, which perl rejects.
                my $f = $n->{fields} // {};
                my $agg = ( $f->{sigil} // '' ) =~ /\A[\@%]\z/
                    || ( $f->{symbol} // '' ) =~ /\A[\@%]/
                    || ( $n->{stamp} // '' ) =~ /\A(?:Hash|Array|List)\z/;
                push @roots, $n if $names->($id, {}) && !$agg;
                next;
            }
            # A MEMORY EDGE IS ORDERING, NOT A VALUE TO HOIST. It makes the
            # read carried when the loop stores (so the read stays in the
            # test), but the version itself is no root: an outer loop's
            # memory Phi led to the store before it, hoisted as a value.
            next if $self->_is_memory($id) && !$self->_read_as_value($id);
            my @in = ($n->{inputs} // [])->@*;
            pop @in if defined $self->_mem_input($n);
            push @queue, @in;
        }
        return @roots;
    }

    # A loop Phi's variable. Named from the node id because SSA has no name for
    # it -- the source's `$i` is gone by the time a Phi exists, and inventing a
    # readable one risks colliding with a pad slot the program still uses.
    # A LIST-VALUED PHI NEEDS AN ARRAY. A map's accumulator is a Phi over
    # ListAppend -- measured, `Phi(7) stamp=Array` beside the index
    # `Phi(21) stamp=Int` -- and binding a list to a SCALAR collapses it to
    # the last element: `my $phi7 = ()` then `map { $_*2 } (1,2,3)` printed
    # `6` instead of `2 4 6`.
    # _loop_phi_join($n) -> the last join Region, of a loop or a branch, whose
    # Phi $n reads, or undef. A Phi whose region is a Loop settles only when the
    # loop ends, so a binding of it belongs right after the loop.
    method _loop_phi_join ($n) {
        my $last_join;
        # THROUGH PURE NODES, as _last_bound_input looks: `($c ? f() : 1) + 1`
        # reads the Phi under an Add, and the declaration floated above the if.
        # `my @l = reverse($x)` over a branch's Phi holds Call(reverse, Phi)
        # likewise, and @l held undef.
        my (@queue, %seen) = ($n->{inputs} // [])->@*;
        while (@queue) {
            my $in = shift @queue;
            my $src = defined $in && !$seen{$in}++ ? $nodes->{$in} : undef;
            next unless $src;
            if (($src->{op} // '') ne 'Phi') {
                push @queue, ($src->{inputs} // [])->@*
                    unless defined $src->{control_in}
                    || ($src->{op} // '') =~ /\A(?:Region|Loop|Proj|If|Start)\z/;
                next;
            }
            my $r = ($src->{fields} // {})->{region} // $src->{region};
            next unless defined $r;
            my $rn = $nodes->{$r};
            next unless $rn;
            # A LOOP PHI settles at the Region its loop's exit joins.
            # A BRANCH JOIN'S Phi settles at its Region, and the walk passes
            # that Region: `my @c = $p ? two() : ()` was declared above the
            # if and never assigned.
            my $join = ($rn->{op} // '') eq 'Loop'   ? $self->_loop_join($r)
                     : ($rn->{op} // '') eq 'Region' ? $r
                     :                                 undef;
            # THE LAST JOIN, NOT THE FIRST, loop or branch alike: `my @l =
            # (($h{a} //= 1), ($h{b} //= 2))` reads a Phi of each branch, and
            # `my @l = ($s, ($h{a} //= 4))` a loop's and a branch's; settled at
            # the first, it read the later temporary before its if assigned it.
            # ponytail: "last" is the highest Region id -- the producer builds
            # a join after everything before it; ask the chain if that breaks.
            $last_join = $join
                if defined $join
                && (!defined $last_join || $join > $last_join);
        }
        return $last_join;
    }

    # _last_bound_input($n) -> the last chain-bound node $n reads, in input
    # order, LOOKING THROUGH PURE NODES: `my ($a) = @{[9]}` reads the pinned
    # constructor under a PostfixDeref, and a direct-inputs-only search let
    # the binding float above the line declaring it. A bound node is where
    # the search stops -- it is what the binding must follow.
    #
    # NEVER BACK TO AN EARLIER ONE. A read that names its memory reaches two
    # bound nodes, its operand and its version, and input order is not chain
    # order: `my @r = (ref($o), ref(bless $o, "K"), ref($o))` holds
    # RefType(the bless's value, the bless) and then RefType($o, the bless);
    # the second's `$o` moved the anchor back to the `{}`, and `my @r` was
    # spelled above the bless it reads.
    method _last_bound_input ($n) {
        my ($last, %seen);
        my ($start_id) = map { $_->{id} }
            grep { ($_->{op} // '') eq 'Start' } values %$nodes;
        my $anchor = sub ($id) {
            $last = $id unless defined $last && $self->_chain_follows($last, $id);
            return;
        };
        my $visit;
        $visit = sub ($id) {
            return unless defined $id && !$seen{$id}++;
            my $m = $nodes->{$id} or return;
            # A Phi IS NOT ON THE CHAIN, bound or not: a binding filed after
            # it was never emitted. _loop_phi_join places one after its join.
            return if ($m->{op} // '') eq 'Phi';
            # A STALE OR SAVED READ IS BOUND OFF THE CHAIN, so a binding filed
            # after it was never emitted: `my @a = (1) x $z` over an entry read
            # of a shared $z vanished. One bound in the save prologue is there
            # from the start; one placed after a store's effect would need the
            # binding spliced behind it in that list, which is not done.
            if (exists $bound{$id} && !defined $m->{control_in}
                && $bound{$id} =~ /\A[\$\@%](?:stale|saved)\d+\z/) {
                # ONE PLACED AFTER A STORE anchors the reader to that store;
                # _splice_declaration puts it behind the binding in the list.
                my ($effect) = grep { grep { $_->{id} == $id } $after_effect{$_}->@* }
                    keys %after_effect;
                if (defined $effect) { $anchor->($effect); return }
                $last //= $start_id;
                return;
            }
            if (exists $bound{$id}) { $anchor->($id); return }
            # A PINNED AGGREGATE is declared where the chain reaches it, so a
            # reader must follow it just as it follows a binding: hoisted,
            # `my @c = (scalar(@b))` came above `my @b = (@a)`.
            if ($self->_is_pinned_aggregate($m)) { $anchor->($id); return }
            return if defined $m->{control_in};
            return if ($m->{op} // '') =~ /\A(?:Phi|Region|Loop|Proj|If|Start)\z/;
            $visit->($_) for ($m->{inputs} // [])->@*;
        };
        $visit->($_) for ($n->{inputs} // [])->@*;
        undef $visit;
        return $last;
    }

    # _chain_follows($later, $earlier) -> true when control reaches $later
    # from $earlier: walking back from $later by control_in, through every
    # way into a Region and the first input of a Proj, an If or a Loop.
    method _chain_follows ($later, $earlier) {
        return 0 if $later == $earlier;
        my ( @queue, %seen ) = ($later);
        while ( defined( my $id = shift @queue ) ) {
            next if $seen{$id}++;
            return 1 if $id == $earlier;
            my $m  = $nodes->{$id} or next;
            my $op = $m->{op} // '';
            my @in = ( $m->{inputs} // [] )->@*;
            push @queue, grep { defined }
                $m->{control_in},
                ( $op eq 'Region' ? @in : $op =~ /\A(?:Proj|If|Loop)\z/ ? ( $in[0] ) : () );
        }
        return 0;
    }

    # _splice_declaration(\@list, $decl) -- file a deferred aggregate
    # declaration in an effect's after-list: ahead of the reads already
    # anchored there (`my @c = g(); my $z = $c[0]; $c[0] = 1` read `$c[0]`
    # above the `my @c` it names), but behind any binding the declaration
    # itself reads (`my @h = ($$r); $$r = 2` declared `@h` over a stale
    # temporary assigned after it).
    method _splice_declaration ($list, $decl) {
        my ( @queue, %reads ) = ( $decl->{inputs} // [] )->@*;
        while (@queue) {
            my $id = shift @queue;
            next if !defined $id || $reads{$id}++;
            my $m = $nodes->{$id} or next;
            next if defined $m->{control_in}
                || ( $m->{op} // '' ) =~ /\A(?:Phi|Region|Loop|Proj|If|Start)\z/;
            push @queue, ( $m->{inputs} // [] )->@*;
        }
        my $at = 0;
        $at++ while $at < @$list
            && ( $list->[$at]{op} // '' ) =~ /\A(?:Array|Hash)Literal\z/;
        for my $i ( 0 .. $#$list ) {
            $at = $i + 1 if $reads{ $list->[$i]{id} } && $i + 1 > $at;
        }
        splice @$list, $at, 0, $decl;
    }

    # _short_circuit_join($n, \%next_of) -- the join of the branch a
    # short-circuit in $n's value takes, when its right side holds an effect
    # bound in that branch's arm; else undef.
    #
    # A BINDING OVER IT SETTLES AT THE JOIN, not after the effect. The
    # producer lowers `my @r = @ARGV && sort c 3,1,2` as an If whose arm runs
    # the sort, and And(@ARGV, sort) for the value; deferred to the sort as
    # _last_bound_input does, `my @r = ...` landed inside the arm, and the
    # print after it named an undeclared @r.
    method _short_circuit_join ($n, $next_of) {
        my ($join, %seen);
        my $visit;
        $visit = sub ($id) {
            return if defined $join || !defined $id || $seen{$id}++;
            my $m = $nodes->{$id} or return;
            return if defined $m->{control_in};
            return if ($m->{op} // '') =~ /\A(?:Phi|Region|Loop|Proj|If|Start)\z/;
            if (($m->{op} // '') =~ /\A(?:And|Or|DefinedOr)\z/) {
                my $eff = $self->_last_bound_input(
                    { inputs => [ ($m->{inputs} // [])->[1] ] });
                $join = $self->_lone_arm_join($nodes->{$eff}, $next_of)
                    if defined $eff;
                return if defined $join;
            }
            $visit->($_) for ($m->{inputs} // [])->@*;
        };
        $visit->($_) for ($n->{inputs} // [])->@*;
        undef $visit;
        return $join;
    }

    # _own_store_of($literal, $name) -- the id of the chain EntryWrite that
    # stores this named literal into its own name, or undef.
    method _own_store_of ($n, $vn) {
        for my $c (values %$nodes) {
            next unless ($c->{op} // '') eq 'EntryWrite' && defined $c->{control_in};
            next unless ($c->{inputs}[1] // -1) == $n->{id};
            my $slot = $nodes->{ $c->{inputs}[0] } // next;
            return $c->{id} if ($slot->{op} // '') eq 'EntryDef' && $self->_slot_name($slot) eq $vn;
        }
        return undef;
    }

    # A named Array/HashLiteral on the control chain: an allocation at that
    # point, which the producer pins for a `my` aggregate in a loop body.
    method _is_pinned_aggregate ($n) {
        return ($n->{op} // '') =~ /\A(?:Array|Hash)Literal\z/
            && defined $n->{control_in}
            && defined(($n->{fields} // {})->{symbol});
    }

    # A pinned literal over one builtin reverse: the producer's
    # `@a = reverse @a`.
    method _is_inplace_reverse ($n) {
        my @in = ($n->{inputs} // [])->@*;
        my $c  = @in == 1 ? ($nodes->{ $in[0] } // {}) : {};
        return ($c->{op} // '') eq 'Call'
            && (($c->{fields} // {})->{name} // '') eq 'reverse';
    }

    # _is_inline_aggregate($node) -- true for a versioned named literal that
    # only a Phi consumes and whose contents read a loop Phi: spelled as its
    # contents where the Phi is assigned, never declared.
    #
    # A WHOLE ASSIGN IN A LOOP ARM READS THE ITERATION. `for my $l (@_) { if
    # (...) { @body = @{$l->[0]} } }` builds ArrayLiteral @body over the loop
    # index Phi; hoisted to the prologue as `my @body__20 = (($_[$phi12])...)`
    # it read $phi12 before the loop declared it, and the emission did not
    # compile (chalk's Perl::Actions::AdjustBlock). The value is a copy the
    # Phi takes, so its contents are all the arm needs.
    method _is_inline_aggregate ($n) {
        return 0 unless ($n->{op} // '') =~ /\A(?:Array|Hash)Literal\z/
            && !defined $n->{control_in}
            && $self->_agg_versioned->{ $n->{id} // -1 };
        my @users = grep { grep { $_ == $n->{id} } ($_->{inputs} // [])->@* }
            values %$nodes;
        # A TERNARY'S ARM is evaluated only when chosen. Declared ahead of
        # it, `my @body__89 = ($focus->@*)` died on a $focus the condition
        # had ruled out ("Not an ARRAY reference"; chalk's
        # Perl::Actions::MethodDefinition). Spelled in the arm, it is not.
        return 1 if @users
            && !(grep { ($_->{op} // '') !~ /\A(?:Phi|TernaryExpr)\z/ } @users)
            && (grep { ($_->{op} // '') eq 'TernaryExpr' } @users)
            && !(grep { ($_->{op} // '') eq 'TernaryExpr'
                        && ($_->{inputs}[0] // -1) == $n->{id} } @users);
        return 0 unless @users && !grep { ($_->{op} // '') ne 'Phi' } @users;
        my (@queue, %seen) = ($n->{inputs} // [])->@*;
        while (@queue) {
            my $id = shift @queue;
            next if !defined $id || $seen{$id}++;
            my $c = $nodes->{$id} or next;
            if (($c->{op} // '') eq 'Phi') {
                my $r = $nodes->{ ($c->{fields} // {})->{region} // -1 } // {};
                return 1 if ($r->{op} // '') eq 'Loop';
                next;
            }
            push @queue, ($c->{inputs} // [])->@*;
        }
        return 0;
    }

    # _agg_name($node) -- an Array/HashLiteral's Perl spelling, or undef when
    # it is anonymous.
    #
    # THE SYMBOL SOMETIMES ALREADY CARRIES THE SIGIL. A PAD aggregate records
    # a bare name (`EST`) beside sigil `@`; a PACKAGE one records the whole
    # qualified spelling (`@main::EST`) and sets the sigil as well.
    # Concatenating both gave `@@main::EST`, which does not parse -- measured
    # on `our @EST = ("foo","bar")`, and base/lex.t's emitted program died at
    # compile time on exactly that.
    #
    # Whether the symbol is already spelled is what separates them, so ask the
    # symbol rather than guessing from the node.
    method _agg_name ($n) {
        my $af  = $n->{fields} // {};
        my $sym = $af->{symbol};
        return undef unless defined $sym && length $sym;

        my ($sigil, $bare) = $sym =~ /\A([\$\@%])(.*)\z/s
            ? ($1, $2) : (($af->{sigil} // '@'), $sym);
        my $name = $sigil . $self->_spell_name($bare);
        return $self->_agg_versioned->{ $n->{id} // -1 }
            ? sprintf('%s__%d', $name, $n->{id}) : $name;
    }

    # _agg_versioned() -- the named pad literals that must be spelled apart,
    # as { id => 1 }.
    #
    # A WHOLE-AGGREGATE ASSIGN IS A FRESH LITERAL WITH THE SAME NAME. Measured
    # on `my @e; for my $k (0,1) { if ($k) { @e = (0,4) } else { @e = (9) } }`:
    # LexicalAccess @e (the empty `my @e`), ArrayLiteral @e (0,4) and ArrayLiteral
    # @e (9), merged by a Ternary into a loop Phi. Each is a different value,
    # and spelled `@e` all three were declared as one variable -- `my @e`
    # twice ("masks earlier declaration"), `$k ? @e : @e`, and the entry read
    # saw the last literal instead of the empty array. perl printed `0 4`,
    # the emission `1`.
    #
    # So when a name has more than one version in the graph -- two literals,
    # or a literal beside the bare pad read -- each literal gets its own
    # variable and the pad read keeps the name. Only an unpinned pad literal:
    # a pinned one is declared where the chain reaches it, a package one is
    # observable from other graphs by name, and a slot shared with a sub is
    # written through its own store.
    field $agg_versions_for;
    field %agg_versioned;
    method _agg_versioned () {
        return \%agg_versioned
            if defined $agg_versions_for && $agg_versions_for == $nodes;
        $agg_versions_for = $nodes;
        %agg_versioned = ();
        my (%lits, %pad, %shared);
        for my $n ($self->_nodes_in_order) {
            my $op = $n->{op} // '';
            my $f  = $n->{fields} // {};
            next unless defined $f->{symbol};
            my $key = ($f->{sigil} // '') . $f->{symbol};
            if ($op eq 'LexicalAccess') {
                $f->{shared} ? ($shared{$key} = 1) : ($pad{$key} = 1);
            }
            # AN IN-PLACE REVERSE IS PINNED BUT IS NOT A `my`: it rebinds
            # the name, and declared `my @a` in an arm it shadowed the
            # version its own Reverse reads -- `@a = reverse @a; return
            # "@a"` reversed twice. It is a version like any other.
            elsif ($op =~ /\A(?:Array|Hash)Literal\z/
                   && !$self->_agg_is_package($n)
                   && (!$self->_is_pinned_aggregate($n)
                       || $self->_is_inplace_reverse($n)
                       # A PINNED COPY THAT IS NO `my` (`@l = @n` in an arm)
                       # rebinds the name the same way.
                       || ($n->{fields} // {})->{rebinds})) {
                push $lits{$key}->@*, $n->{id};
            }
        }
        for my $key (keys %lits) {
            next if $shared{$key};
            next unless $lits{$key}->@* + ($pad{$key} ? 1 : 0) > 1;
            $agg_versioned{$_} = 1 for $lits{$key}->@*;
        }
        return \%agg_versioned;
    }

    # A PUNCTUATION VARIABLE IS STORED AS ITS CONTROL CHARACTER, package
    # qualifier and all: `%{^TEST}` is `%main::\x14EST` in the symbol table,
    # and emitting that raw byte gives perl "Unrecognized character \x14".
    # The caret form is the spelling that parses, and it is the same variable.
    #
    # SHARED WITH _slot_name, which had this for scalars only -- base/lex.t
    # reaches it through `%{^TEST}` and `@{^TEST}`, which the scalar path
    # never saw.
    # perlvar: identifiers forced into package main whichever package names them.
    my %FORCED_MAIN = map { $_ => 1 } qw(ENV INC ARGV ARGVOUT SIG STDIN STDOUT STDERR);

    method _spell_name ($name) {
        my $pkg = '';
        if ($name =~ /\A(.*::)(.*)\z/s) { ($pkg, $name) = ($1, $2) }
        if ($name =~ /\A([\x00-\x1f])(.*)\z/s) {
            # Caret variables live in main:: only, and a qualifier on one is a
            # syntax error, so the package part is dropped rather than kept.
            #
            # BRACED WHEN THE NAME IS MORE THAN THE CARET LETTER. `%^TEST`
            # does not parse -- perl reads `^T` and then a bareword `EST` --
            # so a multi-character caret name needs `%{^TEST}`. Measured:
            # `%{^TEST} = (a=>1)` is accepted, `%^TEST = (a=>1)` is a syntax
            # error.
            my $caret = sprintf('^%s%s', chr(ord($1) + 64), $2);
            return length($2) ? "{$caret}" : $caret;
        }
        # PERL'S FORCED-MAIN NAMES are main's from any package, so the bare
        # spelling is the same variable -- and the one chalk's grammar reads:
        # it has no package-qualified aggregate, and rejected the emitted
        # Bootstrap::Runtime at `scalar(@main::INC)`.
        return $name if $pkg eq 'main::' && $FORCED_MAIN{$name};
        return $pkg . $name;
    }

    # Whether an aggregate is a PACKAGE variable rather than a pad slot.
    # `my @main::EST` is a syntax error -- "can't be in a package" -- so the
    # reconstructed declaration must leave the `my` off for these.
    method _agg_is_package ($n) {
        my $sym = ($n->{fields} // {})->{symbol} // '';
        return $sym =~ /::/ ? 1 : 0;
    }

    # TWO VALUES OF ONE LEXICAL AGGREGATE GET TWO NAMES. `@a = (7,8)` after
    # `my @a = (1,2)` is a second ArrayLiteral named @a, an independent value
    # in the graph; the declarations float to the prologue, so one spelling
    # put the reassign above a push on the first value:
    #
    #     my @a=(1,2); push @a,3; @a=(); print "[@a]"     perl: []
    #     my @a = (1, 2); my @a = (); push(@a, 3); ...     emitted: [3]
    #
    # Renamed only when two of them are read: an unread one is never emitted.
    # A package, cell or pinned aggregate is one variable, and keeps its name.
    method _split_rebound_aggregates () {
        my %read;
        $read{$_}++ for map { ($_->{inputs} // [])->@* } $self->_nodes_in_order;
        my %by_name;
        for my $n (sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order) {
            next unless ($n->{op} // '') =~ /\A(?:Array|Hash)Literal\z/ && $read{ $n->{id} };
            my $vn = $self->_agg_name($n) // next;
            next if $self->_agg_is_package($n) || $cell_slots{$vn}
                 || $self->_is_pinned_aggregate($n);
            push $by_name{$vn}->@*, $n;
        }
        for my $group (values %by_name) {
            my (undef, @rest) = @$group;
            $_->{fields} = { $_->{fields}->%*, symbol => "$_->{fields}{symbol}_$_->{id}" }
                for @rest;
        }
    }

    # _loop_join($loop_id) -- the Region that joins a Loop's exit, or undef.
    #
    # Found by following the loop's EXIT Proj to the Region naming it, rather
    # than by adjacency: the two Projs are the continue and exit arms, and
    # which index is which is not fixed. A Region that names a Proj of this
    # loop is the join whichever arm it came from, since only the exit arm
    # reaches code after the loop.
    method _loop_join ($loop_id) {
        my %proj = map { $_->{id} => 1 }
            grep { ($_->{op} // '') eq 'Proj'
                   && (($_->{inputs} // [])->[0] // -1) == $loop_id }
            $self->_nodes_in_order;
        return undef unless keys %proj;
        for my $n (sort { $a->{id} <=> $b->{id} } $self->_nodes_in_order) {
            next unless ($n->{op} // '') eq 'Region';
            for my $in (($n->{inputs} // [])->@*) {
                return $n->{id} if defined $in && $proj{$in};
            }
        }
        return undef;
    }

    # _feeds_list_assign($id) -- does this node's value reach an Assign with
    # more than one target?
    #
    # Such a node is evaluated in LIST context by the assignment. A pinned
    # effect cannot be: it binds to a scalar temporary at its chain position,
    # and the assignment then sees one value where the source had many.
    #
    # One hop through an ArrayLiteral counts -- `my @c = caller` builds the
    # array from the Call, and `my ($p,$f) = caller` reaches the Assign
    # directly.
    method _feeds_list_assign ($id) {
        my @seen = ($id);
        my %done;
        while (@seen) {
            my $cur = shift @seen;
            next if $done{$cur}++;
            for my $n ($self->_nodes_in_order) {
                my @in = ($n->{inputs} // [])->@*;
                next unless grep { ($_ // -1) == $cur } @in;
                my $op = $n->{op} // '';
                return 1 if $op eq 'Assign' && @in >= 3;
                push @seen, $n->{id} if $op =~ /\A(?:Array|Hash)Literal\z/;
            }
        }
        return 0;
    }

    # A LIST-CONTEXT CALL AS AN INPUT makes a merge a list: `map { $c ?
    # f($_) : 'u' }` takes everything f returns. Merged into a scalar it was
    # the count of the call's array temporary.
    # A LIST RETURN VALUE does the same: `return ()` beside `return @c` is a
    # merge of two lists, and as a scalar it held the count.
    # EXITS MERGE TWO AT A TIME, so an exit Phi's input can be the inner
    # merge's Phi: a list under it makes this one a list too.
    method _phi_takes_a_list ($p, $seen = {}) {
        return 0 if $seen->{ $p->{id} // -1 }++;
        return scalar grep {
            my $in = $nodes->{$_ // -1} // {};
            (($in->{op} // '') eq 'Call'
                && (($in->{fields} // {})->{want} // '') eq 'list')
            || (($in->{op} // '') eq 'ArrayLiteral'
                && ($in->{stamp} // '') eq 'List'
                && !defined(($in->{fields} // {})->{symbol}))
            || (($in->{op} // '') eq 'Phi'
                && $self->_phi_takes_a_list($in, $seen))
        } ($p->{inputs} // [])->@*;
    }

    method _phi_var ($p) {
        my $st = $p->{stamp} // '';
        $st = $self->_phi_aggregate_stamp($p) if $st eq 'Unknown';
        return sprintf('@phi%d', $p->{id})
            if $st eq 'Array' || $st eq 'List' || $self->_phi_takes_a_list($p);
        return sprintf('%%phi%d', $p->{id}) if $st eq 'Hash';
        return sprintf('$phi%d', $p->{id});
    }

    # _phi_aggregate_stamp($phi) -- 'Array' or 'Hash' when an Unknown-stamped
    # Phi merges whole aggregates, else ''.
    #
    # THE BARE PAD READ IS UNSTAMPED. `my @e; ... @e = (9)` in a loop merges
    # LexicalAccess @e (Unknown) with an Array literal, so the Phi is Unknown --
    # and a `$phi` took the array in scalar context: `"@e"` printed its count.
    # The inputs still say which: the pad read's sigil, an operand's stamp,
    # or (through a branch join inside the loop) another such Phi.
    method _phi_aggregate_stamp ($p, $seen = {}) {
        return '' if $seen->{ $p->{id} }++;
        for my $id (($p->{inputs} // [])->@*) {
            my $in = $nodes->{ $id // -1 } // next;
            my $op = $in->{op} // '';
            my $st = $in->{stamp} // '';
            my $sigil = ($in->{fields} // {})->{sigil} // '';
            return 'Array' if $op eq 'LexicalAccess' ? $sigil eq '@' : $st eq 'Array';
            return 'Hash'  if $op eq 'LexicalAccess' ? $sigil eq '%' : $st eq 'Hash';
            if ($op eq 'Phi' && $st eq 'Unknown') {
                my $s = $self->_phi_aggregate_stamp($in, $seen);
                return $s if $s;
            }
        }
        return '';
    }

    # '@', '%' or '$': how a function exit binds the input it is paid.
    method _exit_input_sigil ($id) {
        my $kind = $self->_phi_aggregate_stamp({ id => "in$id", inputs => [$id] });
        return $kind eq 'Hash' ? '%' : $kind eq 'Array' ? '@' : '$';
    }

    # Whether a Region is an eval's join rather than a branch's.
    #
    # ONE CONTROL INPUT AND A Phi(value, undef). A branch join has one input
    # per arm; this has one, because an eval's failure path produces no
    # separate control -- only the value forks. The Phi over it is what says
    # so, and requiring BOTH is what keeps this from claiming a Region that
    # merely happens to have one predecessor.
    # The eval join whose ENTRY is $id, or undef.
    #
    # A block eval's Region names the control node its protected body began
    # after. Finding it from the entry is what lets the walk emit the whole
    # construct in one piece instead of running into the body first.
    method _eval_join_entered_at ($id, $next_of) {
        return undef unless defined $id;
        # NESTED EVALS THAT BEGIN TOGETHER SHARE AN ENTRY: in
        # `eval { my $o = eval { ... }; ... }` both Regions name the same
        # control node. The outer one is claimed first -- its body walk then
        # starts at the same entry and claims the inner. The producer builds
        # an inner join before the outer, so the outermost unclaimed join is
        # the one with the highest id.
        my $found;
        for my $n ($self->_nodes_in_order) {
            next unless ($n->{op} // '') eq 'Region';
            next if $eval_claimed{ $n->{id} };
            my $entry = ($n->{fields} // {})->{eval_entry};
            next unless defined $entry && $entry == $id;
            $found = $n if $self->_is_eval_join($n)
                && (!$found || $n->{id} > $found->{id});
        }
        return $found;
    }

    # _eval_return_edge($arm, $next_of) -> (join id, "return VALUE;\n") when
    # the arm reaches the join of an eval being rendered (%eval_claimed) by a
    # way in other than the body's end -- a `return` in the body -- else ().
    method _eval_return_edge ($arm, $next_of) {
        for my $j ( keys %eval_claimed ) {
            my $r = $nodes->{$j} or next;
            my $k = $self->_region_pred_index( $arm, $r, $next_of );
            next unless defined $k && $k > 0;
            my ($vphi) = grep { ( $_->{op} // '' ) eq 'Phi'
                                && ( ( $_->{fields} // {} )->{region} // -1 ) == $j
                                && !$self->_is_memory( $_->{id} ) } $self->_nodes_in_order;
            return ( $j, $vphi ? sprintf( "return %s;\n", $self->_expr( $vphi->{inputs}[$k] ) ) : "return;\n" );
        }
        return;
    }

    method _is_eval_join ($n) {
        # (named by the producer: one way in, or more where the body returns)
        return 1 if defined( ( $n->{fields} // {} )->{eval_entry} );
        my @in = ($n->{inputs} // [])->@*;
        return 0 unless @in == 1;

        # A VOID EVAL HAS NO VALUE PHI. `eval { die "x\n"; };` discards the
        # result and reads only $@ afterwards, so there is nothing for a Phi
        # to merge -- and requiring one meant this Region was not recognised
        # as an eval at all. The emitted program then had NO eval: the die
        # propagated and killed it.
        #
        #     eval { die "x\n" }; print "caught\n" if $@; print "end\n";
        #       perl : caught / end
        #       emit : died with "x"
        #
        # That is a silent miscompile of exception handling, not merely a
        # missing value. The Region ITSELF says so -- `eval_entry` is on the
        # wire for exactly this -- so trust the field rather than inferring
        # the shape from a Phi that a void eval never has.
        return 1 if defined(($n->{fields} // {})->{eval_entry});

        my ($phi) = grep { ($_->{op} // '') eq 'Phi'
                        && ((($_->{fields} // {})->{region} // -1) == $n->{id})
                        && !(($_->{fields} // {})->{memory}) }   # (the join's memory version is not its value)
                    $self->_nodes_in_order;
        return 0 unless $phi;
        my @pin = ($phi->{inputs} // [])->@*;
        return 0 unless @pin == 2;

        # THE SECOND INPUT IS ALWAYS THE undef, in both eval forms: that is
        # what "or it died" means.
        my $undef = $nodes->{ $pin[1] // -1 } or return 0;
        return 0 unless ($undef->{op} // '') eq 'Constant'
            && ((($undef->{fields} // {})->{const_type} // '') eq 'undef');

        # THE FIRST INPUT DIFFERS BY FORM, and requiring it to BE the Region's
        # control input recognised only the string form:
        #
        #   eval "..."       Phi[Coerce(->Code), undef]   the Coerce IS the
        #                                                 Region's input
        #   eval { ...; 1 }  Phi[Constant 1, undef]       the Region's input is
        #                                                 the block's last EFFECT
        #
        # Measured on `if (eval { $g = 1; 1 })`: `Region(16) in=[EntryWrite(10)]`
        # with `Phi(17) in=[Constant 6, Constant 1]`. So the block's VALUE is
        # unrelated to its last effect, and the shape is identified by the
        # undef alone plus the single-input Region.
        return 1;
    }

    # The `eval { }` an eval join stands for, binding its value where the Phi
    # is read. The Phi IS the eval's value -- `eval` already yields undef on
    # failure -- so one variable serves both.
    # _emit_eval($region, $from, $next_of) -> source
    #
    # TWO FORMS SHARE THIS JOIN, and they differ in where the eval's value
    # comes from:
    #
    #   eval "..."       Region[Coerce(->Code)]   Phi[that Coerce, undef]
    #   eval { ...; 1 }  Region[last EFFECT]      Phi[Constant 1, undef]
    #
    # Measured on `if (eval { $g = 1; 1 })`: `Region(16) in=[EntryWrite(10)]`
    # with `Phi(17) in=[Constant 6, Constant 1]`. So for a BLOCK the Region's
    # input is the last statement of the body, not a value -- rendering it as
    # an expression asked for an `EntryWrite` as one.
    method _emit_eval ($region, $from, $next_of) {
        my $eff = $nodes->{ $region->{inputs}[0] };
        my ($phi) = grep { ($_->{op} // '') eq 'Phi'
                        && ((($_->{fields} // {})->{region} // -1)
                            == $region->{id})
                        # THE JOIN'S MEMORY VERSION (a caught die's $@) is
                        # not the eval's value: taken for it, a void eval
                        # rendered its memory, a store, as a value.
                        && !(($_->{fields} // {})->{memory}) }
                    $self->_nodes_in_order;

        my ($inner, $body, $val);
        if (($eff->{op} // '') eq 'Coerce'
                && ((($eff->{fields} // {})->{to_repr} // '') eq 'Code')) {
            # A STRING EVAL: the operand is the source text, which is what
            # `eval EXPR` takes.
            $inner = sprintf('eval(%s)',
                             $self->_expr(($eff->{inputs} // [])->[0]));
        }
        else {
            # A BLOCK EVAL'S BODY RUNS FROM THE ENTRY TO THE JOIN, and the
            # Region names the entry -- without it the protected statements
            # are indistinguishable from those before, and guessing left a
            # `die` outside the block (measured: the emitted program died
            # where perl printed "died g=1").
            my $entry = ($region->{fields} // {})->{eval_entry};
            die "GAP: a block eval whose Region does not name its entry"
              . " cannot be delimited -- the statements it protects are"
              . " indistinguishable from those before it\n"
                unless defined $entry;

            # The block's VALUE is the Phi's first input, unrelated to its
            # last effect, so it is emitted after the statements rather than
            # instead of them.
            # THE FLAG STOPS THE BODY WALK RE-CLAIMING THIS EVAL. It starts
            # at the entry, which is exactly the node that identifies the
            # construct, so without it _emit_from recognises the same eval
            # again and recurses forever.
            $body = do {
                local $eval_claimed{ $region->{id} } = 1;
                $self->_emit_from($entry, $next_of, $region->{id});
            };
            # A VALUE THAT IS THE BODY'S LAST EFFECT is already the body's
            # last statement, and an eval yields its last statement's value.
            # Rendered again as an expression it ran twice:
            # `eval { push @a, 1 }` pushed two elements.
            my $vid  = $phi ? ($phi->{inputs} // [])->[0] : undef;
            $val     = !$phi ? ''
                     : (defined $vid && $vid == $eff->{id}) ? ''
                     : $self->_expr($vid);
            $inner = length $val
                ? sprintf("eval {\n%s%s}", _indent($body), _indent("$val;\n"))
                : sprintf("eval {\n%s}", _indent($body));
        }

        return "$inner;\n" unless $phi;

        # AN EVAL IN ITS CALLER'S CONTEXT -- `return eval { ... }`, or a sub's
        # last statement -- yields a list to a list caller and a scalar to a
        # scalar one, () or undef if it dies. One binding cannot be both:
        # `sub w { return eval { sort ... } }` ran the sort in scalar context
        # and a list caller got (undef).
        #
        # A SCALAR VALUE THE SUB RETURNS DIRECTLY needs only the caller's
        # context at the return: the eval runs in list context, yielding
        # (value) or () if it died, and the return gives that list or its
        # one element -- undef for a scalar caller when it died. The value
        # is forced scalar, as the Phi says it is. A value that is the body's
        # last statement has no expression of its own to force, and one
        # read anywhere but a Return is not in the sub's context.
        my @readers = grep { grep { ( $_ // -1 ) == $phi->{id} } ( $_->{inputs} // [] )->@* }
                      $self->_nodes_in_order;
        if ( ( ($region->{fields} // {})->{eval_want} // '' ) eq 'runtime' && @readers ) {
            my $st = $phi->{stamp} // '';
            die "GAP: a block eval whose value goes back in its caller's context"
              . " (a sub's return value) is not yet lowered -- it is a list or a"
              . " scalar depending on the call\n"
                if $inner !~ /\Aeval \{/ || !length $val
                || $st =~ /\A(?:Array|List|Hash|Unknown)\z/
                || $self->_phi_takes_a_list($phi)
                || grep { ( $_->{op} // '' ) ne 'Return' } @readers;
            my $arr = sprintf( '@eval%d', $phi->{id} );
            ( my $one = $arr ) =~ s/\A\@/\$/;
            $bound{ $phi->{id} } = "(wantarray ? $arr : ${one}[0])";
            $hoisted{$arr} //= $arr;
            $inner = sprintf( "eval {\n%s%s}",
                _indent($body), _indent("scalar($val);\n") );
            return sprintf( "%s = %s;\n", $arr, $inner );
        }

        # The Phi is bound, so every later read names the variable. Registering
        # it here rather than in the %reads scan keeps that scan about VALUES;
        # this binding exists because the eval was placed, not because someone
        # read it.
        #
        # A LIST-CONTEXT, LIST-VALUED EVAL BINDS AN ARRAY, as a list Phi does
        # (_phi_var). `my @r = eval { sort ... }` bound to a scalar ran the sort
        # in scalar context, and @r got undef where perl has the sorted list.
        # THE CONTEXT IS THE REGION'S, not the stamp's: a scalar eval of a
        # slice is List-stamped too, and as an array it read back as the count
        # where perl gives the last element.
        # SO DOES ONE AN AGGREGATE FLATTENS, whatever the value's stamp: a
        # list eval that dies yields (), and a scalar binding gave the
        # Phi's undef -- `my @r = eval { die; (1) }` counted 1 for perl's 0.
        my $st = $phi->{stamp} // '';
        my $flattened = grep {
            ( $_->{op} // '' ) =~ /\A(?:Array|Hash)Literal\z/
                && grep { ( $_ // -1 ) == $phi->{id} } ( $_->{inputs} // [] )->@*
        } $self->_nodes_in_order;
        $bound{ $phi->{id} } = sprintf(
            ( ( ($region->{fields} // {})->{eval_want} // '' ) eq 'list'
              && ( $st eq 'Array' || $st eq 'List' || $flattened
                   || $self->_phi_takes_a_list($phi) ) )
                ? '@eval%d' : '$eval%d',
            $phi->{id});

        # A LIST ASSIGN THAT DESTRUCTURES THE EVAL'S VALUE is an Assign over
        # the Phi with no place on the chain, and nothing emits it. The
        # producer binds a lone target to a scalar Phi itself (`my ($x) = eval
        # { 4 }` round-trips), but with two targets, or a list value bound to
        # an array, the targets are read unassigned: `my ($x, $y) = eval {
        # sort ... }` printed two undefs. Refused until the assign is placed
        # at the join.
        die "GAP: a list assign that destructures a block eval's value is not"
          . " yet lowered -- nothing places the assign after the eval\n"
            if grep {
                   my @in = ( $_->{inputs} // [] )->@*;
                   ( $_->{op} // '' ) eq 'Assign'
                       && @in && $in[-1] == $phi->{id}
                       && ( @in > 2 || $bound{ $phi->{id} } =~ /\A\@/ )
               } $self->_nodes_in_order;

        # A CONDITIONAL eval's VALUE OUTLIVES ITS BLOCK. `A and B and C`
        # renders as nested ifs -- each eval happening only if the previous
        # succeeded -- but the final expression reads ALL of them:
        #
        #     my $eval10 = eval("1");
        #     if ($eval10) { my $eval20 = eval("2"); }
        #     ... $eval20 ...        <- out of scope, undef
        #
        # so a `my` at the eval's own position scopes it to the arm. Measured
        # on comp/colon.t, whose every test is an `and` chain of evals: all 11
        # came out `not ok` because each later eval read an undef.
        #
        # DECLARED AT THE TOP, ASSIGNED HERE -- the same mechanism a join Phi
        # uses, and for the same reason: the value outlives the branch that
        # produces it. %hoisted emits the declarations before the body.
        $hoisted{ $bound{ $phi->{id} } } //= $bound{ $phi->{id} };
        return sprintf("%s = %s;\n", $bound{ $phi->{id} }, $inner);
    }

    # _emit_endless_loop($n, $next_of) -> (source, id to resume from)
    #
    # `while (1) { BODY; last if C; MORE }` -- a Loop with no arms, whose exit
    # is an If inside the body. Emitted as an endless loop with an explicit
    # `last`, which is what the source said and keeps the exit where the graph
    # put it: statements after the `last` must not run on the pass that exits.
    method _emit_endless_loop ($n, $next_of) {
        # THE EXIT IS THE FIRST If ON THE CHAIN, not necessarily the node
        # pinned directly on the Loop. A body that does work before testing
        # puts that work first -- measured on base/while.t,
        # `Loop(31)` is followed by `EntryWrite(32)` and only then the If.
        my $exit;
        my $cur = $n->{id};
        for (1 .. 10_000) {
            my $succ = $next_of->{$cur} // [];
            last unless $succ->@*;
            my ($nx) = grep { ($_->{op} // '') ne 'Proj' } $succ->@*;
            $nx //= $succ->[0];
            if (($nx->{op} // '') eq 'If') { $exit = $nx; last }
            last if ($nx->{op} // '') =~ /\A(?:Loop|Region)\z/;
            $cur = $nx->{id};
        }
        die "GAP: a Loop with no Proj arms and no exit If is not yet"
          . " rendered\n" unless $exit;

        my @projs = grep { ($_->{op} // '') eq 'Proj' }
                    (($next_of->{ $exit->{id} } // [])->@*);
        my %arm = map { ($_->{fields}{index} // 0) => $_ } @projs;
        die "GAP: an endless loop whose exit If lacks both arms is not yet"
          . " rendered\n" unless exists $arm{0} && exists $arm{1};
        # ITS TRUE ARM MUST LEAVE (`last if C`). One that goes round instead --
        # `next if C`, a bare block's `redo` -- reaches no Region with a way
        # on: spelled as `last if` it ran inverted. Refused; T2 runs it.
        {
            my @s = ( $next_of->{ $arm{0}{id} } // [] )->@*;
            my ($r) = grep { ( $_->{op} // '' ) eq 'Region' } @s;
            die "GAP: an endless loop whose test goes round on its true arm (`next if`, a bare block's `redo`) is not yet rendered\n"
                if !@s || ( $r && !( $next_of->{ $r->{id} } // [] )->@* );
        }

        my @phis = sort { $a->{id} <=> $b->{id} }
                   grep { ($_->{op} // '') eq 'Phi'
                       && (($_->{fields}{region} // -1) == $n->{id})
                       # A slot carrying `shift` is a variable here too, as
                       # in _emit_loop: left out, it was never assigned.
                       && (!$self->_is_memory($_->{id})
                           || $self->_read_as_value($_->{id})) }
                   $self->_nodes_in_order;

        my $init = '';
        $alias_refs{ $_->{id} } = "phi$_->{id}" for grep { $self->_collects_places($_) } @phis;
        $init .= sprintf("my %s = %s;\n", $self->_phi_var($_),
                         $self->_expr($_->{inputs}[0])) for @phis;

        # THE BODY IS WHAT PRECEDES THE EXIT TEST, and it is reached from the
        # Loop itself rather than through a Proj -- the effects between the
        # loop header and the If are chained on control_in.
        my $body = $self->_emit_from($n->{id}, $next_of, $exit->{id});

        # THE ITERATING ARM IS INDEX 1, and whatever it holds runs after the
        # `last` on every pass that does not exit.
        # A LOOP THAT LEAVES BY THE FUNCTION'S EXIT is a frame for its arms: an
        # arm landing there is a `return`, and an arm whose other path falls
        # into the latch has no join there. Without one, `if (C) { last unless
        # D; next } last` took the exit for its join, and the `next` path
        # returned too.
        my ($exit_rgn) = grep { ($_->{op} // '') eq 'Region' }
                         (($next_of->{ $arm{0}{id} } // [])->@*);
        my $frame = $exit_rgn && $self->_is_fn_exit($exit_rgn, $next_of)
            ? { loop => $n->{id}, exit => $exit_rgn->{id},
                label => sprintf('LOOP%d', $n->{id}), used => 0,
                breaks => {}, latch => {} }
            : undef;
        push @loop_frames, $frame if $frame;
        # ANY OTHER EXIT IS THIS LOOP'S, as a headed loop's is: an arm landing
        # there is a `last`. Unset, `if (C) { next } last` walked on into the
        # code after the loop inside the arm, and the loop ran on.
        my $save_exit = $loop_exit_region;
        $loop_exit_region = $exit_rgn && !$frame ? $exit_rgn->{id} : undef;
        my %save_break = %break_assign;
        %break_assign = ();
        my $more = $self->_emit_from($arm{1}{id}, $next_of, undef);
        $loop_exit_region = $save_exit;
        %break_assign = %save_break;
        pop @loop_frames if $frame;
        # Its breaks pay nothing, so one from a nested loop is not spelled.
        die "GAP: a `last LABEL` out of an endless loop that leaves by the"
          . " function's exit is not yet rendered\n" if $frame && $frame->{used};

        my $step = '';
        if (@phis) {
            $step .= sprintf("my %s_next = %s;\n", $self->_phi_var($_),
                             $self->_expr($_->{inputs}[1])) for @phis;
            $step .= sprintf("%s = %s_next;\n", $self->_phi_var($_),
                             $self->_phi_var($_)) for @phis;
        }

        my $text = $init . sprintf("while (1) {\n%s}\n",
            _indent($body
                  . sprintf("last if %s;\n", $self->_expr($exit->{inputs}[1]))
                  . $more . $step));

        # RESUME ON THE LEAVING ARM. Index 0 is the continuation after the
        # loop, so emission carries on from there -- through its Region when
        # it has one, as every other join does.
        my $after = $arm{0}{id};
        my ($region) = grep { ($_->{op} // '') eq 'Region' }
                       (($next_of->{ $arm{0}{id} } // [])->@*);
        # NOT THE FUNCTION'S EXIT: the walk meets that Region from the arm,
        # so this path pays the exit's Phis there. Stepped over, the return
        # read a variable only a `return` inside the loop assigned.
        $after = $region->{id} if $region && !$self->_is_fn_exit($region, $next_of);

        return ($text, $after);
    }

    # _emit_if($n, $next_of) -> (source, join id)
    #
    # THE DIAMOND IS DISCHARGED BY PLACEMENT. `If` has two `Proj` successors --
    # index 0 is the true arm, index 1 the false -- and each arm's control runs
    # until both reach the `Region` that joins them. Rendering the arms as
    # if/else blocks and resuming after the Region is what makes the arms'
    # effects conditional and everything after unconditional. Neither the Proj
    # nor the Region needs a spelling of its own.
    # _reaches_region($proj, $region_id, $next_of) -> bool
    #
    # Does this arm land on $region_id without passing through another Region?
    # Used to spot a break: the arm's control chain ends at the LOOP'S EXIT
    # rather than at a join inside the body.
    #
    # Bounded by the first Region encountered, because a nested diamond inside
    # the arm converges at its own join and anything past that is no longer
    # this arm's edge.
    # Which of a Region's predecessors an arm reaches it by: the index of the
    # last node on the arm's control path before the Region, walked with
    # _reaches_region's bounds. Undef when the arm does not reach it.
    method _region_pred_index ($proj, $region, $next_of) {
        return undef unless defined $proj && $region;
        my @rin = ($region->{inputs} // [])->@*;
        my %seen;
        my @todo = ( $proj );
        while (@todo) {
            my $n = shift @todo;
            next unless $n && !$seen{ $n->{id} }++;
            next if ( $n->{op} // '' ) eq 'Region';
            next if ( $n->{op} // '' ) eq 'If' && $n->{id} != $proj->{id};
            my @succ = ( $next_of->{ $n->{id} } // [] )->@*;
            if (grep { $_->{id} == $region->{id} } @succ) {
                for my $k (0 .. $#rin) {
                    return $k if $rin[$k] == $n->{id};
                }
            }
            push @todo, @succ;
        }
        return undef;
    }

    # Is Region $n the exit of a Loop the walk ($seen) has already entered?
    method _exits_a_loop_seen ($n, $seen) {
        return scalar grep {
            my $p = $nodes->{$_} // {};
            ( $p->{op} // '' ) eq 'Proj'
                && ( ( $p->{fields} // {} )->{index} // -1 ) == 1
                && $seen->{ ( $p->{inputs} // [] )->[0] // -1 }
                && ( ( $nodes->{ $p->{inputs}[0] } // {} )->{op} // '' ) eq 'Loop'
        } ( $n->{inputs} // [] )->@*;
    }

    # Is control node $id on the sub's top-level chain -- under no arm and no
    # loop body? Walked back by control, a merge stepping to what it closes.
    method _at_top_level ($id) {
        my ($cur, %seen) = ( ( $nodes->{$id} // {} )->{control_in} );
        while ( defined $cur && !$seen{$cur}++ ) {
            my $n = $nodes->{$cur} or return 0;
            my $op = $n->{op} // '';
            return 1 if $op eq 'Start';
            return 0 if $op eq 'Proj';
            if ( $op eq 'Region' ) {
                my $h = $n->{head} // return 0;
                $cur = ( $nodes->{$h} // {} )->{control_in};
                next;
            }
            $cur = $n->{control_in};
        }
        return 0;
    }

    # The Region where both arms of $if meet again -- a two-input merge that
    # names it as its head -- or undef when one arm leaves.
    method _diamond_merge ($if) {
        my ($merge) = grep { ( $_->{op} // '' ) eq 'Region'
                             && ( $_->{head} // -1 ) == $if->{id}
                             && ( $_->{inputs} // [] )->@* == 2 }
                      $self->_nodes_in_order;
        return $merge;
    }

    method _reaches_region ($proj, $region_id, $next_of) {
        return 0 unless defined $proj && defined $region_id;
        my %seen;
        my @todo = ( $proj );
        while (@todo) {
            my $n = shift @todo;
            next unless $n && !$seen{ $n->{id} }++;
            return 1 if $n->{id} == $region_id;
            # A LOOP THE ARM RUNS is passed over: its exit Region is the far
            # side of it, not a join of this arm's. Bounded there, an arm that
            # loops before its `next` never found the latch.
            next if ( $n->{op} // '' ) eq 'Region' && $n->{id} != $region_id
                && !$self->_exits_a_loop_seen($n, \%seen);
            # BOUNDED BY A NESTED `If` TOO. Reaching the exit THROUGH another
            # branch is that branch's break, not this arm's -- measured on
            # `next if $i==2; last if $i==4`, where the next-guard's arm
            # Proj 15 -> If 18 -> Proj 19 -> Region 20 found the exit
            # transitively and the `next` was emitted as `last`.
            # UNLESS BOTH ITS ARMS MEET AGAIN -- a `die if C` diamond, whose
            # merge Region names it as its head: then the arm goes on past
            # that merge, and a `next` after it was never found (chalk's
            # LLVM::Context::_compile_regex_pattern).
            if ( ( $n->{op} // '' ) eq 'If' && $n->{id} != $proj->{id} ) {
                my $merge = $self->_diamond_merge($n);
                if ( $merge && !$seen{ $merge->{id} }++ ) {
                    return 1 if $merge->{id} == $region_id;
                    push @todo, ( $next_of->{ $merge->{id} } // [] )->@*;
                }
                # NOR WHEN EVERY ARM OF IT GETS THERE: `if (C) { next } ...;
                # next` has no merge, but both ways go round, so the arm
                # holding it does too (chalk's LLVM::Context, whose latch was
                # taken as such an If's join). An arm may get there through a
                # Region that feeds it -- the nexts merge in one at a time --
                # but BY A JUMP: entering one by its input 0 is falling
                # through the body, and every body goes round that way.
                elsif ( !$merge ) {
                    my @a = ( $next_of->{ $n->{id} } // [] )->@*;
                    my @to = ( $region_id );
                    for (my $k = 0; $k < @to; $k++) {
                        push @to, grep { ( ( $nodes->{$_} // {} )->{op} // '' ) eq 'Region'
                                         && ( $nodes->{$_}{head} // -1 )
                                            == ( $nodes->{$region_id}{head} // -2 ) }
                                       ( $nodes->{ $to[$k] }{inputs} // [] )->@*;
                    }
                    return 1 if @a == 2 && !grep { my $arm = $_;
                        !grep { $self->_reaches_region( $arm, $_, $next_of )
                                && !$self->_reaches_region( $arm,
                                       $nodes->{$_}{inputs}[0], $next_of ) } @to } @a;
                }
                next;
            }
            push @todo, ( $next_of->{ $n->{id} } // [] )->@*;
        }
        return 0;
    }

    # _break_payment(\%payments, $arm, $region_id, $next_of) -> source
    #
    # What a `last` owes the exit Phis, for the exit it arrives by. The
    # payments are keyed on the exit Region's input -- the node the break
    # arm's chain ends on -- so the arm is followed exactly as
    # _reaches_region follows it, to the node the Region consumes.
    #
    # THE VALUES ARE READ BEFORE ANY IS WRITTEN. A payment reuses the loop's
    # own variable, and a second payment's value may read the first's: each
    # goes to a temporary first, as the step at the latch does.
    method _break_payment ($payments, $arm, $region_id, $next_of) {
        return '' unless $payments->%*;
        my ($pred, %seen);
        my @todo = ( $arm );
        while (my $n = shift @todo) {
            next if $seen{ $n->{id} }++;
            my @succ = ( $next_of->{ $n->{id} } // [] )->@*;
            if ( grep { $_->{id} == $region_id } @succ ) { $pred = $n->{id}; last }
            next if ( $n->{op} // '' ) eq 'Region'
                && !$self->_exits_a_loop_seen($n, \%seen);
            # PAST A DIAMOND, as _reaches_region goes: `$b = 1 if C; last`
            # leaves by the diamond's merge, which is what the exit consumes.
            if ( ( $n->{op} // '' ) eq 'If' && $n->{id} != $arm->{id} ) {
                my $merge = $self->_diamond_merge($n);
                push @todo, $merge if $merge && !$seen{ $merge->{id} };
                next;
            }
            push @todo, @succ;
        }
        die "GAP: a break whose exit edge the walk cannot find is not yet"
          . " rendered\n" unless defined $pred;
        return $self->_pay_owed($payments, $pred);
    }

    # _pay_owed($payments, $pred) -> the assignments an exit's Phis are owed
    # by the edge from $pred.
    method _pay_owed ($payments, $pred) {
        my $owed = $payments->{$pred} // return '';
        my @phi = sort { $a <=> $b } keys %$owed;
        return sprintf("%s = %s;\n", $owed->{ $phi[0] }[0],
                       $self->_expr($owed->{ $phi[0] }[1])) if @phi == 1;
        my ($tmp, $set) = ('', '');
        for my $ph (@phi) {
            my ($var, $id) = $owed->{$ph}->@*;
            my $t = substr($var, 0, 1) . "pay$ph";
            $tmp .= sprintf("my %s = %s;\n", $t, $self->_expr($id));
            $set .= "$var = $t;\n";
        }
        return $tmp . $set;
    }

    # A Region whose control goes on to the Return: the function's exit join.
    method _is_fn_exit ($r, $next_of) {
        return scalar grep { ($_->{op} // '') eq 'Return' }
                           ($next_of->{ $r->{id} } // [])->@*;
    }

    # The function's exit Region an arm reaches, or undef -- bounded like
    # _reaches_region, so an exit through a nested branch is that branch's.
    method _arm_fn_exit ($proj, $next_of) {
        my %seen;
        my @todo = ( $proj );
        while (@todo) {
            my $n = shift @todo;
            next unless $n && !$seen{ $n->{id} }++;
            if ( ( $n->{op} // '' ) eq 'Region' ) {
                return $n->{id} if $self->_is_fn_exit( $n, $next_of );
                next;
            }
            next if ( $n->{op} // '' ) =~ /\A(?:If|Loop)\z/ && $n->{id} != $proj->{id};
            push @todo, ( $next_of->{ $n->{id} } // [] )->@*;
        }
        return undef;
    }

    method _emit_if ($n, $next_of, $outer_stop = undef) {
        my $cond = $self->_expr($n->{inputs}[1]);

        my @projs = ($next_of->{ $n->{id} } // [])->@*;
        die "GAP: an If arm that is not a Proj is not yet rendered\n"
            if grep { $_->{op} ne 'Proj' } @projs;
        die "GAP: an If with " . scalar(@projs) . " Proj arms is not yet"
          . " rendered\n" unless @projs == 1 || @projs == 2;

        my %arm = map { ($_->{fields}{index} // 0) => $_ } @projs;
        die "GAP: an If whose Projs are not indexed 0 and 1 is not yet"
          . " rendered\n" if @projs == 2
                          && !(exists $arm{0} && exists $arm{1});

        # ONE PROJ MEANS THE OTHER ARM IS EMPTY. `&&` and `||` in a condition
        # compile to NESTED Ifs on the same operand, and the inner one keeps
        # only the arm that acts -- measured on
        # `if (defined $a && $a > $b) { ... }`:
        #
        #      9 If    in=[0, 8]    8 = And(Defined, NumGt)
        #     10 Proj  index=0      13 Proj index=1
        #     14 If    in=[13, 8]   a SECOND If on the same And
        #     15 Proj  index=1      and only THIS one
        #
        # If(14) has no index-0 Proj because nothing happens there; control
        # falls straight through to the join. Requiring two Projs refused a
        # shape that is complete.
        #
        # WHICH ARM GOES MISSING VARIES, so this cannot assume. Measured
        # across the three files that refused: comp/our.t and comp/multiline.t
        # keep index 1, base/translate.t keeps index 0. A fix keyed on one
        # would have passed two files and failed the third.
        if (@projs == 1) {
            my ($idx)  = keys %arm;
            my $present = $arm{$idx};
            my $join    = $self->_lone_arm_join($present, $next_of);
            my $body    = $self->_emit_from($present->{id}, $next_of, $join);

            # THE EMPTY ARM IS NOT AN `else {}`. It is the absence of one, and
            # the CONDITION must be negated when the arm that acts is the
            # FALSE one -- emitting `if (c) {body}` for an index-1 Proj would
            # run the body exactly when perl does not.
            # THE EMPTY ARM STILL CONTRIBUTES A PHI INPUT, so the
            # declaration seeds the variable with it and the present arm
            # overwrites -- the empty arm has no block to assign in.
            my ($decl, %assign) = $self->_join_phis($join, { $idx => $present },
                                                    $idx, $next_of);
            $body .= $assign{$idx} // '';

            my $text = $idx == 0
                ? sprintf("if (%s) {\n%s}\n", $cond, _indent($body))
                : sprintf("if (!(%s)) {\n%s}\n", $cond, _indent($body));
            return ($decl . $text, $join);
        }

        # AN ARM THAT LANDS ON THE LOOP'S EXIT IS A `last`, NOT A JOIN.
        #
        # A mid-body break reaches the graph as an extra predecessor of the
        # loop's exit Region, so the two arms do NOT converge inside the body:
        # one continues, one leaves. Treated as an ordinary diamond, the
        # leaving arm's continuation was emitted INSIDE the loop and again at
        # the exit -- measured on
        # `while ($i<5) { $i++; last if $i==4; $s += $i }`, perl prints 6 and
        # the emitted program printed 615.
        #
        # `last` IS THE WHOLE ARM. Everything the break path would do after
        # leaving belongs to the code after the loop, which the exit walk
        # already emits -- so the arm is exactly the loop control, and the
        # other arm carries the rest of the body.
        # AN ARM THAT LEAVES AN ENCLOSING LOOP is a `last LABEL` when it lands
        # on that loop's exit and a `next LABEL` when it lands on its latch;
        # the innermost loop's exit is the plain `last` below.
        my @edges;
        push @edges, { region => $loop_exit_region, word => 'last',
                       pay => sub ($arm) { $self->_break_payment(\%break_assign,
                           $arm, $loop_exit_region, $next_of) } }
            if defined $loop_exit_region;
        for my $fi ( 0 .. $#loop_frames ) {
            my $f = $loop_frames[$fi];
            my $inner = $fi == $#loop_frames;
            push @edges, { region => $f->{exit}, word => "last $f->{label}",
                           frame => $f,
                           pay => sub ($arm) { $self->_break_payment($f->{breaks},
                               $arm, $f->{exit}, $next_of) } }
                if defined $f->{exit} && !$inner;
            # The innermost loop's latch too: a `next` ending an arm of its
            # own body. Plain `next` there; the label only for an outer loop.
            for my $r ( sort { $a <=> $b } keys $f->{latch}->%* ) {
                push @edges, { region => $r,
                               word => $inner ? 'next' : "next $f->{label}",
                               frame => $f,
                               pay => sub ($arm = undef) {
                                   # The input this arm enters the latch by.
                                   my $k = $self->_region_pred_index(
                                       $arm, $nodes->{$r}, $next_of );
                                   my $out = join '', map {
                                       sprintf("%s = %s;\n", $bound{ $_->{id} },
                                           $self->_expr($_->{inputs}[$k // 1])) }
                                       $f->{latch}{$r}->@*;
                                   # A LATCH REGION THAT FEEDS ANOTHER -- the
                                   # nexts merge in one at a time -- is paid
                                   # on through each later one, by the input
                                   # it enters that one by. Stopped at the
                                   # first, the latch read a later next's
                                   # value (1-3-4b for perl's 1-2a3-4b).
                                   my ($cur, %seen) = ($r);
                                   while (!$seen{$cur}++) {
                                       my ($r2, $j);
                                       for my $c (sort { $a <=> $b } keys $f->{latch}->%*) {
                                           my @in = ($nodes->{$c}{inputs} // [])->@*;
                                           ($j) = grep { $in[$_] == $cur } 0 .. $#in;
                                           $r2 = $c, last if defined $j;
                                       }
                                       last unless defined $r2;
                                       $out .= sprintf("%s = %s;\n", $bound{ $_->{id} },
                                           $self->_expr($_->{inputs}[$j]))
                                           for $f->{latch}{$r2}->@*;
                                       $cur = $r2;
                                   }
                                   $out } };
            }
        }
        # AN ARM THAT RETURNS FROM INSIDE A LOOP lands on the function's exit
        # Region; the arm is emitted whole, ending in its `return`.
        # SO DOES ONE INSIDE AN ENCLOSING ARM ($outer_stop): its sibling falls
        # through to the enclosing join, and the two meet only at the exit --
        # taken as this If's join, the fall-through ran on past the enclosing
        # one, and the code after it was emitted inside the arm and again
        # after it. Not when the enclosing join IS the exit: then the two meet
        # where the walk stops anyway, and _join_phis pays the exit's values.
        if (@loop_frames
            || (defined $outer_stop && $nodes->{$outer_stop}
                && !$self->_is_fn_exit($nodes->{$outer_stop}, $next_of))) {
            for my $ix ( 0, 1 ) {
                my $r = $arm{$ix} && $self->_arm_fn_exit( $arm{$ix}, $next_of )
                    or next;
                push @edges, { region => $r, word => 'return',
                               pay => sub ($arm = undef) { '' } };
            }
        }
        for my $edge (@edges) {
            for my $ix ( 0, 1 ) {
                next unless $arm{$ix}
                    && $self->_reaches_region( $arm{$ix}, $edge->{region},
                                               $next_of );
                # THE FALL-THROUGH REACHES THE LATCH TOO. When the If's join IS
                # the latch -- `if (C) {A} else {B; next}` -- both arms land
                # on it, and the `next` is the one that enters by an edge
                # input, not by input 0.
                next if $edge->{word} =~ /\Anext\b/
                    && $self->_reaches_region( $arm{$ix},
                           $nodes->{ $edge->{region} }{inputs}[0], $next_of );
                if ( my $f = $edge->{frame} ) {
                    $f->{used} = 1 if $edge->{word} =~ / /;
                    $f->{nexted} = 1 if $edge->{word} =~ /\Anext\b/;
                }
                my $rest_ix = 1 - $ix;
                # THE REST STOPS WHERE THE ENCLOSING WALK STOPS. Stopped only at
                # the loop exit, it ran on through an enclosing join -- the
                # `next if` merge -- and emitted the continue block inside the
                # else arm, before the enclosing walk emitted it again (corpus
                # 137 printed c1 twice).
                # UNLESS IT FALLS STRAIGHT INTO THE LATCH: `last unless
                # defined $h; $cur = $h; next` reaches the latch by its own
                # chain, and stops there to pay what it computed on the way.
                my $latch_join = $self->_lone_arm_join( $arm{$rest_ix}, $next_of );
                $latch_join = undef unless defined $latch_join
                    && ( grep { exists $_->{latch}{$latch_join} } @loop_frames )
                    && $self->_reaches_region( $arm{$rest_ix}, $latch_join, $next_of );
                my $rest = $self->_emit_from( $arm{$rest_ix}{id}, $next_of,
                                              $latch_join // $outer_stop // $loop_exit_region );
                # The condition is written so the BREAKING arm is the one that
                # runs: an index-1 break means the loop leaves when the test is
                # FALSE, so the spelling negates.
                # THE EXIT PHIS ARE PAID HERE. Each records what the loop
                # variable must hold on this path; assigning before the `last`
                # is what makes a post-loop read correct on both exits.
                # WHAT THE ARM DOES BEFORE IT LEAVES runs before the jump: a
                # store pinned between the arm's Proj and the exit Region --
                # `$so = $i; last` into a demoted slot -- was left out, and
                # the loop exited without it.
                # THE ARM FIRST, THEN THE PAYMENT: the exit values are what
                # the variables hold on leaving, and the arm still reads them
                # as they were -- paid first, `$so = $i + 1` read the paid $i.
                # AND RENDERED AFTER IT TOO: a payment may read a join inside
                # the arm, bound only when the arm is emitted (`$j = $k + 1 +
                # $hi_used` after an `if` that sets $hi_used; chalk's
                # LLVM::Context::_compile_regex_pattern).
                my $leave;
                if ( $edge->{word} eq 'return' ) {
                    my $pay = $edge->{pay}->($arm{$ix});
                    # A RETURN FROM INSIDE AN EVAL being rendered leaves the EVAL:
                    # walked unbounded it reached the eval's join and rendered the
                    # eval again, without end.
                    if ( my ($ej, $ret) = $self->_eval_return_edge( $arm{$ix}, $next_of ) ) {
                        $leave = $pay . $self->_emit_from( $arm{$ix}{id}, $next_of, $ej ) . $ret;
                    }
                    else {
                        $leave = $pay . $self->_emit_from( $arm{$ix}{id}, $next_of, undef );
                    }
                }
                else {
                    my $body = $self->_emit_from( $arm{$ix}{id}, $next_of, $edge->{region} );
                    $leave = $body . $edge->{pay}->($arm{$ix}) . "$edge->{word};\n";
                }
                my $text = $ix == 0
                    ? sprintf("if (%s) {\n%s}\n", $cond, _indent($leave))
                    : sprintf("if (!(%s)) {\n%s}\n", $cond, _indent($leave));

                # THE REST GOES ROUND TOO when it reaches a later latch Region
                # than the enclosing join -- `next if A; ...; if (B) { next }
                # ...; next` -- and then it is a `next` of its own. Run on as
                # a fall-through, it went on past the enclosing join, whose
                # code paid the latch the other path's values (2!3!4!5! for
                # perl's 2-3-4!5-).
                my ($redge) = grep {
                    $_->{word} =~ /\Anext\b/
                    && $_->{region} != ($outer_stop // -1)
                    && $self->_reaches_region( $arm{$rest_ix}, $_->{region}, $next_of )
                    && !$self->_reaches_region( $arm{$rest_ix},
                           $nodes->{ $_->{region} }{inputs}[0], $next_of )
                } @edges;
                if ( $redge && defined $outer_stop ) {
                    if ( my $f = $redge->{frame} ) {
                        $f->{used} = 1 if $redge->{word} =~ / /;
                        $f->{nexted} = 1;
                    }
                    my $rpay = $redge->{pay}->( $arm{$rest_ix} );
                    return ( $text
                             . $self->_emit_from( $arm{$rest_ix}{id}, $next_of,
                                                  $redge->{region} )
                             . $rpay . "$redge->{word};\n", undef );
                }

                # THE REST ARM MAY STILL REACH A BODY MERGE. With a `next`
                # earlier in the same body, the bottom of the body is a Region
                # joining the next-taken arm with this break's not-taken arm --
                # measured on `next if $i==2; last if $i==4`:
                #
                #     Proj 27 = If 14 (next)  index 0
                #     Proj 28 = If 18 (break) index 1
                #     Region 29 in=[27, 28]
                #     Phi 30   in=[4, 26] pred=[27, 28]
                #
                # Returning undef left Phi 30 unbound, and reading it refused.
                # Only the REST arm is a predecessor of that Region: the break
                # arm leaves. That is the lone-arm shape _join_phis already
                # handles -- the predecessor with no arm seeds the declaration
                # and the present arm assigns.
                # NOR IS AN EDGE'S TARGET a body merge: the rest reaches an
                # enclosing loop's exit or latch only through a later edge of
                # its own, and resuming there emitted the code after the outer
                # loop inside the inner one.
                # NOR ANYTHING PAST ONE: a rest arm that only goes round again
                # first meets the function's exit, through the loop's exit --
                # `last if A; return X if B` resumed there, and the code after
                # the loop was emitted inside the body.
                # A REST THAT FELL INTO THE LATCH pays it after what it ran,
                # since that is where its values come from. Skipped, the latch
                # variables kept the other arm's values and the loop never
                # moved on. Silent on base: a hang.
                if ( defined $latch_join ) {
                    my ($bdecl, %bassign)
                        = $self->_join_phis( $latch_join, { $rest_ix => $arm{$rest_ix} }, undef, $next_of );
                    return ( $bdecl . $text . $rest . ( $bassign{$rest_ix} // '' ),
                             $latch_join );
                }
                my $bjoin = $self->_lone_arm_join( $arm{$rest_ix}, $next_of );
                if ( defined $bjoin
                     && !grep { my $r = $_->{region};
                                grep { $_ == $bjoin }
                                     $self->_control_reachable( $r, $next_of ) }
                             @edges ) {
                    my ($bdecl, %bassign)
                        = $self->_join_phis( $bjoin, { $rest_ix => $arm{$rest_ix} }, undef, $next_of );
                    return ( $bdecl . $text . ( $bassign{$rest_ix} // '' ) . $rest,
                             $bjoin );
                }
                return ( $text . $rest, undef );
            }
        }

        # WHERE THE ARMS CONVERGE. A Region's inputs are the arms' last control
        # nodes, so it is the join. Find it by looking for the Region that both
        # arms reach.
        my $join = $self->_join_region($arm{0}, $arm{1}, $next_of);
        # ONE ARM LEAVES, THE OTHER FALLS THROUGH TO THE ENCLOSING JOIN:
        # `if (A) { if (B) { return 1 } return 2 }` inside an enclosing arm
        # meets its sibling only at the function's exit. The enclosing join
        # is where the walk stops, so it is this If's join as well -- taken
        # as the exit, the code after the enclosing join was emitted inside
        # this If's other arm and again after it, and a value bound in one
        # copy was unset in the other.
        # SO DOES ONE THAT MEETS ITS SIBLING AT THE LATCH, past the enclosing
        # join: `next if A; if (!defined $o) { return if B; next }` inside the
        # `next if`'s fall-through. Taken for the join, the latch's variables
        # were renamed under the loop that declared them.
        if (defined $join && defined $outer_stop && $nodes->{$outer_stop}
            && $join != $outer_stop
            && ($self->_is_fn_exit($nodes->{$join}, $next_of)
                || grep { $_ == $join } $self->_control_reachable($outer_stop, $next_of))
            && !$self->_is_fn_exit($nodes->{$outer_stop}, $next_of)
            && grep { my $p = $_;
                      grep { $_ == $outer_stop } $self->_control_reachable($p->{id}, $next_of) }
                    $arm{0}, $arm{1}) {
            $join = $outer_stop;
        }
        # ONE ARM LEAVES AND THEY MEET NOWHERE -- a try whose catch dies --
        # and the other falls through to the enclosing join. Unbounded, that
        # arm was emitted on through the join into the exit, which read the
        # join's value before the enclosing if bound it.
        if (!defined $join && defined $outer_stop && $nodes->{$outer_stop}
            && grep { my $p = $_;
                      grep { $_ == $outer_stop } $self->_control_reachable($p->{id}, $next_of) }
                    $arm{0}, $arm{1}) {
            $join = $outer_stop;
        }

        my $t = $self->_emit_from($arm{0}{id}, $next_of, $join);
        my $f = $self->_emit_from($arm{1}{id}, $next_of, $join);

        # A VALUE PHI AT THE JOIN IS A VARIABLE EACH ARM ASSIGNS. `if (c) {
        # return 1 } ... return 0` merges two values at the Region, and SSA
        # has no name for the result -- so the emitter declares one before the
        # branch and each arm writes its own input.
        #
        # WHICH INPUT BELONGS TO WHICH ARM IS ON THE NODE. The Phi carries
        # `predecessors`, the Proj ids in the same order as its inputs --
        # measured, `Phi(18) in=[1,2] predecessors=[10,15]`. Pairing by
        # position against %arm would be a guess; this is the graph saying so.
        my ($decl, %assign) = $self->_join_phis($join, \%arm, undef, $next_of);
        $t .= $assign{0} // '';
        $f .= $assign{1} // '';

        my $text = sprintf("if (%s) {\n%s}\n", $cond, _indent($t));
        $text = sprintf("if (%s) {\n%s} else {\n%s}\n",
            $cond, _indent($t), _indent($f)) if length $f;

        return ($decl . $text, $join);
    }

    # The join a lone arm falls through to: the first Region it reaches that
    # ALSO names the If's own predecessor, because the empty arm's control is
    # the If's control unchanged.
    #
    # _join_region cannot be used -- it needs two arms to intersect. Here the
    # empty arm contributes no nodes at all, so the join is identified by the
    # arm that does exist reaching a Region.
    #
    # A REGION WHOLLY INSIDE THE ARM IS NOT IT. A diamond the arm builds and
    # closes itself -- a short-circuit whose right side calls -- has every
    # input reachable from the arm; taking it for the join resumed the walk
    # there, and everything after it was emitted twice.
    # The arm a pinned conditional rebind names (1 or 2), or undef.
    method _rebind_arm ($n) {
        return undef unless ($n->{op} // '') eq 'TernaryExpr';
        return (($n->{fields} // {})->{rebind_arm});
    }

    method _lone_arm_join ($present, $next_of) {
        my @reach = $self->_control_reachable($present->{id}, $next_of);
        my %inside = map { $_ => 1 } $present->{id}, @reach;
        for my $id (@reach) {
            my $n = $nodes->{$id} or next;
            next unless ($n->{op} // '') eq 'Region';
            next unless grep { defined && !$inside{$_} } ($n->{inputs} // [])->@*;
            return $id;
        }
        return undef;
    }

    # The predecessor of $join an arm's fall-through reaches it by, or undef.
    # The fall-through steps over a nested If to that If's own merge (the
    # Region whose head it is) -- the paths inside the nested If are its arms'
    # to pay -- and ends where it reaches $join. A nested If with no merge, or
    # a node with more than one way on, leaves no single fall-through.
    # ponytail: a linear scan for the merge per nested If; index heads if slow.
    # ONE ANSWER PER ARM AND JOIN: asked again for every Phi of every nested
    # If, a dispatch of guarded returns re-walked the whole chain each time.
    method _arm_spine_pred ($proj, $join, $next_of) {
        my $key = join ':', $proj->{id}, $join, 0 + $next_of;
        return $spine_memo{$key} if exists $spine_memo{$key};
        return $spine_memo{$key} = $self->_arm_spine_pred_walk($proj, $join, $next_of);
    }

    method _arm_spine_pred_walk ($proj, $join, $next_of) {
        my ($n, %seen) = ($proj);
        while ($n && !$seen{ $n->{id} }++) {
            my $op = $n->{op} // '';
            return undef if $op eq 'Loop';
            if ($op eq 'If') {
                my $if = $n;
                ($n) = grep { ($_->{op} // '') eq 'Region' && ($_->{head} // -1) == $n->{id} }
                       values %$nodes;
                next if $n;
                # A NESTED IF WITH NO MERGE whose other arms leave -- `last if
                # D; next` -- falls through along the one arm that reaches
                # $join: the code after it runs on that arm alone. Unpaid,
                # the latch lost every value on the path (`next if A; $s .=
                # $i; last if B; next` printed 3 for perl's 23).
                # THE OTHERS MUST NOT REACH $join AT ALL: an arm that reaches
                # it by more than one way (a nested if/else whose arms each
                # return) leaves no single fall-through, and paying the one
                # found ran after every way (`$phi = $b` after the else).
                my %sp;
                for my $a (($next_of->{ $if->{id} } // [])->@*) {
                    my $sp = $self->_arm_spine_pred($a, $join, $next_of);
                    if (defined $sp) { $sp{$sp} = 1; next }
                    return undef if grep { $_ == $join }
                        $self->_control_reachable($a->{id}, $next_of);
                }
                return keys(%sp) == 1 ? (keys %sp)[0] : undef;
            }
            my @succ = ($next_of->{ $n->{id} } // [])->@*;
            return $n->{id} if grep { $_->{id} == $join } @succ;
            return undef unless @succ == 1;
            $n = $succ[0];
        }
        return undef;
    }

    # _join_phis($join, \%arm, $lone_idx) -> ($declaration, %per_arm_assignment)
    #
    # The VALUE Phis merging at $join, as a variable each arm assigns. A Phi's
    # `predecessors` field lists the Proj ids in the same order as its inputs,
    # so each input is matched to its arm by the graph rather than by position
    # -- measured, `Phi(18) in=[1,2] predecessors=[10,15]`.
    #
    # MEMORY PHIS ARE SKIPPED. They merge chains, not values, and are
    # discharged by placement like the Region itself.
    #
    # WITH A LONE ARM the absent one has no block to assign in, so the
    # declaration is seeded with ITS input and the present arm overwrites. The
    # declaration must come BEFORE the `if`, because a `my` inside the block
    # goes out of scope exactly where the join needs it.
    method _join_phis ($join, $arm, $lone_idx = undef, $next_of = {}) {
        return ('') unless defined $join;

        # AN EVAL'S JOIN, reached from inside its body: an arm arriving by any
        # way in but the first (the body's end) is a `return` in the body,
        # which leaves the EVAL with its value -- `return VALUE` inside the
        # block says exactly that. The body's own end is the eval's value, the
        # eval's rendering's to emit; nothing is declared.
        if ( defined( ( $nodes->{$join}{fields} // {} )->{eval_entry} ) ) {
            my ($vphi) = grep { ( $_->{op} // '' ) eq 'Phi'
                                && ( ( $_->{fields} // {} )->{region} // -1 ) == $join
                                && !$self->_is_memory( $_->{id} ) } $self->_nodes_in_order;
            my %assign;
            for my $ix ( keys $arm->%* ) {
                my $k = $self->_region_pred_index( $arm->{$ix}, $nodes->{$join}, $next_of );
                next unless defined $k && $k > 0;
                $assign{$ix} = $vphi
                    ? sprintf( "return %s;\n", $self->_expr( $vphi->{inputs}[$k] ) )
                    : "return;\n";
            }
            return ( '', %assign );
        }

        my @phis = sort { $a->{id} <=> $b->{id} }
                   grep { ($_->{op} // '') eq 'Phi'
                       && ((($_->{fields} // {})->{region} // -1) == $join)
                       && (!$self->_is_memory($_->{id})
                           || $self->_read_as_value($_->{id})) }
                   $self->_nodes_in_order;
        return ('') unless @phis;

        my %proj_arm = map { $arm->{$_}{id} => $_ } keys $arm->%*;

        my ($decl, %assign) = ('');
        my %returned;   # call id -> arm -> the arm already returns it
        for my $p (@phis) {
            my @in   = ($p->{inputs} // [])->@*;
            my @pred = ((($p->{fields} // {})->{predecessors}) // [])->@*;
            # A JOIN OF JOINS carries no `predecessors`: its Region's inputs
            # are those predecessors, in the same order (latch Regions that
            # merge the nexts one at a time).
            @pred = ( $nodes->{$join}{inputs} // [] )->@*
                if !@pred && ( $nodes->{$join}{inputs} // [] )->@* == @in;
            die "GAP: a join Phi with " . scalar(@in) . " inputs and "
              . scalar(@pred) . " predecessors is not yet rendered\n"
                unless @in == @pred && @in;

            # A MERGE OF WHOLE AGGREGATES is an aggregate variable, though the
            # Phi arrives unstamped -- see _phi_aggregate_stamp.
            # ONE STAMPED AS A CONTAINER IS ONE TOO: an in-place sort in an
            # arm merges two ArrayLiterals, an Array Phi, and as `$phi` the
            # join read the array's count -- `if (...) { @a = sort ... @a }`
            # printed 3 for `1 2 3`.
            my $st  = $p->{stamp} // '';
            my $agg = $st eq 'Unknown' ? $self->_phi_aggregate_stamp($p)
                    : $st =~ /\A(?:Array|Hash)\z/ ? $st : '';
            my $var = sprintf($self->_phi_takes_a_list($p) || $agg eq 'Array' ? '@phi%d'
                            : $agg eq 'Hash' ? '%%phi%d' : '$phi%d', $p->{id});
            # A LATCH PHI KEEPS THE VARIABLE ITS LOOP DECLARED, also where the
            # latch is this if's join: a `next` already pays it by that name,
            # and renamed here the continue block read a variable only the
            # fall-through assigned (r3 for perl's r23). Its inputs are all
            # inside the loop, so it has no seed to hoist.
            my $latch = ($bound{ $p->{id} } // '') =~ /\A[\$\@%]latch\d+\z/
                ? $bound{ $p->{id} } : undef;
            $var = $latch if defined $latch;

            # DECLARED AT THE TOP OF THE SUB, NOT BEFORE THIS `if`. A join
            # can OUTLIVE the branch that assigns into it -- measured on a
            # nested early return, `Phi(18) region=17` is the FUNCTION EXIT's
            # join, bound while emitting the inner If. Declaring it there put
            # `my $phi18 = 0` inside the outer `if`, so the trailing
            # `return $phi18` was out of scope and the sub returned undef.
            #
            # The ASSIGNMENTS stay in their arms; only the declaration moves.
            $hoisted{$var} //= $var unless defined $latch;

            # Seed with whichever input has no arm to assign in: the lone
            # case's absent arm, or the first input when every arm is present
            # (overwritten either way, and a declared-but-unset variable would
            # warn).
            # THE SEED GOES WITH THE DECLARATION, not into this branch. It
            # is the input from a predecessor with no block to assign in, so
            # the path that reaches the join WITHOUT entering the branch is
            # exactly the path it is for -- measured, `$phi18 = 0` emitted
            # inside the outer `if` left f(0) returning undef, because f(0)
            # never enters it.
            #
            # WHEN EVERY ARM ASSIGNS THERE IS NO SEED TO WRITE. The fallback
            # `$seed //= 0` spelled the first input at the DECLARATION, which is
            # a value the arms overwrite on every path -- dead, by this branch's
            # own account. Dead and not harmless: the expression is spelled at
            # the top of the sub, so any temporary it reads has to exist there
            # too. Measured on perl's t/base/rs.t, the seed was
            # `my $phi285 = ($stale26 + 1)` above `my $stale26;`, so it read
            # undef, and a Phi that both arms set took `1` on the way in.
            #
            # A bare `my $x;` warns on USE, not on declaration, and a variable
            # every arm assigns is never used unset.
            # NOT FROM INSIDE A LOOP: such a predecessor is a `return` spelled
            # where it happens, and never reads this variable -- its value may
            # name a loop variable that does not exist yet (corpus 008).
            # NOR FROM INSIDE AN ARM: a nested branch's arm assigns its own
            # input when that branch is emitted. Seeded here, its value was
            # spelled ahead of the guard -- `my $phi = $c->[0]` above
            # `unless (ref $c eq 'ARRAY')`, which died under strict refs.
            # NOR FROM A PATH THAT NEVER MEETS THIS IF: a `return` from an
            # earlier if pays the exit itself, and seeded here its value was
            # spelled at the top of the sub, ahead of the `my` it reads
            # (`my $phi72 = $r;` above `my ($l, $r) = @_`, chalk's
            # Semiring::Structural::add).
            my $if_id = (map { ($_->{inputs} // [])->[0] } values $arm->%*)[0];
            my %below = defined $if_id
                ? map { $_ => 1 } $self->_control_reachable($if_id, $next_of) : ();
            my ($seed) = grep { !exists $proj_arm{ $pred[$_] }
                                && !$self->_inside_loop($pred[$_])
                                && !$self->_under_proj($pred[$_], \%proj_arm)
                                && (!defined $if_id || $below{ $pred[$_] }
                                    || grep { $_ == $if_id }
                                       $self->_control_reachable($pred[$_], $next_of)) } 0 .. $#in;
            $hoisted{$var} = defined $seed
                ? sprintf('%s = %s', $var, $self->_expr($in[$seed]))
                : $var
                unless defined $latch;

            # A RETURNED CALL BESIDE A SCALAR: `if ($x) { return g() }
            # return 7` runs g in the caller's context -- a Call with no
            # `want` -- and the exit's scalar variable took g's count, or its
            # last value alone for a method. Which one the caller gets is
            # decided at run time.
            my $exit = $var =~ /\A\$/ && grep { ($_->{op} // '') eq 'Return'
                && ($_->{control_in} // -1) == $join } $self->_nodes_in_order;
            for my $i (0 .. $#in) {
                # AN ARM PAYS THE PREDECESSOR ITS FALL-THROUGH ENDS ON, which
                # is not always its own Proj. `if (!C) { if (D) { return X } }
                # return E` binds the exit join twice, inner if then outer, and
                # E comes in by a Region joining the outer true arm and the
                # inner false one -- a predecessor neither if had an arm for.
                # The outer if found that path under its own arms and wrote no
                # seed, so no path assigned E and the sub returned undef.
                # The arm's own Proj still names it: the producer records an
                # arm's Proj as the predecessor even where a nested merge is
                # the Region's actual input.
                my @arms = grep { my $sp;
                                  $arm->{$_}{id} == $pred[$i]
                                  || (defined($sp = $self->_arm_spine_pred($arm->{$_}, $join, $next_of))
                                      && $sp == $pred[$i]) } sort keys $arm->%*;
                next unless @arms;
                my $e = $self->_expr($in[$i]);
                # NOT AN ARRAY: `return @o` in scalar context IS its count.
                # ONLY A CALLEE THIS GRAPH SET SHOWS RETURNING A LIST: one
                # whose body is not here is taken for a scalar, as before.
                my $c = $nodes->{ $in[$i] };
                # THE ARM RETURNS THE CALL ITSELF, in the caller's context:
                # once, though the exit merges it twice (value and scalar
                # reading).
                if ($c && $inline_return{ $c->{id} }) {
                    $assign{$_} .= sprintf("return %s;\n", $e)
                        for grep { !$returned{ $c->{id} }{$_}++ } @arms;
                    next;
                }
                die "GAP: a function exit merges a returned list with a scalar;"
                  . " a call returned in the caller's context is bound to one\n"
                    if $exit && $c && ($c->{op} // '') eq 'Call'
                    && ( ($c->{fields} // {})->{want} // 'caller' ) eq 'caller'
                    && $self->_callee_returns_list($c);
                $assign{$_} .= sprintf("%s = %s;\n", $var, $e) for @arms;
            }
            $bound{ $p->{id} } = $var;
        }
        return ($decl, %assign);
    }

    # The Region both arms converge on, or undef when they do not rejoin (each
    # arm leaving the program, say). Its inputs ARE the arms' last control
    # nodes, so a Region naming a node reachable from each arm is the join.
    # Is this control node inside a loop's body? Walked back along control to
    # the first Loop (yes) or Start, or a merge, which says no single path.
    # Does the sub or method this Call names, if its graph is in this set,
    # return a list -- a Return carrying [list, scalar], or an aggregate?
    method _callee_returns_list ($c) {
        my $f = $c->{fields} // {};
        my $kind = $f->{dispatch_kind} // '';
        my $name = $f->{name} // return 0;
        # A METHOD ON AN INVOCANT OF NO KNOWN CLASS is looked for in this
        # sub's package: a wrong guess only refuses.
        my ($pkg) = ($current_sub // '') =~ /\A(.*)::[^:]+\z/;
        my $key = $kind eq 'direct' ? $name
                : $kind eq 'method' && defined($f->{class_name} // $pkg)
                    ? ($f->{class_name} // $pkg) . "::$name"
                : return 0;
        my $g = $all_methods->{$key} or return 0;
        my %by = map { $_->{id} => $_ } ($g->{nodes} // [])->@*;
        my (%seen, @todo);
        for my $r (grep { ($_->{op} // '') eq 'Return' } values %by) {
            my @in = ($r->{inputs} // [])->@*;
            return 1 if @in == 2;
            push @todo, @in;
        }
        # THROUGH THE EXIT'S PHIS, to what each path returns.
        while (defined(my $id = shift @todo)) {
            next if $seen{$id}++;
            my $v = $by{$id} or next;
            my $op = $v->{op} // '';
            my $sig = ($v->{fields} // {})->{sigil} // '';
            return 1 if $op =~ /\A(?:ArrayLiteral|HashLiteral|ArgsSource)\z/
                || ($op =~ /\A(?:PostfixDeref|LexicalAccess)\z/ && $sig =~ /\A[\@%]\z/);
            push @todo, ($v->{inputs} // [])->@* if $op eq 'Phi';
        }
        return 0;
    }

    # The outermost Loop whose body holds control node $id, or undef. Walked
    # back along control: a join through the If or Loop that opened it, a
    # Loop's body Proj into the Loop, and on out from the Loop's entry.
    method _outermost_loop ($id) {
        my (%seen, $loop);
        while (defined $id && !$seen{$id}++) {
            my $n = $nodes->{$id} or last;
            my $op = $n->{op} // '';
            last if $op eq 'Start';
            if ($op eq 'Proj') {
                my $src = $nodes->{ ($n->{inputs} // [])->[0] // -1 } or last;
                $loop = $src->{id} if ($src->{op} // '') eq 'Loop'
                                   && (($n->{fields} // {})->{index} // 0) == 0;
                $id = $src->{id};
                next;
            }
            $id = $op eq 'Region' && defined $n->{head} ? $n->{head}
                : $op =~ /\A(?:If|Loop|Region)\z/ ? ($n->{inputs} // [])->[0]
                :                                    $n->{control_in};
        }
        return $loop;
    }

    method _inside_loop ($id) {
        my %seen;
        while (defined $id && !$seen{$id}++) {
            my $n = $nodes->{$id} or return 0;
            my $op = $n->{op} // '';
            return 1 if $op eq 'Loop';
            return 0 if $op eq 'Start' || $op eq 'Region';
            $id = $op =~ /\A(?:Proj|If)\z/ ? ($n->{inputs} // [])->[0]
                                             : $n->{control_in};
        }
        return 0;
    }

    # Is this control node on a path from one of the given arm Projs? Walked
    # back along control, as _inside_loop is, to an arm (yes) or a Start or a
    # merge (no single path to say).
    # A MERGE WHOSE EVERY PREDECESSOR IS UNDER AN ARM IS UNDER IT TOO: an
    # `or die` inside the arm joins its live path and its Unwind before the
    # arm goes on, and stopping there took the rest of the arm for no arm's --
    # its value was seeded at the top of the sub, ahead of what it reads.
    # ONE ANSWER PER MERGE ($memo): walked afresh, each merge doubled the walk,
    # and a dispatch of a hundred guarded returns never finished.
    method _under_proj ($id, $projs, $seen = {}, $memo = {}) {
        while (defined $id && !$seen->{$id}++) {
            return 1 if exists $projs->{$id};
            my $n = $nodes->{$id} or return 0;
            my $op = $n->{op} // '';
            if ($op eq 'Region') {
                return $memo->{$id} if exists $memo->{$id};
                my @in = grep { defined } ($n->{inputs} // [])->@*;
                # Each predecessor walks its own path; they meet again above
                # the merge, so one seen-set would stop the second walk there.
                return $memo->{$id} = ( @in
                    && !grep { !$self->_under_proj($_, $projs, {%$seen}, $memo) } @in ) ? 1 : 0;
            }
            return 0 if $op eq 'Start';
            # A LOOP IS ENTERED ONE WAY, its first input: one inside the arm
            # leaves its exit inside the arm too.
            $id = $op =~ /\A(?:Proj|If|Loop)\z/ ? ($n->{inputs} // [])->[0]
                                             : $n->{control_in};
        }
        return 0;
    }

    method _join_region ($true_proj, $false_proj, $next_of) {
        my %from_true = map { $_ => 1 } $self->_control_reachable($true_proj->{id}, $next_of);
        # A LOOP'S EXIT IS NOT AN ARM JOIN. An arm whose nested guard breaks
        # (`if (C) { last unless D; ... }`) reaches the exit before the join,
        # and the other arm reaches it too, through the rest of the body --
        # taken for the join, the exit's Phis were read as the If's.
        my %exit = map { $_ => 1 } grep { defined }
                   $loop_exit_region, map { $_->{exit} } @loop_frames;
        my @cand;
        for my $id ($self->_control_reachable($false_proj->{id}, $next_of)) {
            next if $exit{$id};
            my $n = $nodes->{$id} or next;
            next unless $n->{op} eq 'Region';
            my @ins = ($n->{inputs} // [])->@*;
            push @cand, $id if (grep { $from_true{$_} } @ins)
                            && (grep { !$from_true{$_} } @ins);
        }
        # THE FUNCTION'S EXIT IS A NESTED GUARD'S EDGE, NOT THIS IF'S JOIN,
        # when the arms also meet somewhere else. A guarded return in one arm
        # reaches the exit in fewer steps than its fall-through reaches the
        # arms' merge, and the other arm reaches the exit too, through a later
        # return -- `if (!$o) { return 1 if $s } return 2 if $o > 5`. Taken
        # for the join, the rest of the body ran inside both arms.
        # SO IS A LOOP'S LATCH, a nested `next`'s edge: `next if A && B;
        # next unless C; ...` merges the first `next` with the fall-through,
        # then that with the second `next` at the latch, and the walk from
        # the false arm meets the latch first. Taken for the join, the first
        # merge's values never reached the latch variables.
        my %latch = map { map { $_ => 1 } keys $_->{latch}->%* } @loop_frames;
        # Only when the arms meet somewhere else: a latch both reach is the
        # join, before the function's exit.
        my @inner = grep { !$self->_is_fn_exit($nodes->{$_}, $next_of) } @cand;
        my @plain = grep { !$latch{$_} } @inner;
        @cand = @plain ? @plain : @inner ? @inner : @cand;
        return $cand[0];
    }

    # Every control node reachable forward from $id, including Region inputs
    # (a Region takes its predecessors as data inputs, not via control_in).
    method _control_reachable ($id, $next_of) {
        my (%seen, @queue, @out);
        @queue = ($id);
        while (@queue) {
            my $cur = shift @queue;
            next if $seen{$cur}++;
            push @out, $cur;
            push @queue, map { $_->{id} } ($next_of->{$cur} // [])->@*;
            # A Region consumes the arm's last control node as an input, so it
            # is a forward step the control_in index does not record.
            for my $n ($self->_nodes_in_order) {
                next unless $n->{op} eq 'Region';
                push @queue, $n->{id}
                    if grep { $_ == $cur } (($n->{inputs} // [])->@*);
            }
        }
        return @out;
    }

    # INDENTATION IS COSMETIC AND MUST STAY THAT WAY. Splitting the emitted
    # source on every newline also splits newlines INSIDE string literals, so
    # "ok 1\n" came out as "ok 1\n    " -- the indent became part of the
    # program's OUTPUT. Emit statements as a list instead of re-splitting text,
    # and a literal is never touched.
    sub _indent ($text) {
        return $text;
    }

    method _emit_statement ($n, $next_of) {
        my $op = $n->{op};
        # Spelled in the `return` that follows it -- see %inline_return.
        return '' if $inline_return{ $n->{id} };

        # `print (EXPR)` IS NOT `print EXPR`. Perl parses a leading open paren
        # as the complete argument list and discards whatever follows -- the
        # classic gotcha -- so `print ($c ? "y" : "n"), "\n"` prints only the
        # ternary. Measured: the emitted program printed "y\n" where the
        # original printed "n\n". Interposing `join('')` keeps the argument
        # list a list without ever starting it with a paren.
        # THE SEPARATOR IS $,, which print puts between its items and an
        # empty join did not: `local $, = "-"; print 1, 2` printed `12`.
        # See $print_sep.
        # A DEFERRED AGGREGATE DECLARATION, placed after the effect it holds
        # rather than in the prologue. See _emit_control_chain.
        if ($op =~ /\A(?:Array|Hash)Literal\z/) {
            my $af = $n->{fields} // {};
            die "GAP: an anonymous $op reached as a statement is not yet"
              . " rendered\n" unless defined $af->{symbol};
            # THE PROLOGUE'S RULE: a package aggregate needs no `my`, and a
            # shared one was declared above the subs -- a `my` here masks it.
            my $vn = $self->_agg_name($n);
            return sprintf("%s%s = (%s);\n",
                ($self->_agg_is_package($n) || $cell_slots{$vn} ? '' : 'my '), $vn,
                join(', ', map { $self->_expr($_) } (($n->{inputs} // [])->@*)));
        }

        # A DEFERRED STALE READ, bound to a temporary and placed right after the
        # node that produced its memory version -- see _emit_control_chain's
        # stale-read pass. Spelled from the SLOT: _expr would return the
        # temporary's own name, the same trap the `local` save prologue notes.
        # A class field's versioned read is deferred the same way; one pinned
        # on the chain is an ordinary bound effect, below.
        if ($op eq 'EntryDef'
            || ($op eq 'FieldAccess' && !defined $n->{control_in})) {
            # A PINNED READ NOTHING READS is no effect: a catch that leaves
            # by `last` or `return` without naming its error pins the `$@`
            # read where the eval ends, and nothing consumes it.
            return '' if $op eq 'EntryDef' && !exists $bound{ $n->{id} }
                && !$self->_consumers_of($n->{id});
            die "GAP: an EntryDef reached as a statement with no binding is"
              . " not yet rendered\n" unless exists $bound{ $n->{id} };
            my $var = $bound{ $n->{id} };
            # NO `my` WHEN THE DECLARATION IS HOISTED -- the assignment may sit
            # inside a block the read outlives.
            return sprintf( "%s%s = %s;\n",
                ( exists $hoisted{$var} ? '' : 'my ' ),
                $var, $self->_slot_name($n) );
        }

        # A MATCH PINNED FOR ITS PLACE whose value nothing reads -- a void
        # `$s =~ m/b/g;`, run for the pos() it leaves. The statement is the
        # expression; a read of it elsewhere is bound instead and never lands
        # here.
        # A DESTRUCTIVE s/// OR tr/// THAT NOTHING READS is still the
        # mutation. With its pad subject demoted, later reads go through
        # memory rather than through this node, so it can reach the chain
        # unbound -- corpus 098's `s{a}{ ... }e` did -- and the helper that
        # renders the bound form renders this one too.
        if ($op eq 'RegexSubst' || $op eq 'Transliterate') {
            my $text = $self->_counted_lexical_subst($n);
            return $text if defined $text;
        }

        if ($op eq 'RegexMatch' || $op eq 'Match') {
            return $self->_expr_uncached( $n->{id} ) . ";\n";
        }

        # A DEFERRED STALE ELEMENT READ OR COUNT, OR A READ THROUGH A SCALAR
        # REFERENCE -- see the stale-read pass. Spelled uncached: _expr would
        # return the temporary's own name.
        # SO IS A KEYS OR VALUES bound to a list temporary.
        # SO IS A CLASS READ (`ref`, `blessed`, `reftype`) bound to a scalar one.
        # SO IS AN ALIAS LIST beside other items: references to its scalars.
        if ((($op eq 'Subscript' || $op eq 'Count' || $op eq 'PostfixDeref' || $op eq 'RefType' || $op eq 'AliasList')
             || ($op eq 'Call' && !defined $n->{control_in}
                 && ( ($bound{ $n->{id} } // '') =~ /\A\@stale\d+\z/
                      || ( ($bound{ $n->{id} } // '') =~ /\A\$stale\d+\z/
                           && ( ($n->{fields} // {})->{name} =~ /\A(?:keys|values)\z/
                                || B::SoN::EffectTable::reads_at_version( ($n->{fields} // {})->{name} ) ) ) )))
            && exists $bound{ $n->{id} }) {
            my $var  = $bound{ $n->{id} };
            my $text = $self->_expr_uncached( $n->{id} );
            # WHAT WAS ANCHORED TO THIS READ FOLLOWS IT. The read is itself
            # deferred, off the chain, so the chain's flush never reaches its
            # own list: `my @h = ($$r); $$r = 2` filed `my @h = ($stale8)`
            # after node 8 and it was never emitted.
            return sprintf( "%s%s = %s;\n",
                ( exists $hoisted{$var} ? '' : 'my ' ), $var, $text )
                . join '', map { $self->_emit_statement($_, $next_of) }
                    ( $after_effect{ $n->{id} } // [] )->@*;
        }

        # A SORT PINNED FOR ITS COMPARATOR whose list nothing reads still
        # sorts: the producer pins a list-context sort, and says so with
        # want => 'list'. Bare, it is a void sort, which perl skips without
        # calling the comparator -- so only that want earns the `() =`.
        if ($op eq 'Call' && (($n->{fields} // {})->{name} // '') eq 'sort'
            && (($n->{fields} // {})->{want} // '') eq 'list') {
            return '() = ' . $self->_expr_uncached( $n->{id} ) . ";\n";
        }

        # THE SAME, FOR A DEMOTED LEXICAL -- spelled from its name, for the
        # same reason.
        if ($op eq 'LexicalAccess') {
            die "GAP: a LexicalAccess reached as a statement with no binding is"
              . " not yet rendered\n" unless exists $bound{ $n->{id} };
            my $var = $bound{ $n->{id} };
            return sprintf( "%s%s = %s;\n",
                ( exists $hoisted{$var} ? '' : 'my ' ),
                $var, $self->_location( $n->{id} ) );
        }
        # A CELL READ the same way, spelled from its cell.
        if ($op eq 'CellRead') {
            die "GAP: a CellRead reached as a statement with no binding is"
              . " not yet rendered\n" unless exists $bound{ $n->{id} };
            my $var = $bound{ $n->{id} };
            return sprintf( "%s%s = %s;\n",
                ( exists $hoisted{$var} ? '' : 'my ' ),
                $var, $self->_expr( ( $n->{inputs} // [] )->[0] ) );
        }

        # AN Unwind IS A `die`. Measured across the three corpus files that
        # refused -- twelve nodes, uniform: no fields, control_in the chain
        # predecessor, inputs either one value node or nothing. The producer
        # builds it at two sites and both comments say `die`.
        #
        # TWO SHAPES HID BEHIND THE ONE MESSAGE, and one spelling covers both
        # because it is the node's own semantics:
        #
        #   arm terminator   control_in is an If's Proj, and the Unwind is
        #                    consumed as a Region input (the join). 11 of 12.
        #   body terminator  control_in is Start, no Region names it, and a
        #                    Return follows. 1 of 12: `sub v5 { die }`.
        #
        # THE CHAIN WALKS PAST IT, which is harmless: control does not
        # continue past a die, so whatever follows is unreachable and stays
        # observationally equivalent. Measured, what follows is the undef
        # Constant Return that _emit_statement already suppresses.
        #
        # ZERO INPUTS IS A BARE `die`, 3 of the 12. Indexing inputs[0]
        # unconditionally would render `die undef`, a different message.
        #
        # NOT AN ARRAYREF, whatever Unwind.pm's comment says: on the wire all
        # twelve carry a flat single value or nothing.
        # A CELL WRITE IS AN ASSIGNMENT TO THE SHARED VARIABLE. inputs are
        # [cell, value, memory]; the node becomes the new memory version,
        # which is what makes a sibling closure's read observe it.
        # A DELETE REMOVES A KEY, and advances memory so a later `exists`
        # sees it gone. Same [container, key, memory] shape as Exists.
        # A `local` ELEMENT'S RESTORE IS PERL'S OWN: the store was spelled
        # `local` in a block of its own, and this closes it -- the block's
        # end is where perl puts the element back.
        # One made on a `return`'s path spells nothing: the return puts it back.
        return ( ($n->{fields} // {})->{at_return} ? '' : "}\n" ) if $op eq 'ElemRestore';
        # (perl's own scopes end where the text's do)
        return '' if $op eq 'ScopeDrop';
        # (a command whose output nothing reads)
        return $self->_expr( $n->{id} ) . ";\n" if $op eq 'BacktickExpr';

        # A FOREACH PASS'S TOPIC is aliased for the pass, as perl's foreach
        # aliases it: a callee reads and writes it by name. Restored at the
        # end of the loop body's block. Over a hole the reference is undef,
        # and a fresh undef stands in rather than creating the element.
        if ($op eq 'LocalAlias') {
            my ($ref) = ($n->{inputs} // [])->@*;
            my $name = ($n->{fields} // {})->{name} // '_';
            my $rhs = $self->_expr($ref);
            my $rop = $nodes->{$ref}{op} // '';
            # A RANGE PASS'S VALUE is no element: a fresh copy, so a callee's
            # write does not move the counter.
            $rhs = $rop eq 'TernaryExpr' ? sprintf('%s // \(my $hole%d)', $rhs, $n->{id})
                 : $rop eq 'Ref'         ? $rhs
                 :                         sprintf('\(my $topic%d = %s)', $n->{id}, $rhs);
            return "use feature 'refaliasing'; no warnings 'experimental::refaliasing';"
                 . " \\local \$$name = $rhs;\n";
        }

        if ($op eq 'Delete') {
            my @din = ($n->{inputs} // [])->@*;
            $self->_refuse_delete_local(@din);
            die "GAP: a Delete with " . scalar(@din) . " inputs is not yet"
              . " rendered\n" unless @din >= 2;
            # (A HASH SLICE OF A LIST: each key deleted in order, the list
            # made first -- `delete @h{@k}` in void context)
            return sprintf( "delete(%s) for (%s);\n", $self->_element( $din[0], q{$_}, q{hash} ), $self->_expr( $din[1] ) )
                if ( ( $n->{fields} // {} )->{kind} // q{} ) eq q{hash_slice};
            return sprintf("delete(%s);\n",
                $self->_element($din[0], $self->_expr($din[1]),
                    ($n->{fields} // {})->{kind}));
        }

        if ($op eq 'CellWrite') {
            my @cin = ($n->{inputs} // [])->@*;
            die "GAP: a CellWrite with " . scalar(@cin) . " inputs is not yet"
              . " rendered\n" unless @cin >= 2;
            return sprintf("%s = %s;\n",
                $self->_expr($cin[0]), $self->_expr($cin[1]));
        }

        if ($op eq 'Unwind') {
            my @in = ($n->{inputs} // [])->@*;
            return "die;\n" unless @in;
            # EVERY OPERAND: `die LIST` joins them all into the message, and
            # spelling only the first lost the rest (corpus 056). PARENTHESISED:
            # `die (X), Y` is `die(X)` and a separate list.
            return sprintf("die(%s);\n", join(', ', map { $self->_expr($_) } @in));
        }

        if ($op eq 'Print') {
            my ($fh, @args) = $self->_print_parts($n);
            return sprintf("print %sjoin(%s, %s);\n", $fh, $print_sep, join(', ', @args));
        }

        # A package scalar store. The EntryDef names the slot; emitting the
        # assignment in chain order is what makes later reads observe it.
        if ($op eq 'EntryWrite') {
            my $slot = $nodes->{ $n->{inputs}[0] };

            # A STORE OF A PACKAGE AGGREGATE'S OWN LITERAL into it says
            # nothing: `our %X = (...)` builds the literal named %X -- which is
            # emitted as the assignment -- and stores it into %X, and both
            # spelled out gave `%P::X = (...); %P::X = %P::X;`.
            my $self_val = $nodes->{ $n->{inputs}[1] // -1 };
            return ''
                if $self_val && ($self_val->{op} // '') =~ /\A(?:Array|Hash)Literal\z/
                && defined(($self_val->{fields} // {})->{symbol})
                && $slot && ($slot->{op} // '') eq 'EntryDef'
                && ($self->_agg_name($self_val) // '') eq $self->_slot_name($slot);

            # A COUNTED s/// MUST RUN EXACTLY ONCE. The RegexSubst has two
            # consumers -- this store, and the RegexSubstCount over it -- and
            # each rendered the substitution independently, so the emitted
            # program ran it twice. The second run saw the already-substituted
            # string and counted zero. Measured on
            # `our $s="aaa"; my $n = ($s =~ s/a/b/g); print "$n $s"`:
            #
            #     perl  : 3 bbb
            #     before: " bbb" -- right string, count lost
            #
            # The destructive form does BOTH jobs: it mutates the slot in
            # place and yields the count. So emit it here, bound, and let the
            # count read the binding instead of substituting again.
            my $val = $nodes->{ $n->{inputs}[1] // -1 };
            if ($val && ($val->{op} // '') eq 'RegexSubst'
                && !exists $bound{ $val->{id} }
                && $self->_counted_subst($val->{id})) {
                my $lv = $self->_subst_lvalue($val);
                if (defined $lv && $lv eq $self->_slot_name($slot)) {
                    my $f = $val->{fields} // {};
                    ( my $flags = $f->{flags} // '' ) =~ s/r//g;
                    $flags = _with_charset($flags);
                    my ($pat, $rep) = $self->_subst_operands($val);
                    my $var = sprintf('$subst%d', $val->{id});
                    $bound{ $val->{id} }            = $lv;
                    $subst_count_var{ $val->{id} }  = $var;
                    return sprintf("my %s = (%s =~ s{%s}{%s}%s);\n",
                        $var, $lv, $pat, $rep, $flags);
                }
            }

            # A `local` OF A NAMED SCALAR (design B, section 4) binds the name
            # to a new scalar holding the value: a glob assignment of a
            # reference to a fresh one, so the scalar it was bound to -- which
            # an alias or a saved reference holds -- keeps its value.
            if ( $n->{fields} && $n->{fields}{local} && $slot && ( $slot->{op} // '' ) eq 'EntryDef' ) {
                my $name = $self->_slot_name($slot);
                $name =~ s/\A[\$\@\%\&\*]//;
                return sprintf( "*%s = \\do { my \$l = %s };\n", $name, $self->_expr( $n->{inputs}[1] ) );
            }

            # A BINDING IS RENDERED AS A GLOB ASSIGNMENT, because that is the
            # only Perl spelling that ALIASES a name rather than storing into
            # it. Emitted as a store it is a wrong answer, not an imprecise
            # one -- measured on `our @SRC=(1,2,3); *crackers=\@SRC;`:
            #
            #     perl      prints "1 2 3"
            #     as store  `@main::crackers = \(@main::SRC);` prints nothing
            #
            # The sigil on the target entry says WHICH slot the binding picked
            # (the RHS's type selected it), and the glob spelling drops the
            # sigil because `*name = REF` re-derives the slot from the
            # reference's kind -- the same dispatch perl itself does.
            if ( $n->{fields} && $n->{fields}{binds} ) {
                # THE `*` GOES TOO. This stripped `$@%&` and not `*`, which
                # was invisible while the slot sigil was always resolved to one
                # of those four -- and became `**main::B = ...` the moment an
                # all-slot alias kept its `*`. A syntax error, from a character
                # class that enumerated four of the five sigils.
                my $name = $self->_slot_name($slot);
                $name =~ s/\A[\$\@\%\&\*]//;

                # A GLOB VALUE NEEDS ITS SIGIL, and the `glob` Constant renders
                # the BAREWORD -- correct where a handle is named (`close FOO`)
                # and wrong on the right of a glob assignment:
                #
                #     our @A=(1,2); our @B; *B = *A;
                #       *main::B = A;    A is a bareword -- prints 0
                #       *main::B = *A;   prints 2
                #
                # Spelled HERE rather than in the shared renderer, because the
                # difference is POSITION rather than node kind: this branch is
                # the one that knows it is emitting a glob assignment. Changing
                # `_constant` would put a star on every bareword filehandle.
                my $rhs = $nodes->{ $n->{inputs}[1] };
                # A `local @a` / `local %h` SWAP: the old aggregate's reference
                # is saved here, where it is still in the slot, for the
                # restore that binds it back -- the Ref over a read of this
                # name at this store's memory version.
                my $save = '';
                if ( $rhs && ( $rhs->{op} // '' ) =~ /\A(?:Array|Hash)Literal\z/
                     && !defined( ( $rhs->{fields} // {} )->{symbol} ) ) {
                    my $mem = $n->{inputs}[2] // -1;
                    for my $r ( $self->_nodes_in_order ) {
                        next unless ( $r->{op} // '' ) eq 'Ref';
                        my $in = $nodes->{ ( $r->{inputs} // [] )->[0] // -1 } // next;
                        next unless ( $in->{op} // '' ) eq 'EntryDef'
                            && ( ( $in->{inputs} // [] )->[-1] // -2 ) == $mem
                            && $self->_slot_name($in) eq $self->_slot_name($slot);
                        $bound{ $r->{id} } //= sprintf( '$saved%d', $r->{id} );
                        $save = sprintf( "my %s = \\%s;\n", $bound{ $r->{id} }, $self->_slot_name($in) );
                    }
                }
                my $val = ( $rhs && ( $rhs->{op} // '' ) eq 'Constant'
                            && ( ( $rhs->{fields} // {} )->{const_type} // '' )
                               eq 'glob' )
                    ? '*' . ( $rhs->{fields} // {} )->{value}
                    : $self->_expr( $n->{inputs}[1] );

                return sprintf( "%s*%s = %s;\n", $save, $name, $val );
            }

            return sprintf("%s = %s;\n",
                $self->_slot_name($slot), $self->_expr($n->{inputs}[1]));
        }

        # A LIST ASSIGN binds N targets from N values: inputs are the targets
        # followed by the values. `my ($a,$b) = (2,3)` is one statement, and
        # emitting it as one is what puts the slots in scope for later reads.
        if ($op eq 'Assign') {
            my @in = ($n->{inputs} // [])->@*;

            # A SHARED AGGREGATE'S OWN INITIALISATION -- `@l` stored from the
            # literal that already carries its name -- is the prologue's
            # `@l = (...)`; spelled again here it is `@l = (@l)`.
            if (@in == 2) {
                my ($t, $v) = map { $nodes->{$_} // {} } @in;
                return '' if ($t->{op} // '') eq 'LexicalAccess'
                    && ($t->{fields} // {})->{shared}
                    && ($v->{op} // '') =~ /\A(?:Array|Hash)Literal\z/
                    && (($v->{fields} // {})->{symbol} // '')
                       eq (($t->{fields} // {})->{symbol} // '');

                # A PARAMETER STORED INTO ITS OWN SLOT -- a demoted parameter's
                # entry store -- is the prologue's `my $v = $_[N]`; spelled
                # again here it is a second `my $v`.
                # AND IT DECLARES THE SLOT: a later store is no second `my`.
                if (($t->{op} // '') eq 'LexicalAccess'
                    && ($v->{op} // '') eq 'Parameter'
                    && $self->_param_as_variable($v)
                    && '$' . (($t->{fields} // {})->{symbol} // '')
                       eq (($v->{fields} // {})->{name} // '')) {
                    $pad_declared{ $v->{fields}{name} } = 1;
                    return '';
                }

                # A BRANCHED DEFAULT'S MERGE STORED INTO ITS PARAMETER'S SLOT
                # -- a Phi over the raw argument of that name -- assigns the
                # parameter the signature declared. A second `my` masks it.
                # Not marked declared: an inner `my $x` is another variable.
                if (($t->{op} // '') eq 'LexicalAccess'
                    && ($v->{op} // '') eq 'Phi'
                    && $self->_signature_of($current_sub)) {
                    my $pname = '$' . (($t->{fields} // {})->{symbol} // '');
                    return sprintf("%s = %s;\n",
                                   $self->_location($in[0]), $self->_expr($in[1]))
                        if grep {
                            my $a = $nodes->{ $_ // -1 } // {};
                            ($a->{op} // '') eq 'Parameter'
                                && (($a->{fields} // {})->{name} // '') eq $pname
                        } ($v->{inputs} // [])->@*;
                }
            }

            # A COUNTED s/// STORED THROUGH AN Assign STILL RUNS TWICE. The
            # foreach form writes back through an Assign rather than an
            # EntryWrite -- `for my $s (@w)` aliases the iterator to the
            # element, so the store is `Assign($w[$i], RegexSubst)` -- and the
            # store/count pair double-evaluates exactly as the EntryWrite case
            # did before the fix above.
            #
            # NOT FIXED THE SAME WAY. By the time this branch runs, the
            # generic chain walker has already bound the RegexSubst to an
            # `$effN` holding the substituted STRING, and emitting the
            # destructive form here ADDS a statement rather than replacing
            # that one -- measured, the emitted loop carried the substitution
            # three times. Suppressing the earlier binding is a change to the
            # chain walker, not to this branch.
            #
            # OBSERVATIONALLY EQUIVALENT TODAY, including on non-idempotent
            # patterns -- measured on `s/a/ab/g`, `s/x/xx/g` and `s/b/bb/g`
            # over a foreach element, all three agreeing with perl. The store
            # renders the /r form, which does NOT mutate, so the destructive
            # run in the count position still sees the original subject and
            # the store's own write-back lands last.
            #
            # It stops being equivalent the moment the replacement has a side
            # effect, since that would run twice. `s///e` in a foreach is a
            # producer GAP today (measured: no __PROGRAM__ in the graph), so
            # the shape is not reachable -- but this is a latent hazard, not a
            # settled correctness argument.

            # TARGETS FIRST, THEN VALUES -- and the counts need not match. An
            # even split was wrong: `my ($x,$y) = @_` is TWO targets from ONE
            # source (the ArgsSource), and `my ($a,$b) = (2,3)` is two from
            # two. The targets are the leading slot nodes; everything after
            # them is the value list.
            # A PostfixDeref IS A TARGET TOO. `$$r = 7` stores through a
            # reference, and leaving it off this list made the Assign report
            # ZERO targets and refuse -- an allow-list missing the one form
            # nobody had written a test for yet.
            #
            # AN ArgsSource IS A TARGET ONLY IN FIRST POSITION. `@_ = LIST`
            # assigns into the argument array, which is an ordinary lvalue --
            # but `my ($a,$b) = @_` has an ArgsSource as its VALUE, and both
            # spell the same node kind.
            #
            # POSITION IS THE DISCRIMINATING PROPERTY, not the kind. Adding
            # ArgsSource to the kind list outright made `my ($where,$num) = @_`
            # in base/lex.t's `sub T` consume its own RHS: three inputs, all
            # "targets", no values left, and the Assign refused.
            #
            # A PostfixDeref IS AMBIGUOUS THE SAME WAY. `$$r = 7` makes it a
            # target, but `my ($a,$b) = @$r` makes it the SOURCE -- and both
            # spell the same node kind. Measured on comp/require.t:
            #
            #     Assign in=[LexicalAccess x5, PostfixDeref]
            #
            # which is `my (...) = @$ref`. Walking it as a sixth target left
            # NO values and refused.
            #
            # A TRAILING PostfixDeref AFTER A PAD TARGET IS THE SOURCE. It
            # cannot be a target there: a list assign's targets are all
            # lvalues, and perl writes `($$r, $$s) = ...` with the derefs
            # FIRST, never one deref after five pad slots.
            my $t = 0;
            $t++ while $t < @in
                && (($nodes->{ $in[$t] }{op} // '')
                      =~ /\A(?:LexicalAccess|EntryDef|Subscript)\z/
                    || ($t == 0
                        && ($nodes->{ $in[$t] }{op} // '') eq 'ArgsSource')
                    # A FIELD AGGREGATE FIRST is the target -- `%h = ...` --
                    # and the same kind later in the list is a value read,
                    # past the targets the wire counts (`($a, $b) = ...`).
                    || ($t < (($n->{fields} // {})->{targets} // 1)
                        && ($nodes->{ $in[$t] }{op} // '') eq 'FieldAccess')
                    || (($nodes->{ $in[$t] }{op} // '') eq 'PostfixDeref'
                        && ($t == 0 || $t < $#in))
                    # `undef` IS A LEGAL PLACEHOLDER IN A TARGET LIST.
                    # `my (undef, $b) = @_` discards the first value, and
                    # comp/parser.t uses it as `my (undef, $f, $l) = caller`.
                    # It reaches the wire as an undef Constant, which is not a
                    # slot -- so the walk stopped at it and either refused (a
                    # leading undef) or, worse, took the whole list as VALUES
                    # and emitted nothing at all for a trailing one.
                    #
                    # Only in a list: a lone `undef = $x` is a perl error, and
                    # a single-input Assign has no target list to be part of.
                    || (@in > 2
                        && ($nodes->{ $in[$t] }{op} // '') eq 'Constant'
                        && (($nodes->{ $in[$t] }{fields} // {})->{const_type}
                            // '') eq 'undef'));

            # A SCALAR ASSIGN IS [target, value], whatever kinds they are.
            # `my $n = $AUTOLOAD` stores an EntryDef, which the kind walk
            # above takes for a second target, leaving no value (corpus 204);
            # `pos($s) = 0` targets a Call, which it takes for no target at
            # all (corpus 189). Position decides, as it does for the
            # ArgsSource and PostfixDeref cases above; a list assign is the one
            # stamped List, and only it can have several targets.
            # BEFORE THE ANONYMOUS-CONTAINER REFUSAL: a demoted foreach iterator is
            # bound as `Assign(LexicalAccess x, Subscript(LIST, i))`, and that refusal
            # took the element VALUE for a store into the list.
            # (`my (@l, $x) = ()` is two targets and no value: `targets` says so)
            my $emptied = ( ( $n->{fields} // {} )->{targets} // 0 ) == @in && $t == @in;
            $t = 1 if @in == 2 && !$emptied && ( $n->{stamp} // '' ) ne 'List'
                && ( $t == 0 || $t == 2 );
            # A WHOLE ASSIGN INTO A NAMED AGGREGATE'S CONTAINER (B::SoN, for one a
            # reference or a tie can see): `@e = (...)`, the literal @e was
            # declared with as its one target.
            $t = 1 if @in == 2 && !$t
                && ( $nodes->{ $in[0] }{op} // '' ) =~ /\A(?:ArrayLiteral|HashLiteral)\z/
                && defined( ( $nodes->{ $in[0] }{fields} // {} )->{symbol} );

            # AN ELEMENT STORE NEEDS A NAMED CONTAINER. `my @a = (1,2,3)`
            # leaves NO variable in the graph -- measured, the array exists
            # only as an ArrayLiteral value and `@a` is gone -- so
            # `$a[0] = 7` arrives as
            #
            #     Assign(Subscript(ArrayLiteral, 0), 7)
            #
            # which says "store into element 0 of this literal". There is no
            # Perl for that: `(1,2,3)[0] = 7` is not assignable.
            #
            # REFUSED rather than given a fresh temporary. A temporary would be
            # a DIFFERENT container from the one every other read in the graph
            # names, so the store would land somewhere the reads never look --
            # and "does the read observe the store" is the question this whole
            # tool exists to answer. Same loss as keys/values/each
            # (docs/plans/2026-09-06), from the store side.
            for my $i (0 .. $t-1) {
                my $tgt = $nodes->{ $in[$i] };
                next unless ($tgt->{op} // '') eq 'Subscript';
                my $agg = $nodes->{ ($tgt->{inputs} // [])->[0] // -1 };
                # ONLY THE NAMELESS CASE REFUSES. A pad-bound aggregate now
                # carries the variable it was bound to, so the store has
                # something to assign through; an ANONYMOUS one still does not,
                # and `(1,2,3)[0] = 7` is not assignable.
                # A PINNED ONE IS BOUND: the chain names the allocation with a
                # temporary, and the store goes through it.
                die "GAP: an element store into an anonymous container has no"
                  . " variable to name -- `(1,2,3)[0] = 7` is not"
                  . " assignable\n"
                    if $agg && ($agg->{op} // '') =~ /Literal\z/
                    && !$self->_is_list_of_places($agg)
                    && !defined(($agg->{fields} // {})->{symbol})
                    && !exists $bound{ $agg->{id} };
            }

            # THE PRODUCER COUNTED THE TARGETS. A value that reads a named
            # scalar spells like one, and the walk took it for a target:
            # `my ($a,$b) = ($n, 7)` in a sub came out `($a, $b, $n) = (7)`.
            # An undef value is only a placeholder taken for one, and is
            # given back; a named read is refused -- the targets' later reads
            # spell it by name, after the assign has moved it.
            # A TARGET LIST WITH NO SCALAR -- `@$r = ($b, $a)` -- binds no
            # variable to those reads, so the count stands.
            my $counted = ( $n->{fields} // {} )->{targets};
            my %post_bind;
            if ( defined $counted && $t > $counted ) {
                my $scalar_target = grep {
                    ( $nodes->{$_}{op} // '' ) eq 'LexicalAccess'
                        && ( ( $nodes->{$_}{fields} // {} )->{sigil} // '' ) eq '$'
                } @in[ 0 .. $counted - 1 ];
                # A TARGET IN MEMORY -- a LexicalAccess with a memory input, the
                # slot demoted -- is read back through memory, never as the
                # value node, so the value it takes is safe to spell by name:
                # chalk's FilterComposite `($correct, $rejected) = ($left, $right)`.
                my $in_memory = sub ($i) {
                    my $tg = $nodes->{ $in[$i] // -1 } // {};
                    ( $tg->{op} // '' ) eq 'LexicalAccess'
                        && ( ( $tg->{fields} // {} )->{sigil} // '' ) eq '$'
                        && ( $tg->{inputs} // [] )->@*;
                };
                # A WHOLE ARRAY OR HASH IS NO SCALAR'S VALUE -- `($x, @q) = @q`:
                # no target is read back as it, nor as any value after it.
                my $whole = sub ($i) {
                    my $v = $nodes->{ $in[$i] } // {};
                    ( $v->{op} // '' ) =~ /\A(?:LexicalAccess|EntryDef)\z/
                        && ( ( $v->{fields} // {} )->{sigil} // '' ) =~ /\A[\@%]\z/;
                };
                my ($end) = grep { $whole->($_) } $counted .. $t - 1;
                $end //= $t;
                die "GAP: a list assign's value reads a named scalar, which"
                  . " the target list would take for a target\n"
                    # AN ELEMENT READ IS NO NAMED SCALAR: the walk counts a
                    # Subscript as a target, but the value names no variable.
                    if $scalar_target && grep {
                        ( $nodes->{ $in[$_] }{op} // '' ) =~ /\A(?:LexicalAccess|EntryDef)\z/
                        && !( $_ - $counted < $counted && $in_memory->( $_ - $counted ) )
                    } $counted .. $end - 1;
                # THE TARGET'S LATER READS ARE THE VALUE NODE, spelled again
                # where they are read -- after a store to its container they
                # saw the new element (`9 2 9` for perl's `1 2 9`). So the
                # value is bound to the target's name, which holds it for
                # good only if nothing writes the target again.
                for my $i ($counted .. $end - 1) {
                    my $j = $i - $counted;
                    next if $j >= $counted || $in_memory->($j);
                    my $tg = $nodes->{ $in[$j] } // {};
                    my $tf = $tg->{fields} // {};
                    next unless ( $tg->{op} // '' ) eq 'LexicalAccess'
                        && ( $tf->{sigil} // '' ) eq '$';
                    my $name = '$' . ( $tf->{symbol} // '' );
                    # BOUND ELSEWHERE, it keeps that spelling; bound to this
                    # name by an earlier rendering of this statement, it is
                    # still this statement's value.
                    next if exists $bound{ $in[$i] } && $bound{ $in[$i] } ne $name;
                    my $rewritten = grep {
                        my $w = $_;
                        ( $w->{op} // '' ) eq 'Assign' && $w->{id} != $n->{id}
                            && grep {
                                my $p = $nodes->{$_} // {};
                                ( $p->{op} // '' ) eq 'LexicalAccess'
                                    && '$' . ( ( $p->{fields} // {} )->{symbol} // '' ) eq $name
                                    && ( ( $p->{fields} // {} )->{sigil} // '' ) eq '$'
                            } ( $w->{inputs} // [] )->@*
                    } values %$nodes;
                    die "GAP: a list assign's value is read again as its"
                      . " target $name, which is written later\n" if $rewritten;
                    $post_bind{ $in[$i] } = $name;
                }
                $t = $counted;
            }

            die "GAP: an Assign (id $n->{id}) with no target slots is not yet"
              . " rendered -- its first input is a `"
              . ($nodes->{ $in[0] // -1 }{op} // '?') . "`\n"
                unless $t;

            my @lhs = map { $self->_location($_) } @in[0 .. $t-1];
            # THE VALUES ARE SPELLED, NOT THEIR TARGETS' NAMES: a statement
            # rendered twice found its own post-binding, and emitted
            # `($lv, $val) = ($lv, $val)`.
            my @rhs = do {
                delete local @bound{ keys %post_bind };
                map { $post_bind{$_} ? $self->_expr_uncached($_) : $self->_expr($_) }
                    @in[$t .. $#in];
            };
            $bound{$_} = $post_bind{$_} for keys %post_bind;
            # A FIELD AGGREGATE EMPTIED -- `@a = ()` -- has no values to name.
            return sprintf("%s = ();\n", $lhs[0])
                if !@rhs && @lhs == 1 && $lhs[0] =~ /\A[\@%]\w+\z/
                && ($nodes->{ $in[0] }{op} // '') eq 'FieldAccess';
            die "GAP: an Assign (id $n->{id}) with no values is not yet"
              . " rendered -- its " . scalar(@in) . " inputs all read as"
              . " targets\n"
                unless @rhs || $emptied && @lhs > 1;
            # `my` DECLARES A SLOT; AN ELEMENT STORE WRITES ONE. The producer
            # does not record declaration separately from binding, so a write
            # to a pad slot is taken as its declaration -- but an element
            # target is an existing container's slot, and `my $a[0] = 7` is a
            # syntax error. Only a whole-slot target declares.
            # A PACKAGE VARIABLE IS NEVER DECLARED WITH `my`. An EntryDef
            # spells as `$main::x`, which starts with `$` like a pad slot --
            # so a check on the SPELLING emitted `my ($main::x, $main::y)`,
            # which perl rejects outright: `"my" variable $main::x can't be
            # in a package`. The node kind is what separates them.
            my $all_slots = 1;
            for my $i (0 .. $t-1) {
                $all_slots = 0, last
                    unless ($nodes->{ $in[$i] }{op} // '') eq 'LexicalAccess';
            }
            # A CELL SLOT IS ALREADY DECLARED, at the top, because the subs
            # that close over it are emitted above this chain. A second `my`
            # here would shadow the captured lexical and the closure's writes
            # would stop being visible.
            # AND A DEMOTED SLOT IS DECLARED BY ITS FIRST STORE ONLY: a second
            # `my $x` is a new variable, and a reference to the first -- or a
            # sub sharing it -- would no longer see the writes.
            my $decl = ($all_slots && (grep { /^\$/ } @lhs) == @lhs
                        && !(grep { $cell_slots{$_} } @lhs)
                        # (AN INNER `my` OF THE SAME NAME is numbered by
                        # the producer: `o__2`)
                        && !(grep { $pad_declared{$_} } @lhs))
                ? 'my ' : '';
            # A VALUE THAT READS ITS OWN TARGET is not a declaration's value:
            # `my $u = (($u // "") . "z")` names a $u that does not exist yet.
            # The slot is declared first, then stored: $decl becomes the whole
            # declaration statement, which every form below prefixes. A
            # LexicalAccess's inputs are memory versions, not reads, so the walk
            # stops there.
            if ($decl) {
                my %target = map { $_ => 1 } @in[0 .. $t-1];
                my ( %seen, $reads_target );
                my @queue = @in[$t .. $#in];
                while ( defined( my $id = shift @queue ) ) {
                    next if $seen{$id}++;
                    $reads_target = 1, last if $target{$id};
                    my $m = $nodes->{$id} or next;
                    next if ( $m->{op} // '' ) eq 'LexicalAccess';
                    push @queue, ( $m->{inputs} // [] )->@*;
                }
                $decl = sprintf( "my %s;\n",
                    @lhs > 1 ? '(' . join(', ', @lhs) . ')' : $lhs[0] )
                    if $reads_target;
            }
            $pad_declared{$_} //= 1 for @lhs;
            return sprintf("%s(%s) = (%s);\n",
                $decl, join(', ', @lhs), join(', ', @rhs))
                if @lhs > 1;

            # ONE TARGET STILL TAKES EVERY VALUE when it is list-valued.
            # `@_ = ("a","b")` is a single target over TWO values, and
            # emitting only $rhs[0] dropped the rest -- measured, it produced
            # `@_ = "a"` and printed `a` where perl prints `a b`.
            #
            # Keyed on the target's SPELLING rather than its node kind: `@`
            # and `%` take a list, `$` takes one scalar, and that is true
            # however the container was named. A postfix dereference
            # (`$r->@*`) is an aggregate too, though it opens with `$`. A
            # scalar target keeps the single-value form, so `$x = 1` does not
            # become `$x = (1)`.
            return sprintf("%s%s = (%s);\n",
                $decl, $lhs[0], join(', ', @rhs))
                if $lhs[0] =~ /\A[\@%]|->[\@%]\*\z/;

            # A SCALAR TARGET FROM A LIST SOURCE STILL NEEDS THE PARENS.
            # `my ($a) = @_` binds the FIRST ELEMENT; `my $a = @_` binds the
            # COUNT, and they are different programs. The Assign is a list
            # assign either way -- the graph does not distinguish one target
            # from several -- so the parens that make it one must survive.
            #
            # Measured: `sub U { my ($a) = @_; print $a }` called as U("z")
            # printed `1` instead of `z`.
            #
            # Only when the source is list-valued. `my $x = 1` must not become
            # `my ($x) = (1)`: harmless here, but it would turn a scalar
            # assignment's VALUE from the right-hand side into a count
            # wherever the source is an aggregate.
            my $src = $nodes->{ $in[$t] // -1 };
            # A LIST ASSIGN FROM A CALL is one whatever the call is stamped:
            # `($r) = k($x)` with k returning `\$_[0]` (ScalarRef) took the
            # count of its list.
            return sprintf("%s(%s) = (%s);\n", $decl, $lhs[0], $rhs[0])
                if @rhs == 1 && $src
                && (($src->{op} // '') eq 'ArgsSource'
                    || ($src->{stamp} // '') =~ /\A(?:List|Array)\z/
                    # SO IS ONE FROM A MATCH: `my ($x) = $s =~ /z/` is its
                    # captures, or nothing; `my $x = ...` is its truth.
                    || (defined(($n->{fields} // {})->{targets})
                        && ($src->{op} // '') =~ /\A(?:Call|RegexMatch|Match)\z/));

            # A WRITE-BACK THAT STORES ONLY A CHANGED VALUE (if_changed): an
            # unchanged one may sit in a read-only element perl never wrote.
            return sprintf("%s = %s if (defined(%s) xor defined(%s))"
                         . " || (defined(%s) && %s ne %s);\n",
                           $lhs[0], $rhs[0], $lhs[0], $rhs[0], $lhs[0],
                           $lhs[0], $rhs[0])
                if ($n->{fields} // {})->{if_changed} && !length $decl;
            # A `local` ELEMENT STORE is spelled `local`: perl restores it at
            # the block's exit, by any way out, which the ElemRestore records.
            # ITS BLOCK OPENS HERE when the graph restores it (a block that
            # leaves by return has no restore, and needs none): a bare block
            # does not survive into the graph, so the ElemRestore says where
            # its end was.
            if (($n->{fields} // {})->{local}) {
                my ($tc, $tk) = ($nodes->{ $in[0] }{inputs} // [])->@*;
                die "GAP: a `local` under a condition is not yet rendered\n" if grep {
                    my $of = $nodes->{ $_->{inputs}[0] // -1 } // {};
                    ( $_->{op} // '' ) eq 'ElemRestore' && ( $of->{op} // '' ) eq 'Phi' && grep { $_ == ( $tc // -2 ) } $of->{inputs}->@*
                } $self->_nodes_in_order;
                my $restored = grep {
                    ( $_->{op} // '' ) eq 'ElemRestore'
                        && !( $_->{fields} // {} )->{at_return}
                        && ( $_->{inputs}[0] // -1 ) == ( $tc // -2 )
                        && ( $_->{inputs}[1] // -1 ) == ( $tk // -2 )
                } $self->_nodes_in_order;
                return sprintf("%slocal %s = %s;\n",
                    ( $restored ? "{\n" : '' ), $lhs[0], $rhs[0]);
            }
            return sprintf("%s%s = %s;\n", $decl, $lhs[0], $rhs[0]);
        }

        # A VOID CALL IS AN EFFECT: dropping it loses whatever the sub did.
        return sprintf("%s;\n", $self->_call_expr($n)) if $op eq 'Call';

        # THE PROGRAM BODY'S Return CARRIES NOTHING OBSERVABLE -- it is the
        # implicit fall-off-the-end. A SUB's Return is a real `return` and
        # carries its value.
        if ($op eq 'Return') {
            my @in = ($n->{inputs} // [])->@*;
            return '' unless @in;
            my $v = $nodes->{ $in[0] };

            # A VALUE READ FROM A `local` AGGREGATE is spelled here, after the
            # restore put the old one back: by name it would read that one
            # (`sub g { local @a = (5); "@a" }` returned the outer @a). Bound
            # reads (a stale temporary) are already made; any other refused.
            if ( my %restored = map { $self->_slot_name( $nodes->{ $_->{inputs}[0] } ) => 1 }
                     grep { ( $_->{op} // '' ) eq 'EntryWrite' && ( $_->{fields} // {} )->{binds}
                            && ( ( $nodes->{ $_->{inputs}[1] } // {} )->{op} // '' ) eq 'Ref'
                            && ( ( ( $nodes->{ $_->{inputs}[0] } // {} )->{fields} // {} )->{sigil} // '' ) =~ /\A[\@%]\z/ }
                     $self->_nodes_in_order ) {
                my ( @q, %seen ) = ( $in[0] );
                while ( defined( my $id = shift @q ) ) {
                    next if $seen{$id}++ || exists $bound{$id};
                    my $c = $nodes->{$id} or next;
                    my $name = ( $c->{op} // '' ) =~ /\A(?:Array|Hash)Literal\z/ ? $self->_agg_name($c)
                             : ( $c->{op} // '' ) eq 'EntryDef' ? $self->_slot_name($c) : undef;
                    die "GAP: a value read from a local aggregate, returned past its restore\n"
                        if defined $name && $restored{$name};
                    push @q, grep { !$self->_is_memory($_) } ( $c->{inputs} // [] )->@*;
                }
            }

            # The undef Constant every program body ends with is not a value
            # the source returned. A sub's implicit undef is the source's
            # unless the producer says it supplied it (`valueless`): `sub {
            # $c++; undef }` returns undef, not $c.
            # (A SUB THAT RETURNS NOTHING -- `sub { $x++; () }` -- says so:
            # fallen off its end it returned its last statement's value)
            return "return;\n" if ( $n->{fields} // {} )->{implicit} && ( $n->{fields} // {} )->{valueless} && defined $current_sub;
            return '' if $v && $v->{op} eq 'Constant'
                      && (($v->{fields} // {})->{const_type} // '') eq 'undef'
                      && !(($n->{fields} // {})->{implicit}
                           && !($n->{fields} // {})->{valueless}
                           && defined $current_sub);

            # A RETURN BEHIND A die IS NEVER REACHED, and its value is
            # whatever the stack held: `die(...); $ir;` after a signature
            # parameter (chalk's Chalk::Target::generate).
            return '' if defined $n->{control_in}
                      && (($nodes->{ $n->{control_in} } // {})->{op} // '') eq 'Unwind';

            # AN EFFECT IS NOT RE-RUN TO RETURN IT. A sub whose last statement
            # is a `print` returns print's value (1), and the Return names that
            # same node -- so emitting `return <expr>` ran the print A SECOND
            # TIME. Measured: `sub shout { print "loud\n" }` printed "loud"
            # twice. An effect already placed in the chain is returned by
            # falling off the end, exactly as perl does.
            # UNLESS IT IS BOUND: falling off the end returns the LAST
            # statement, which is this effect only when nothing follows it.
            # `my $i = $c++; return $i` binds the field's old value and then
            # stores -- fallen off, the method returned the store's value.
            # Bound, the temporary is the value and naming it re-runs nothing.
            # A CALL IN THE CALLER'S CONTEXT is spelled here, where it runs in
            # whatever context the caller gives -- see %inline_return.
            return sprintf("return %s;\n", $self->_expr($in[0]))
                if $v && $inline_return{ $v->{id} };
            return '' if $v && defined $v->{control_in}
                      && !exists $bound{ $v->{id} };

            # A SUB THAT FELL OFF ITS END ends on its value, bare -- the
            # producer marks the Return `implicit` -- and one that said
            # `return` keeps the word.
            # A MERGED LIST EXIT CARRIES ITS SCALAR READING as inputs[1], and
            # the caller's context picks: the list variable to a list caller,
            # the reading -- the last element, a count, undef -- to a scalar
            # one, as perl's own `return LIST` would give.
            if (@in > 1 && $v && ($v->{op} // '') eq 'Phi'
                && $self->_expr($in[0]) =~ /\A\@/) {
                return sprintf("return(wantarray ? %s : %s);\n",
                               $self->_expr($in[0]), $self->_expr($in[1]));
            }
            return sprintf("%s;\n", $self->_expr($in[0]))
                if ($n->{fields} // {})->{implicit};
            return sprintf("return %s;\n", $self->_expr($in[0]));
        }

        # WHERE THE STATEMENTS CHANGE PACKAGE: a sentinel line the program
        # body is split at afterwards (_place_package_regions), since a
        # region becomes a block that encloses the statements after it.
        if ($op eq 'PackageMark') {
            return sprintf("%s%s%s\n", $PKG_SENTINEL,
                           ($n->{fields} // {})->{package} // 'main', $PKG_SENTINEL);
        }

        # A PINNED PURE VALUE NOTHING READS has no effect to keep: a foreach
        # iterator aliased by reference whose body never reads it leaves its
        # reference and the element's existence unread. A loop or region that
        # follows it holds it as its control input, which is not a read.
        # A REFERENCE TO AN ELEMENT taken where it stands (it reads memory)
        # makes the element if it is not there -- `\$h{x};` does, in perl --
        # so it is kept, a statement of its own.
        my $takes_element = $op eq 'Ref' && ( $n->{inputs} // [] )->@* == 2;
        return sprintf("%s;\n", $self->_expr($n->{id}))
            if $takes_element && !exists $bound{ $n->{id} } && !$self->_read_as_value_not_control($n->{id});
        return '' if $op =~ /\A(?:TernaryExpr|Exists|Ref|PostfixDeref)\z/
            && !exists $bound{ $n->{id} }
            && !grep { $_->{op} !~ /\A(?:Loop|Region)\z/ } $self->_consumers_of($n->{id});
        # A READ PINNED WHERE IT STANDS (it may die) that nothing reads as a
        # value: what follows takes it as its control or its memory only.
        # shortcut: its die is not spelled -- a read nothing uses is dropped,
        # as an unpinned one always was here.
        return '' if $op =~ /\A(?:Subscript|Exists|PostfixDeref|Count|Ref)\z/
            && !exists $bound{ $n->{id} } && !$self->_read_as_value_not_control($n->{id});
        # (a handle's lookup is perl's own, in the op it is spelled in)
        return '' if $op eq 'PostfixDeref' && ( $n->{fields}{sigil} // '' ) eq '*';

        die "GAP: no rule for control node `$op`\n";
    }

    # THE PROLOGUE IN DEPENDENCY ORDER. Its entries -- named aggregates and
    # floating pad bindings -- carry no control edge, so nothing in the chain
    # orders them; but each reads names the others declare. Emitted aggregates
    # first, `my @c = (1 .. $n)` came above the `my ($n) = @_` that declares
    # $n. An entry goes after every entry that declares a name it reads; ties
    # keep the incoming order, and a cycle leaves the rest in it.
    method _prologue_order (@entries) {
        my (@decl, @reads);
        for my $e (@entries) {
            my $n = $e->[0];
            my %d;
            if (($n->{op} // '') =~ /Literal\z/) {
                $d{ $self->_slot_key($n) } = 1;
            }
            else {
                for my $i (($n->{inputs} // [])->@*) {
                    my $t = $nodes->{ $i // -1 } or next;
                    last unless ($t->{op} // '') eq 'LexicalAccess';
                    $d{ $self->_slot_key($t) } = 1;
                }
            }
            my (%r, %seen);
            my @todo = ($n->{inputs} // [])->@*;
            while (defined(my $id = shift @todo)) {
                next if $seen{$id}++;
                my $m = $nodes->{$id} or next;
                my $op = $m->{op} // '';
                $r{ $self->_slot_key($m) } = 1
                    if $op eq 'LexicalAccess'
                    || ($op =~ /Literal\z/ && defined(($m->{fields} // {})->{symbol}));
                push @todo, ($m->{inputs} // [])->@* unless $op =~ /Literal\z/ && $m != $n;
            }
            delete @r{ keys %d };
            push @decl, \%d; push @reads, \%r;
        }
        my (@out, %done);
        while (@out < @entries) {
            my $pick;
            for my $i (0 .. $#entries) {
                next if $done{$i};
                my $blocked = grep {
                    my $j = $_;
                    !$done{$j} && $j != $i
                        && grep { $decl[$j]{$_} } keys $reads[$i]->%*
                } 0 .. $#entries;
                next if $blocked;
                $pick = $i; last;
            }
            # A cycle: take the next in the incoming order.
            $pick //= (grep { !$done{$_} } 0 .. $#entries)[0];
            $done{$pick} = 1;
            push @out, $entries[$pick];
        }
        return @out;
    }

    method _slot_key ($n) {
        my $f = $n->{fields} // {};
        return join ':', $f->{sigil} // '', $f->{package} // '', $f->{symbol} // '';
    }

    # A package variable's Perl spelling, from the fields the wire carries.
    # THE LVALUE A DESTRUCTIVE s/// MODIFIES, or undef when nothing names one.
    #
    # A destructive s/// needs a variable, and the producer hands the node a
    # VALUE -- either the Constant the variable was initialised from, or the
    # previous RegexSubst in a chain. Two steps recover the name:
    #
    #   1. Walk the subject back through any RegexSubst chain to its ROOT.
    #      Each link substituted into the same storage; only the first names a
    #      value that some EntryWrite bound.
    #   2. Find the EntryWrite whose written value IS that root, and take its
    #      slot. `$w = "aXbY"` emits EntryWrite(EntryDef $w, Constant "aXbY"),
    #      so the Constant identifies the variable unambiguously.
    #
    # A subject that already IS an EntryDef or LexicalAccess is its own lvalue and
    # needs no lookup -- that is the `sub mangle { $main::g =~ s/a/b/g }` shape,
    # where the producer never forwarded the binding.
    #
    # AMBIGUITY REFUSES. Two variables initialised from the same literal
    # hash-cons to one Constant, so a single value can be named by several
    # EntryWrites. Picking one would substitute into a variable the source did
    # not name, which is exactly the miscompile the old refusal existed to
    # prevent -- so more than one match is still a GAP.

    # _counted_subst($id) -- is this RegexSubst read by a RegexSubstCount?
    # Two consumers over one substitution is the double-evaluation hazard: the
    # store wants the string, the count wants the number, and rendering each
    # separately runs the s/// twice.
    method _counted_subst ($id) {
        for my $n ($self->_nodes_in_order) {
            next unless ($n->{op} // '') eq 'RegexSubstCount';
            my $in = ($n->{inputs} // [])->[0];
            return 1 if defined $in && $in == $id;
        }
        return 0;
    }

    # _counted_lexical_subst($n) -- the one-run emission for a destructive
    # s/// or tr/// on a LEXICAL, or undef when this is not that shape.
    #
    # Returns the whole statement rather than a spelling, because the binding
    # it emits is the count temporary while the SUBJECT stays the variable --
    # two different names for what the generic path would give one.
    #
    # BOTH OPERATORS, ONE PLACE. s/// and tr/// have the identical defect and
    # the identical fix: two consumers (the mutated subject and the count) over
    # one mutating node, each rendering it independently, so the emitted program
    # runs it twice and the second sees the already-changed string. Splitting
    # this into two helpers is how the project's recurring "one operator, N
    # declaration sites" drift starts.
    method _counted_lexical_subst ($n) {
        my $op = $n->{op} // '';
        return undef unless $op eq 'RegexSubst' || $op eq 'Transliterate';

        # COUNTED OR NOT, THE MUTATION MUST HAPPEN. An uncounted destructive
        # s/// (`$s =~ s/a/z/;` with nothing reading the count) is bound here
        # too, and the generic path renders a bound value with `/r` -- which
        # substitutes into a COPY and leaves the variable alone. Measured on
        # `my $s = "abc"; $s =~ s/a/z/; print "$s"`:
        #
        #     perl   zbc
        #     /r     abc   -- the substitution happened to nothing
        #
        # so the count is what decides whether a TEMPORARY is needed, not
        # whether the destructive form is. Requiring a count here regressed five
        # corpus cases from correct to silently wrong.
        my $counted = $op eq 'RegexSubst'
            ? $self->_counted_subst( $n->{id} )
            : $self->_counted_trans( $n->{id} );

        # ONLY WHEN THE SUBJECT IS ITSELF AN LVALUE. A value subject is the
        # package-scalar path's business (it recovers the name through the
        # EntryWrite) and rendering a destructive form over one does not
        # compile.
        my $subj = $nodes->{ ( $n->{inputs} // [] )->[0] // -1 };

        # A COUNTED tr/// OVER A VALUE runs once, on a temporary copy of
        # that value: the copy is the transliterated string, the expression
        # is the count. Measured on `my $n = ((my $c = $s) =~ tr/a/z/)`,
        # whose subject is the copied value: rendering the count separately
        # emitted `("abca" =~ tr[a][z])`, which does not compile -- and over
        # `$a[0]` it re-ran after the store and counted 0.
        #
        # BOTH TEMPORARIES ARE DECLARED AT THE TOP, through %hoisted. The tr///
        # can sit in a short-circuit arm while the count is read outside it:
        # `my $n = $k && ($x =~ tr/a/b/)` declared `my $substN` inside the
        # arm, and the `&&` after it named an undeclared variable.
        #
        # A COUNTED s/// OVER AN ELEMENT is the same shape: a map's topic
        # aliases the element, the substitution stores back into it, and the
        # map collects the count. Rendered apart, the count re-ran the s/// on
        # the stored string -- `map { s/\d/X/g } @a` collected "" for perl's 1.
        if ( $counted && $subj
            && ( $op eq 'Transliterate'
                 || ( $op eq 'RegexSubst' && ( $subj->{op} // '' ) eq 'Subscript' ) )
            && ( $subj->{op} // '' ) ne 'LexicalAccess' ) {
            my $f = $n->{fields} // {};
            ( my $flags = $f->{flags} // '' ) =~ s/r//g;
            my $tmp = sprintf( '$tr%d', $n->{id} );
            my $var = sprintf( '$subst%d', $n->{id} );
            $bound{ $n->{id} }           = $tmp;
            $subst_count_var{ $n->{id} } = $var;
            $hoisted{$_} //= $_ for $var, $tmp;
            if ( $op eq 'RegexSubst' ) {
                my ( $pat, $rep ) = $self->_subst_operands($n);
                return sprintf( "%s = ((%s = %s) =~ s{%s}{%s}%s);\n",
                    $var, $tmp, $self->_expr( $n->{inputs}[0] ),
                    $pat, $rep, _with_charset($flags) );
            }
            return sprintf( "%s = ((%s = %s) =~ tr[%s][%s]%s);\n",
                $var, $tmp, $self->_expr( $n->{inputs}[0] ),
                $f->{from} // '', $f->{to} // '', $flags );
        }
        return undef unless $subj && ( $subj->{op} // '' ) eq 'LexicalAccess';

        my $lv = $self->_subst_lvalue($n);
        return undef unless defined $lv;

        my $f = $n->{fields} // {};
        ( my $flags = $f->{flags} // '' ) =~ s/r//g;
        # A charset for the pattern only: tr/// has none, and its `d` DELETES.
        $flags = _with_charset($flags) if $op eq 'RegexSubst';
        my $var  = sprintf( '$subst%d', $n->{id} );
        my $text = $op eq 'RegexSubst'
            ? do {
                my ( $pat, $rep ) = $self->_subst_operands($n);
                sprintf( '(%s =~ s{%s}{%s}%s)', $lv, $pat, $rep, $flags );
            }
            : sprintf( '(%s =~ tr[%s][%s]%s)',
                $lv, $f->{from} // '', $f->{to} // '', $flags );

        # The SUBJECT reads as the variable from here on; the COUNT, when there
        # is one, reads the temporary. Both are recorded so neither consumer
        # re-renders it.
        $bound{ $n->{id} } = $lv;
        return "$text;\n" unless $counted;

        $subst_count_var{ $n->{id} } = $var;
        return sprintf( "my %s = %s;\n", $var, $text );
    }

    # _counted_trans($id) -- is this Transliterate read by a TransliterateCount?
    # The tr/// half of _counted_subst, and the same hazard: two consumers over
    # one mutation.
    method _counted_trans ($id) {
        for my $n ( $self->_nodes_in_order ) {
            next unless ( $n->{op} // '' ) eq 'TransliterateCount';
            my $in = ( $n->{inputs} // [] )->[0];
            return 1 if defined $in && $in == $id;
        }
        return 0;
    }

    method _subst_lvalue ($sub) {
        my $root = $nodes->{ ($sub->{inputs} // [])->[0] // -1 };
        return undef unless $root;

        my %seen;
        while (($root->{op} // '') eq 'RegexSubst') {
            last if $seen{ $root->{id} // '' }++;
            my $next = $nodes->{ ($root->{inputs} // [])->[0] // -1 };
            last unless $next;
            $root = $next;
        }

        return $self->_slot_name($root) if ($root->{op} // '') eq 'EntryDef';
        return $self->_location($root->{id})
            if ($root->{op} // '') eq 'LexicalAccess';

        # AN ELEMENT IS AN LVALUE TOO. `for my $s (@w) { $s =~ s/a/b/g }`
        # aliases the iterator to the array element, so the subject arrives as
        # `Subscript(@w, $i)` -- and `$w[$i] =~ s///` is perfectly assignable.
        # Refusing it here sent a renderable shape to the GAP.
        return $self->_expr($root->{id})
            if ($root->{op} // '') eq 'Subscript';

        my @slot;
        for my $n ($self->_nodes_in_order) {
            next unless ($n->{op} // '') eq 'EntryWrite';
            my @in = ($n->{inputs} // [])->@*;
            next unless @in >= 2 && defined $in[1] && $in[1] == ($root->{id} // -1);
            push @slot, $nodes->{ $in[0] };
        }
        return undef unless @slot == 1;
        return undef unless ($slot[0]{op} // '') eq 'EntryDef';
        return $self->_slot_name($slot[0]);
    }

    method _slot_name ($n) {
        # A FIELD READ's slot is the field, spelled by its name.
        return $self->_expr_uncached($n->{id}) if $n->{op} eq 'FieldAccess';
        die "GAP: expected an EntryDef, got `$n->{op}`\n"
            unless $n->{op} eq 'EntryDef';
        my $f = $n->{fields} // {};
        my $sigil = $f->{sigil} // '$';
        my $stash = $f->{package} // 'main';
        my $name  = $f->{symbol};
        die "GAP: an EntryDef with no var_name is not yet rendered\n"
            unless defined $name;

        # A PUNCTUATION VARIABLE IS STORED AS ITS CONTROL CHARACTER. `$^O` is
        # literally ${"\x0f"} in the symbol table, and emitting that raw byte
        # gives perl "Unrecognized character \x0F" -- measured on base/num.t,
        # which reads $^O to skip OS-specific cases. The caret form is the
        # spelling that parses, and it is the same variable.
        #
        # These live in main:: only, and a package qualifier on one is a syntax
        # error, so they are emitted bare.
        # BRACED WHEN THE NAME IS MORE THAN THE CARET LETTER. `$^XY` does not
        # parse -- perl reads `$^X` and then a bareword `Y` -- so a
        # multi-character caret name needs `${^XY}`. base/lex.t reaches this
        # through `${^TEST}`; the single-letter `$^O` that this branch was
        # written for takes no braces and keeps its old spelling.
        #
        # Shared with the aggregate path via _spell_name, which had to solve
        # exactly this for `%{^TEST}`.
        if ($name =~ /\A[\x00-\x1f]/) {
            return $sigil . $self->_spell_name($name);
        }

        # `$_`, `$0`, `$1` and friends are also main-only and take no
        # qualifier: `$main::_` is legal but `$main::1` is not.
        # A NAME NO IDENTIFIER CAN SPELL -- `@{"_<file"}`, the debugger's
        # per-file line arrays (comp/line_debug.t) -- is reachable only
        # symbolically, and the target bundle's strict refs forbids that. A
        # reference taken with refs relaxed for that one expression is the
        # same variable, as an lvalue too. Punctuation and digit variables
        # (`$/`, `$1`) are spelled raw; strict exempts them.
        # A stash name (`main::`) is word characters and `::`, spelled raw.
        # `+do`: a bare `${ do {` reads as the element `$do{...}`.
        if ($name =~ /[^\w:]/ && $name !~ /\A(?:\d+|[^\w\s])\z/) {
            ( my $q = "${stash}::$name" ) =~ s/(["\\\$\@])/\\$1/g;
            return sprintf(q|%s{ +do { no strict 'refs'; \\%s{"%s"} } }|,
                $sigil, $sigil, $q);
        }
        return sprintf('%s%s', $sigil, $name)
            if $name !~ /\A[A-Za-z_]\w*\z/;
        # perl's forced-main names, bare: see _spell_name.
        return sprintf('%s%s', $sigil, $name)
            if $stash eq 'main' && $FORCED_MAIN{$name};

        return sprintf('%s%s::%s', $sigil, $stash, $name);
    }

    # _expr($id) -- a value node as a Perl expression.
    # Render a node as an expression, IGNORING its binding. Used exactly once
    # per bound effect -- at the chain position where the binding is made --
    # because `_expr` there would return the variable being defined.
    method _expr_uncached ($id) {
        my $save = delete $bound{$id};
        my $text = eval { $self->_expr($id) };
        my $err  = $@;
        $bound{$id} = $save if defined $save;
        die $err if $err;
        return $text;
    }

    # Delimiters for a match whose pattern is emitted raw. Braces while the
    # pattern's own braces balance -- the common case, and what every existing
    # emission uses -- else the first of a fixed list the pattern does not
    # contain. `m{b(?{ $k = length("}}}") })}` closes at the first unbalanced
    # `}`, and perl then reads the rest as code (corpus 098).
    sub _match_delimiters ($pat) {
        my $depth = 0;
        my $balanced = 1;
        while ($pat =~ /(\\.|[{}])/gs) {
            next if length($1) == 2;                  # an escaped character
            $depth += $1 eq '{' ? 1 : -1;
            if ($depth < 0) { $balanced = 0; last }
        }
        return ('{', '}') if $balanced && $depth == 0;
        for my $d ('!', '|', '~', '%', '#', ',', ';') {
            return ($d, $d) if index($pat, $d) < 0;
        }
        die "GAP: a pattern that contains every available delimiter is not"
          . " yet rendered\n";
    }

    # A NODE IN A LOCATION POSITION -- a store target, a referent, the string
    # a substr rewrites -- spelled as the variable, never as a binding. A
    # demoted lexical's read and its location hash-cons into ONE LexicalAccess
    # when they share a memory version, so the stale-read temporary a read
    # needs would otherwise become the thing assigned or referenced:
    # `\($stale8)` in place of `\$x`.
    method _location ($id) {
        my $n = $nodes->{$id};
        # A TERNARY'S LOCATION IS ITS ARMS': `\($c ? $v : 0)` refers to $v.
        if ( $n && ( $n->{op} // '' ) eq 'TernaryExpr' && ( $n->{inputs} // [] )->@* == 3 ) {
            my @in = $n->{inputs}->@*;
            return sprintf( '(%s ? %s : %s)', $self->_expr( $in[0] ),
                $self->_location( $in[1] ), $self->_location( $in[2] ) );
        }
        # AND A LIST ARM'S, ITS ITEMS': `\($c ? ($s, $t) : ())`.
        if ( $n && ( $n->{op} // '' ) eq 'ArrayLiteral'
             && !defined( ( $n->{fields} // {} )->{symbol} )
             && ( $n->{stamp} // '' ) !~ /Ref\z/ ) {
            return '(' . join( ', ', map { $self->_location($_) }
                                     ( $n->{inputs} // [] )->@* ) . ')';
        }
        # AN ELEMENT OF A WRITTEN LIST THAT HOLDS VARIABLES (`for ($x) {
        # s/5/6/ }`) is the variable: through a reference to each item.
        my $list = $n && ( $n->{op} // '' ) eq 'Subscript' && !exists $bound{$id} ? $nodes->{ $n->{inputs}[0] } // {} : {};
        return sprintf( '${ (map { \\$_ } %s)[%s] }', join( ', ', map { $self->_location($_) } $list->{inputs}->@* ), $self->_expr( $n->{inputs}[1] ) )
            if $self->_is_list_of_places($list);
        # (a package scalar's stale copy too, but not a `local`'s saved value)
        return $n && ( ( $n->{op} // '' ) eq 'LexicalAccess'
                || ( $n->{op} // '' ) eq 'EntryDef' && ( $bound{$id} // '' ) =~ /stale\d+\z/ )
            ? $self->_expr_uncached($id)
            : $self->_expr($id);
    }

    # _is_list_of_places($node) -> true for a list written out, no variable of
    # its own, of which an item is a scalar variable's place
    method _is_list_of_places ($n) {
        return ( $n->{op} // '' ) eq 'ArrayLiteral' && !defined( ( $n->{fields} // {} )->{symbol} ) && !exists $bound{ $n->{id} }
            && !!grep { ( ( $nodes->{$_} // {} )->{fields} // {} )->{place} } ( $n->{inputs} // [] )->@*;
    }

    method _expr ($id) {
        # A BOUND EFFECT IS READ, NOT RE-RUN. It already happened at its place
        # in the chain, and the variable holds what it produced.
        # (a list of references to an alias list's scalars: read through them)
        return "(map { \$_->\$* } \@$alias_refs{$id})" if exists $bound{$id} && ( $alias_refs{$id} // '' ) =~ /\A(?:stale|eff)/;
        return $bound{$id} if exists $bound{$id};
        return $rendered{$id} if exists $rendered{$id};
        my $n = $nodes->{$id} or die "GAP: dangling input $id\n";
        my $op = $n->{op};
        my @in = ($n->{inputs} // [])->@*;
        # (the memory a node reads is no operand: the wire names it, and a
        # call's is left to _call_expr)
        my $mem = $op eq 'Call' ? undef : $self->_mem_input($n);
        pop @in if defined $mem;

        my $text;
        if ($op eq 'Constant') {
            $text = $self->_constant($n);
        }
        elsif ($op eq 'Call') { $text = $self->_call_expr($n) }
        elsif ($op eq 'Print') {
            # A Print reached as a VALUE is one whose result is reused -- print
            # returns 1 on success. Emit it as the expression it is.
            my ($fh, @a) = $self->_print_parts($n);
            $text = $fh eq ''
                ? sprintf("print(join(%s, %s))", $print_sep, join(', ', @a))
                # NO PARENTHESISED FORM WITH A HANDLE. `print(FH LIST)` is a
                # syntax error; the handle-and-list form takes no parens, so
                # the whole thing is wrapped instead.
                : sprintf("(print %sjoin(%s, %s))", $fh, $print_sep, join(', ', @a));
        }
        elsif ($op eq 'RegexMatch') {
            # THE PATTERN AND FLAGS ARE THE PROGRAM. /i changes what matches,
            # /g how many times -- a dropped flag is a different program, not a
            # cosmetic loss, so both ride on the node and both are emitted.
            #
            # The pattern is emitted RAW between delimiters: it is already a
            # regex, and escaping it would turn metacharacters into literals.
            my $f = $n->{fields} // {};
            my $pat = $f->{pattern};
            die "GAP: a RegexMatch with no pattern is not yet rendered\n"
                unless defined $pat;
            die "GAP: a RegexMatch with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            my ($open, $close) = _match_delimiters($pat);
            $text = sprintf('(%s =~ m%s%s%s%s)',
                $self->_expr($in[0]), $open, $pat, $close,
                _with_charset($f->{flags} // ''));
        }
        elsif ($op eq 'Chomp') {
            # chomp AND chop MUTATE, so the value form needs a copy: perl has
            # no `/r` for these. Rendered as a do-block over a temporary so
            # the expression yields the TRIMMED string while leaving the
            # subject expression untouched -- the store back to the variable
            # is the graph's separate business, exactly as it is for s///.
            die "GAP: a Chomp with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            my $kind = ($n->{fields} // {})->{kind} // 'chomp';
            $text = sprintf('do { my $c = %s; %s($c); $c }',
                $self->_expr($in[0]), $kind);
        }
        elsif ($op eq 'ChompValue') {
            # WHAT WAS REMOVED, computed on a copy of the subject before the
            # trim -- the Chomp's own input -- so the trim is not run twice.
            die "GAP: a ChompValue with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            my $kind = ($n->{fields} // {})->{kind} // 'chomp';
            $text = sprintf('do { my $c = %s; %s($c) }',
                $self->_expr($in[0]), $kind);
        }
        elsif ($op eq 'Transliterate') {
            # SAME SHAPE AS RegexSubst, same reason: the graph threads the
            # result to whatever binds it, so this yields a value rather than
            # mutating in place -- which is what `tr///r` means.
            #
            # DELIMITED WITH BRACKETS so the sets need no escaping: they are
            # the source spelling, and a `/` inside one would close a
            # slash-delimited form.
            my $f = $n->{fields} // {};
            ( my $flags = $f->{flags} // '' ) =~ s/r//g;
            $text = sprintf('(%s =~ tr[%s][%s]%sr)',
                $self->_expr($in[0]), $f->{from} // '', $f->{to} // '',
                $flags);
        }
        elsif ($op eq 'TransliterateCount') {
            # THE COUNT IS NOT THE STRING, the same split RegexSubstCount
            # makes for s///. The destructive form is what returns a count, so
            # this renders WITHOUT /r -- and it needs an lvalue, which the
            # Transliterate's own subject supplies.
            die "GAP: a TransliterateCount with " . scalar(@in) . " inputs is"
              . " not yet rendered\n" unless @in == 1;
            my $tr = $nodes->{ $in[0] };
            die "GAP: a TransliterateCount over `" . ($tr->{op} // '?')
              . "` is not yet rendered\n"
                unless $tr && $tr->{op} eq 'Transliterate';

            # THE DESTRUCTIVE tr/// MAY ALREADY HAVE RUN. When its subject is a
            # lexical, `_counted_lexical_subst` emits it once at its chain
            # position and records the temporary holding the count. Rendering
            # the transliteration again here would run it a second time, and
            # the second run sees the already-transliterated string. Same split
            # RegexSubstCount makes, for the same reason.
            if (exists $subst_count_var{ $tr->{id} }) {
                $text = $subst_count_var{ $tr->{id} };
                return $text;
            }
            my $tf = $tr->{fields} // {};
            ( my $tflags = $tf->{flags} // '' ) =~ s/r//g;
            # AN UNPINNED tr/// OVER A PAD READ writes no slot: it is a copy's
            # (`(my $t = $s) =~ tr///`, $s in memory), counted on a copy.
            my $subj = $nodes->{ ($tr->{inputs} // [])->[0] // -1 } // {};
            $text = sprintf( !defined $tr->{control_in} && ($subj->{op} // '') eq 'LexicalAccess'
                    ? 'do { my $c = %s; $c =~ tr[%s][%s]%s }' : '(%s =~ tr[%s][%s]%s)',
                $self->_expr(($tr->{inputs} // [])->[0]),
                $tf->{from} // '', $tf->{to} // '', $tflags);
        }
        elsif ($op eq 'RegexSubst') {
            # A SUBSTITUTION YIELDS THE MODIFIED STRING here rather than
            # mutating in place -- the producer threads the result to whatever
            # binds it. So it renders as a match-and-replace over a COPY, which
            # is what `s///r` means, and the binding is the caller's job.
            my $f = $n->{fields} // {};
            ( my $flags = $f->{flags} // '' ) =~ s/r//g;
            $flags = _with_charset($flags);
            my ($pat, $rep) = $self->_subst_operands($n);
            $text = sprintf('(%s =~ s{%s}{%s}%sr)',
                $self->_expr($in[0]), $pat, $rep, $flags);
        }
        elsif ($op eq 'RegexSubstCount') {
            # THE COUNT IS NOT THE STRING. A destructive s/// in scalar context
            # yields how many substitutions happened, and the producer splits
            # that into its own node over the RegexSubst. Rendering it as the
            # subst would return the modified string instead of a number.
            die "GAP: a RegexSubstCount with " . scalar(@in) . " inputs is not"
              . " yet rendered\n" unless @in == 1;
            my $sub = $nodes->{ $in[0] };
            die "GAP: a RegexSubstCount over `" . ($sub->{op} // '?')
              . "` is not yet rendered\n"
                unless $sub && $sub->{op} eq 'RegexSubst';

            # ALREADY RUN AT ITS STORE. When the substitution also feeds an
            # EntryWrite, that store emitted the destructive form and bound
            # its COUNT -- substituting again here would run the s/// a second
            # time over the already-modified string and count zero.
            #
            # ONLY THAT BINDING HOLDS A COUNT. A RegexSubst inside a loop gets
            # an ordinary `$effN` binding from the generic chain walker, and
            # that one holds the SUBSTITUTED STRING. Reading it here emitted
            # the string where a number belonged -- measured on
            # `for my $s (@w) { my $n = ($s =~ s/a/b/g) }`, which printed
            # "bbb bbb" instead of "3 bbb". So the count binding is tracked
            # separately rather than inferred from the presence of any binding.
            if (exists $subst_count_var{ $sub->{id} }) {
                $text = $subst_count_var{ $sub->{id} };
                return $rendered{$id} = $text;
            }

            my $f = $sub->{fields} // {};
            ( my $flags = $f->{flags} // '' ) =~ s/r//g;
            $flags = _with_charset($flags);

            # A COUNTED s/// MUST MODIFY SOMETHING. The destructive form is
            # what returns a count, and it needs an LVALUE -- but the producer
            # resolved the subject to the value it was bound to, so the graph
            # hands this a Constant. `"aaa" =~ s{a}{b}g` is a compile error
            # ("Can't modify constant item in substitution").
            #
            # THE GRAPH HAS NOT LOST THE TARGET -- an earlier revision of this
            # comment said it had. The producer resolves a package scalar's
            # read to the SSA VALUE it was bound to, so the subject is a
            # Constant or a previous RegexSubst. But the EntryWrite that bound
            # it still names the slot, so the lvalue is recoverable by walking
            # the subst chain to its root and finding what was written there.
            #
            # WITHOUT IT, A CHAIN IS UNSPELLABLE. SSA threads each destructive
            # s/// to the one before, which is the right graph -- the second
            # observes the first. Rendered literally that is
            #
            #     (($w =~ s{X}{}r) =~ s{Y}{})
            #
            # and perl refuses: "Can't modify substitution (s///) in
            # substitution (s///)". A destructive s/// needs an lvalue, and
            # only the variable is one. comp/redef.t is this shape twenty
            # times over.
            my $lv = $self->_subst_lvalue($sub);
            die "GAP: a counted s/// whose subject is a `"
              . (($nodes->{ ($sub->{inputs} // [])->[0] // -1 }{op}) // '?')
              . "` has no lvalue to modify -- the graph names a value, and no"
              . " EntryWrite names the variable it was bound to\n"
                unless defined $lv;

            # Counted, so NOT /r: the destructive form is what returns a count.
            # A COMPUTED PATTERN INTERPOLATES HERE TOO, wrapped the same way
            # and for the same reason. Reading the string field blindly would
            # emit an EMPTY pattern, which matches at every position -- a
            # substitution the source never wrote.
            #
            # SAME RESOLVER AS THE VALUE FORM: one operator, one place that
            # decides which inputs are operands.
            my ($cpat, $crep) = $self->_subst_operands($sub);
            $text = sprintf('(%s =~ s{%s}{%s}%s)',
                $lv, $cpat, $crep, $flags);
        }
        elsif ($op eq 'Subscript') {
            # AN ELEMENT READ, and the MEMORY it observes is its named mem_in.
            # A read threaded to a store sees the stored value; one threaded
            # past it sees the old one. That ordering is the whole question
            # this oracle exists to check.
            die "GAP: a Subscript with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" if @in < 2;
            # A READ HAS ITS MEMORY INPUT; a store's target has none.
            $text = $self->_element($in[0], $self->_expr($in[1]),
                                    ($n->{fields} // {})->{kind}, defined $mem);
        }
        elsif ($op eq 'Count') {
            # scalar(@a) -- the element count, and a memory-dependent read like
            # any other: inputs are [aggregate, memory].
            die "GAP: a Count with no aggregate is not yet rendered\n"
                unless @in;
            return "scalar(\@$alias_refs{ $in[0] })" if $alias_refs{ $in[0] };
            # AN AGGREGATE NEEDS NO DEREFERENCE; a REFERENCE does. The rule
            # was "is it a Literal", which missed every other list-valued node
            # -- measured, `scalar(keys %seen)` after a sort emitted
            # `scalar(@{sort(keys(%seen))})`, dereferencing a LIST, which
            # counts nothing.
            #
            # The stamp answers it, and the sigil answers it for a pad-bound
            # aggregate that arrives unstamped. Same question the element read
            # one path over asks, same two properties.
            my $agg = $nodes->{ $in[0] };
            my $st  = $agg->{stamp} // '';
            my $sg  = ($agg->{fields} // {})->{sigil} // '';
            $st = $sg eq '@' ? 'Array' : $sg eq '%' ? 'Hash' : $st;
            # An unstamped Phi of whole aggregates is one too.
            $st = $self->_phi_aggregate_stamp($agg) || $st
                if ($agg->{op} // '') eq 'Phi' && $st eq 'Unknown';

            # `scalar(LIST)` IS NOT A COUNT. Perl's `scalar` imposes scalar
            # context rather than counting: `scalar(sort keys %h)` is
            # undefined behaviour and returned nothing, where the source meant
            # "how many". An ARRAY in scalar context IS its count, but a list
            # expression has to be counted explicitly.
            #
            # `scalar(() = LIST)` IS NOT THAT IDIOM FOR split. Assigning to an
            # EMPTY list tells split how many fields are wanted -- none -- and
            # it optimises to that, so the count comes back 1 however many
            # fields there are. Measured:
            #
            #     scalar(() = split(/,/,"a,b,c"))          1
            #     scalar(() = split(/,/,"a,b,c", -1))      3
            #     do { my @t = split(/,/,"a,b,c"); scalar(@t) }   3
            #     scalar(() = (1,2,3))                     3   (right, by luck)
            #
            # So the old idiom was right for an ordinary list and silently
            # wrong for split -- and a `while` bound built from it never
            # catches up. Found by a deparsed comp/retainedlines.t that had
            # been spinning at 99% CPU for 28 hours.
            #
            # A NAMED TEMPORARY IS CORRECT FOR ALL OF THEM, because split
            # sizes itself to a real array the way the source's own target
            # does. It costs one copy, which is the price of asking the
            # question at all.
            # AN ANONYMOUS LITERAL IS A LIST, NOT AN ARRAY, however it is
            # stamped. `scalar((1,2,3))` is the COMMA OPERATOR in scalar
            # context -- it yields the LAST ELEMENT, not the count. Measured:
            #
            #     scalar((1,2,3))   3    right by coincidence
            #     scalar((5,2,9))   9    the last element
            #     scalar(@a)        3    the count
            #
            # A `for (LIST)` loop bounded by that ran forever or stopped
            # early, silently -- and the (1,2,3) case looked correct.
            my $named = ($agg->{op} // '') =~ /Literal\z/
                     && defined(($agg->{fields} // {})->{symbol});
            # A FIELD AGGREGATE is named by its spelling (`@a`), stamped or
            # not -- one with no default carries no Array stamp, and fell to
            # the reference branch: `scalar((@a)->@*)`.
            $named ||= ($agg->{op} // '') eq 'FieldAccess'
                    && $self->_expr($in[0]) =~ /\A[\@%]\w+\z/;

            # A LIST-VALUED TERNARY IS A LIST TOO. `scalar(($c ? (7) : ()))`
            # puts the ternary in scalar context, so the chosen arm yields its
            # last element (or undef), not its size. Measured: `() = ($c ? 7
            # : ())` counted 1 in perl and emitted 7; a `%h` arm counted 4
            # and emitted 2. The temporary flattens the arm the way the
            # source's list assignment does.
            my $list_ternary = ($agg->{op} // '') eq 'TernaryExpr'
                            && $st eq 'Array';
            # SO IS A DEREFERENCE OF AN ANONYMOUS LIST, spelled as the list:
            # a map over `0 .. 2` counted `scalar((0, 1, 2))`, which is 2.
            $list_ternary ||= ($agg->{op} // '') eq 'PostfixDeref'
                && $self->_expr($in[0]) =~ /\A\(/
                && do { my $l = $nodes->{ ($agg->{inputs} // [])->[0] // -1 } // {};
                        ($l->{op} // '') eq 'ArrayLiteral'
                            && !defined(($l->{fields} // {})->{symbol}) };

            # AN ANONYMOUS CONSTRUCTOR IS A REFERENCE -- `[1,2,3]`, stamped
            # ArrayRef -- so its count goes through the deref. As a list it
            # was `my @c = [1,2,3]`, one element.
            #
            # THE ARGUMENT COUNT UNDER A SIGNATURE -- a default's presence
            # test. Perl still sets @_ there; reading it is merely
            # experimental, and the warning is the emission's, not the
            # program's. Only the count the producer marks is quieted; the
            # program's own `scalar(@_)` keeps perl's warning.
            my $sig_args = (($n->{fields} // {})->{presence_test} // 0)
                        && $self->_signature_of($current_sub);
            $text = $sig_args
                ? "do { no warnings 'experimental::args_array_with_signatures';"
                  . " scalar(\@_) }"
                : $list_ternary
                ? sprintf('do { my @c%d = %s; scalar(@c%d) }',
                          $id, $self->_expr($in[0]), $id)
                : $named || (($agg->{op} // '') !~ /Literal\z/
                               && ($st eq 'Array' || $st eq 'Hash'))
                ? sprintf('scalar(%s)', $self->_expr($in[0]))
                : $st =~ /\A(Array|Hash)Ref\z/
                ? sprintf('scalar(%s)', $self->_postfix_deref(
                          ($1 eq 'Hash' ? '%' : '@'), $self->_expr($in[0])))
                : $st eq 'List' || ($agg->{op} // '') =~ /Literal\z/
                ? sprintf('do { my @c%d = %s; scalar(@c%d) }',
                          $id, $self->_expr($in[0]), $id)
                : sprintf('scalar(%s)',
                          $self->_postfix_deref('@', $self->_expr($in[0])));
        }
        elsif ($op eq 'Length') {
            die "GAP: a Length with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = sprintf('length(%s)', $self->_expr($in[0]));
        }
        elsif ($op eq 'ArrayLiteral' || $op eq 'HashLiteral') {
            # A NAMED AGGREGATE IS ITS VARIABLE. The node represents the
            # container, and when it was bound to a pad slot the name is the
            # only thing that can WRITE it -- `(1,2,3)[0] = 7` is not
            # assignable, `$a[0] = 7` is.
            #
            # The declaration is emitted separately (see _declare_aggregates),
            # because a Perl variable has to exist before it is indexed and the
            # graph has no node for "declare @a".
            my $vn = $self->_is_inline_aggregate($n) ? undef : $self->_agg_name($n);
            if (defined $vn) { $text = $vn }
            else {
                # ANONYMOUS, AND THE STAMP SAYS WHICH KIND. `[1,2]` is a
                # REFERENCE and `(1,2)` is a list, and the graph distinguishes
                # them -- measured, `my $a=[1,2]` gives ArrayLiteral
                # stamp=ArrayRef while an index list gives stamp=Array.
                #
                # Rendering a ref as a bare list gave `ref((1, 2))`, which
                # perl rejects: "Too many arguments for reference-type
                # operator". The brackets are not decoration; they are what
                # makes it one value.
                my $st = $n->{stamp} // '';
                my $body = join(', ', map { $self->_expr($_) } @in);
                $text = $st eq 'ArrayRef' ? "[$body]"
                      : $st eq 'HashRef'  ? "{$body}"
                      # A list. The consumer (a subscript, a list assign)
                      # decides what it means.
                      :                     "($body)";
            }
        }
        elsif ($op eq 'PostfixDeref') {
            # AN AGGREGATE-WIDE READ THAT OBSERVES STORES. Inputs are
            # [container, memory] and the sigil says which aggregate it is --
            # measured on `push @a, 3; print "@a"`:
            #
            #     10 PostfixDeref in=[4, 7] sigil='@'    4 = ArrayLiteral @a
            #
            # The memory edge is what makes the read see the push; it orders
            # the node and is never an operand.
            #
            # A NAMED container is just its variable: `@a` already means "the
            # elements as they now are". An anonymous one is a REFERENCE, and
            # the postfix deref is how the source spelled it.
            die "GAP: a PostfixDeref with " . scalar(@in) . " inputs is not"
              . " yet rendered\n" unless @in >= 1;
            my $sigil = ($n->{fields} // {})->{sigil} // '@';
            return $self->_expr($in[0]) if $sigil eq '*';
            my $agg   = $nodes->{ $in[0] };
            my $af    = ($agg->{fields} // {});

            # AN AGGREGATE IS NOT A REFERENCE, and the stamp says which -- the
            # same distinction an element read needs. An ANONYMOUS aggregate
            # reaches here too: measured on `@foo[1..2]`, the index list is
            # `PostfixDeref(ArrayLiteral stamp=Array, memory)` with no symbol,
            # and `@{(1, 2)}` is not a dereference of anything -- it emitted an
            # empty slice. The literal IS the list.
            my $st = $agg->{stamp} // '';
            $st = $self->_phi_aggregate_stamp($agg) || $st
                if ($agg->{op} // '') eq 'Phi' && $st eq 'Unknown';
            my $sym = $self->_agg_versioned->{ $agg->{id} // -1 }
                ? substr($self->_agg_name($agg), 1) : $af->{symbol};
            $text = ($agg->{op} // '') =~ /Literal\z/ && defined $af->{symbol}
                  ? sprintf('%s%s', $sigil, $sym)
                  : ($st eq 'Array' || $st eq 'Hash')
                  ? $self->_expr($in[0])
                  : $self->_postfix_deref($sigil, $self->_expr($in[0]));
        }
        elsif ($op eq 'ArgsSource') {
            # THE SUB'S ARGUMENT ARRAY. `my ($x,$y) = @_` binds from it, so it
            # renders as @_ and the emitted sub reads the same arguments.
            $text = '@_';
        }
        elsif ($op eq 'LexicalAccess') {
            # A LEXICAL READ. SSA has no variable names, but the producer
            # keeps the source spelling in parts -- so the name survives the
            # round trip and the emitted program reads the same slot.
            my $f = $n->{fields} // {};
            my $sym = $f->{symbol};
            die "GAP: a LexicalAccess with no symbol is not yet rendered\n"
                unless defined $sym && length $sym;
            $text = ($f->{sigil} // '') . $sym;
        }
        elsif ($op eq 'EntryDef') {
            # A read of the named slot. NOT folded to whatever was last stored:
            # the point of the oracle is that the RUNTIME decides what a read
            # sees, so the emitted program must read.
            $text = $self->_slot_name($n);
        }
        # A BITWISE OP, SPELLED FOR THE TARGET BUNDLE, which turns the
        # `bitwise` feature on: there `&` is always numeric and `&.` always
        # string. So a numeric flavor is `&`, a string flavor `&.` -- and an
        # unflavored op, the DUAL operator of a source without the feature
        # (string on two strings, else numeric, decided at run time), keeps
        # that rule by turning the feature off around itself.
        elsif ($op =~ /\ABit(?:And|Or|Xor)\z/) {
            die "GAP: a $op with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 2;
            my $flavor = ($n->{fields} // {})->{flavor};
            my $sym = $BINOP{$op} . (($flavor // '') eq 'string' ? '.' : '');
            $text = ($n->{fields} // {})->{integer}
                ? sprintf( 'do { use integer; %s %s %s }', $self->_plainly($in[0]), $sym, $self->_plainly($in[1]) )
                : '(' . $self->_expr($in[0]) . " $sym " . $self->_expr($in[1]) . ')';
            $text = "do { no feature 'bitwise'; $text }" unless defined $flavor;
        }
        elsif ($op eq 'Concat'
               and defined(my $interp = $self->_interpolation($n->{id}))) {
            $text = $interp;
        }
        elsif (my $sym = $BINOP{$op}) {
            $text = ( $n->{fields} // {} )->{integer}
                ? sprintf( 'do { use integer; %s %s %s }', $self->_plainly($in[0]), $sym, $self->_plainly($in[1]) )
                : $self->_binop($sym, @in);
        }
        elsif ($op eq 'TernaryExpr') {
            # cond ? then : else -- a VALUE select, distinct from the If
            # diamond, which is control. The producer builds this when both
            # arms yield a value and neither has an effect.
            die "GAP: a TernaryExpr with " . scalar(@in) . " inputs is not"
              . " yet rendered\n" unless @in == 3;
            $text = sprintf('(%s ? %s : %s)',
                $self->_expr($in[0]), $self->_expr($in[1]), $self->_expr($in[2]));
        }
        elsif ($op eq 'Coerce') {
            # A COERCE IS THE PRODUCER'S OWN NOTE, not something the source
            # said. perl converts between string and number implicitly at the
            # point of use, so the conversion is already carried by the
            # operator this feeds -- `$a + $b` numifies whatever it is given.
            # Emitting a cast would be inventing a step the program does not
            # take; passing the operand through renders what the SOURCE means.
            #
            # This is the one place the emitter is allowed to drop a node, and
            # only because the semantics survive: the round-trip proves it. If
            # a Coerce ever means something an operator does not already do,
            # this is where that shows up as a failing diff.
            die "GAP: a Coerce with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = $self->_expr($in[0]);
            # (TO BYTES, `use bytes`: the buffer, which no operator says by itself)
            $text = "do { my \$bytes = $text; utf8::encode(\$bytes) if utf8::is_utf8(\$bytes); \$bytes }"
                if ( ( $n->{fields} // {} )->{to_repr} // '' ) eq 'Bytes';
        }
        # `&&`, `||` AND `//` YIELD AN OPERAND, not a boolean -- `0 || "x"` is
        # "x", not 1. Rendering them as a boolean test would agree on
        # truthiness and disagree on the value, the same class of defect as
        # `==` for `eq`.
        #
        # These are the VALUE forms. When the producer lowers a short-circuit
        # to control flow instead (an If/Region diamond), the diamond emission
        # handles it and no node reaches here -- measured, all four
        # short-circuit effect cases round-trip without these rules.
        elsif ($op eq 'And') { $text = $self->_binop('&&', @in) }
        elsif ($op eq 'Or')  { $text = $self->_binop('||', @in) }
        elsif ($op eq 'DefinedOr') { $text = $self->_binop('//', @in) }
        elsif ($op eq 'Xor') { $text = $self->_binop('xor', @in) }
        elsif ($op eq 'MakeCell') {
            # THE CELL ITSELF, as a value: an AnonSub names it to say what it
            # captures. The declaration is emitted separately (see
            # _emit_cell_declarations), because the cell has to exist before
            # the subs that close over it.
            $text = $self->_cell_var($n);
        }
        elsif ($op eq 'CellParam') {
            # INSIDE A BODY, the captured variable is in scope by closure --
            # perl needs no parameter for it. The index/name identify WHICH
            # cell, and the enclosing AnonSub's `captures` already said.
            #
            # Resolved through the AnonSub that names this body, so a sub
            # capturing two cells reads the right one.
            my $cell = $self->_cell_for_param($n);
            die "GAP: a CellParam whose cell cannot be resolved is not yet"
              . " rendered\n" unless defined $cell;
            $text = $self->_cell_var($cell);
        }
        elsif ($op eq 'CellRead') {
            # READING THE CELL IS READING THE VARIABLE. Its memory input
            # orders the read against writes and is not an operand.
            die "GAP: a CellRead with no cell is not yet rendered\n"
                unless @in;
            $text = $self->_expr($in[0]);
        }
        elsif ($op eq 'AnonSub') {
            # A REFERENCE TO ITS BODY. The body is already its own `methods`
            # entry, emitted as a named sub, so `\&that` is the value --
            # measured, an AnonSub and the Call that invokes it name the SAME
            # body, which is why one mangling has to serve both.
            my $nm = ($n->{fields} // {})->{name};
            die "GAP: an AnonSub with no name is not yet rendered\n"
                unless defined $nm && length $nm;
            # A BODY THE PRODUCER REFUSED is absent from the graph, and a
            # reference to it is a reference to nothing: the emitted program
            # died at the call where perl ran the body.
            die "GAP: a reference to the sub body `$nm`, which is not in the"
              . " graph, cannot be rendered -- the emitted program would die"
              . " calling it\n"
                unless exists $all_methods->{$nm};
            if (exists $closure_var{$nm}) { $text = $closure_var{$nm} }
            else {
            # ITS OWN VARIABLE EACH PASS: the lifted body reads the one of that
            # name, the last pass's (perl's 2 was 3).
            for my $c ( map { $nodes->{$_} // () } @in ) {
                die "GAP: an anonymous sub closing over " . ( $c->{fields}{cell_name} // 'a variable' )
                  . ", a variable of each pass of a loop, is not yet rendered\n"
                    if ( $c->{op} // '' ) eq 'MakeCell' && $c->{fields}{fresh_each_pass};
            }
            # THE BODY IS DEFINED IN main, and a mangled name with no `::`
            # resolves in whatever package the reference is taken in -- inside
            # a `class C { }` block, `\&name` was C::name and the call died.
            my $ident = $self->_sub_ident($nm);
            $ident = "main::$ident" unless $ident =~ /::/;
            $text = sprintf('\\&%s', $ident);
            }
        }
        elsif ($op eq 'Delete') {
            $self->_refuse_delete_local(@in);
            # DELETE YIELDS THE REMOVED VALUE, so it is reached as a value as
            # well as a statement -- and when it is, the removal still has to
            # happen. Same expression either way; only the trailing semicolon
            # differs, which the statement arm adds.
            die "GAP: a Delete with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in >= 2;
            die "GAP: a Delete of a hash slice read as a value is not yet rendered\n"
                if ( ( $n->{fields} // {} )->{kind} // q{} ) eq q{hash_slice};
            $text = sprintf('delete(%s)',
                $self->_element($in[0], $self->_expr($in[1]),
                    ($n->{fields} // {})->{kind}));
        }
        elsif ($op eq 'Exists') {
            # MEMBERSHIP, NOT DEFINEDNESS -- the node's own ABOUTME records
            # the miscompile that created it: `exists $h{u}` is TRUE for a key
            # whose value is undef, and `defined $h{u}` is false. Inputs are
            # [container, key, memory], the memory ordering the question
            # against stores.
            die "GAP: an Exists with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in >= 2;
            $text = $alias_refs{ $in[0] } ? sprintf( 'exists($%s[%s])', $alias_refs{ $in[0] }, $self->_expr( $in[1] ) ) : sprintf('exists(%s)',
                $self->_element($in[0], $self->_expr($in[1]),
                    ($n->{fields} // {})->{kind}));
        }
        elsif ($op eq 'Assign') {
            # AN ASSIGNMENT USED AS A VALUE. Measured on base/lex.t's
            # `my ($p,$f,$l) = caller` reached as an operand:
            #
            #     14 Assign  in=[10,11,12,13]  stamp=List
            #     15 Coerce  in=[14]           Unknown -> Str
            #
            # so the assignment's VALUE is read, not only its effect. A list
            # assign in scalar context is the RHS ELEMENT COUNT -- not the
            # last value and not the number of targets -- and writing it as
            # the assignment lets perl decide that, rather than the emitter
            # guessing a number that would still look plausible.
            #
            # PARENTHESISED, because `my $n = $a = $b, 1` binds the comma
            # before the assignment.
            # A FIELD IS A TARGET TOO: a method ending `%h = ()` returns it.
            my $t = 0;
            $t++ while $t < @in
                && ($nodes->{ $in[$t] }{op} // '')
                     =~ /\A(?:LexicalAccess|EntryDef|Subscript|PostfixDeref|FieldAccess)\z/;
            # AN EMPTY LIST HAS NO VALUE INPUT: `%h = ()` is [target] alone,
            # and its `targets` says the one input is a target.
            my $empty = $t && $t == @in
                && (($n->{fields} // {})->{targets} // 0) == $t;
            die "GAP: an Assign value with no target slots is not yet"
              . " rendered\n" unless $t && ($t < @in || $empty);

            my @lhs = map { $self->_expr($_) } @in[0 .. $t-1];
            my @rhs = $empty ? ('()') : map { $self->_expr($_) } @in[$t .. $#in];

            # THE TARGET LIST KEEPS ITS PARENS. `($a,$b) = LIST` is a list
            # assign and `$a = LIST` is a scalar one -- they yield different
            # values, so the shape of the left side is load-bearing.
            $text = @lhs > 1
                ? sprintf('((%s) = (%s))', join(', ', @lhs), join(', ', @rhs))
                : sprintf('(%s = %s)', $lhs[0], join(', ', @rhs));
        }
        elsif ($op eq 'ListAppend') {
            # THE LOOP-CARRIED LIST OF A map/grep. inputs[0] is the list so
            # far and inputs[1..] are this iteration's contribution --
            # measured on `map { $_ * 2 } (1,2,3)`, `ListAppend(27) in=[7, 26]`
            # where 7 is the accumulator Phi.
            #
            # THE CONTRIBUTION COUNT IS NOT ONE. `map { ($_,$_) }` contributes
            # two per element and `map { () }` contributes none, which is why
            # this node exists rather than the foreach lowering being reused.
            die "GAP: a ListAppend with no accumulator is not yet rendered\n"
                unless @in;
            my $coll = ($n->{fields} // {})->{collector} // '';
            die "GAP: a ListAppend that does not say which collector built it"
              . " is not yet rendered\n" unless length $coll;

            if ($coll eq 'grep') {
                # [acc, ELEMENT, PREDICATE] -- the element is appended IF the
                # predicate holds. Appending both gave `6 [1  2  3 ]` where
                # perl gives `2 [2 3]`: every element kept, plus its predicate.
                die "GAP: a grep ListAppend with " . scalar(@in) . " inputs is"
                  . " not yet rendered\n" unless @in == 3;
                # (THE ELEMENT'S PLACE -- grep returns the element scalars:
                # spelled as a list, each was copied as the pass appended it,
                # and a later store into it was lost)
                my $kept = $nodes->{ $in[1] } // {};
                if ( ( $kept->{fields} // {} )->{place} ) {
                    die "GAP: a grep collecting its elements' places, whose list no loop carries, is not yet rendered --"
                      . " a list copies each element as the pass appends it\n" unless $alias_refs{ $in[0] };
                    return sprintf( '(@%s, (%s) ? \\(%s) : ())', $alias_refs{ $in[0] }, $self->_expr( $in[2] ), $self->_expr( $in[1] ) );
                }
                $text = sprintf('(%s, (%s) ? (%s) : ())',
                    $self->_expr($in[0]), $self->_expr($in[2]),
                    $self->_expr($in[1]));
            }
            else {
                # [acc, CONTRIBUTION...] -- every input after the first is
                # appended, and NONE is `map { () }` rather than an error.
                $text = sprintf('(%s)',
                    join(', ', map { $self->_expr($_) } @in));
            }
        }
        elsif ($op eq 'SubDefined') {
            # `defined &NAME`, asked as it runs (perl answers it there too).
            my $nm = ($n->{fields} // {})->{name};
            die "GAP: a SubDefined with no name is not yet rendered\n" unless defined $nm;
            $text = "defined(&$nm)";
        }
        elsif ($op eq 'EnvRead') {
            # `$ENV{KEY}` -- the key is a compile-time literal on the node,
            # which is why env reads hash-cons: the read is constant per
            # process because env WRITES are not modelled.
            my $k = ($n->{fields} // {})->{key};
            die "GAP: an EnvRead with no key is not yet rendered\n"
                unless defined $k;
            ( my $q = $k ) =~ s/(['\\])/\\$1/g;
            $text = sprintf("\$ENV{'%s'}", $q);
        }
        elsif ($op eq 'Ref') {
            # `\EXPR` -- a unary whose op_str is already the backslash.
            # Parenthesised because `\$x . "y"` takes a reference to the
            # CONCATENATION, a different value.
            # (A REFERENCE TO AN ELEMENT reads the memory where it is taken:
            # spelled where it stands, the element is the one there -- its
            # named mem_in, left out above.)
            die "GAP: a Ref with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;

            # AN AGGREGATE OPERAND MUST NOT BE PARENTHESISED. `\(@a)` is not
            # `\@a`: the parens make it a LIST of references to each element,
            # so it yields the last one in scalar context. Measured:
            #
            #     our @SRC=(1,2,3); *c = \(@SRC);  ->  $c is 3, @c is empty
            #     our @SRC=(1,2,3); *c = \@SRC;    ->  @c is 1 2 3
            #
            # The parens above exist for a real reason -- `\$x . "y"` would
            # take a reference to the CONCATENATION -- but that hazard is a
            # binary operator binding looser than `\`, which a bare aggregate
            # read cannot be. So they are dropped exactly where they change
            # the meaning and kept everywhere else.
            # A GLOB OPERAND NEEDS ITS SIGIL AND NO PARENS. `\*STDOUT` is a
            # GlobRef; `\(STDOUT)` is a reference to the bareword STRING, and
            # the difference is silent -- measured:
            #
            #     sub f { *FH = shift } f(\*STDOUT); print FH "B"   ->  B
            #     sub f { *FH = shift } f(\(STDOUT)); print FH "A"  ->  (nothing)
            #
            # The `glob` Constant renders as a BARE name, which is right where a
            # handle is named (`close FOO`) and matches neither branch below, so
            # it fell to the parenthesised default. Third position this has
            # bitten, after the glob-assignment target and value.
            # A REFERENCE TO EACH ELEMENT is the parenthesised form, and here
            # the parens are the meaning.
            if ( ( $n->{fields} // {} )->{each} ) {
                $text = '\\(' . $self->_location($in[0]) . ')';
                return $text;
            }
            # AN LVALUE REFERENCE is into the variable or element itself. Made
            # again at a second use, its length would be the first's, not what
            # a store through it left.
            if ( defined( ( $n->{fields} // {} )->{lvalue} ) ) {
                my @uses = grep { grep { defined && $_ == $id } ( $_->{inputs} // [] )->@* } $self->_nodes_in_order;
                die "GAP: an LVALUE reference used more than once is not yet rendered\n" if @uses > 1;
                my ( $var, @range ) = $nodes->{ $in[0] }{inputs}->@*;
                $var = $nodes->{$var}{inputs}[0] while $nodes->{$var}{op} eq 'Coerce';
                pop @range if ( ( $nodes->{ $range[-1] }{fields} // {} )->{const_type} // '' ) eq 'undef';
                my $v = $nodes->{$var};
                return $text = sprintf '\\substr(%s)', join ', ',
                    $v->{op} eq 'Subscript' ? $self->_element( $v->{inputs}[0], $self->_expr( $v->{inputs}[1] ), ( $v->{fields} // {} )->{kind} ) : $self->_location($var),
                    map { $self->_expr($_) } @range;
            }

            my $gv = $nodes->{ $in[0] };
            if ( $gv && ( $gv->{op} // '' ) eq 'Constant'
                     && ( ( $gv->{fields} // {} )->{const_type} // '' ) eq 'glob' ) {
                $text = '\\*' . ( $gv->{fields} // {} )->{value};
                return $text;
            }

            # `\$r->@*` IS THE REFERENCE: `->` binds tighter than `\`. In
            # parentheses it would be a list of references to the elements.
            my $inner = $self->_location($in[0]);
            # A NEW SCALAR (anon, perl's autovivification): `\(undef)` is
            # read-only, so each run makes its own.
            return $text = sprintf('\\do { my $v = %s }', $inner) if ( $n->{fields} // {} )->{anon};
            $text = $inner =~ /\A[\@%][\w:]+\z|->[\@%]\*\z/
                ? sprintf('\\%s', $inner)
                : sprintf('\\(%s)', $inner);
        }
        elsif ($op eq 'RefType') {
            # `ref EXPR` -- a unary whose op_str is already `ref`.
            # Parenthesised because `ref $x . "y"` parses as `ref($x . "y")`,
            # a different question.
            # (its second input is the memory it reads: _mem_input)
            die "GAP: a RefType with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1 || @in == 2;
            $text = sprintf('ref(%s)', $self->_expr($in[0]));
        }
        elsif ($op eq 'RegexCapture') {
            # ONE GROUP OF A MATCH. inputs[0] is the match node and the `n`
            # field is the group number -- a rule that ignored `n` would
            # return the same group for $1 and $2.
            #
            # THE MATCH IS NOT RE-RUN HERE. It is already in the chain (a
            # capture is only meaningful after its match), and $1 reads
            # perl's own capture state rather than a value the graph carries.
            my $g = ($n->{fields} // {})->{n};
            die "GAP: a RegexCapture with no group number is not yet"
              . " rendered\n" unless defined $g;
            $text = $g ? sprintf('$%d', $g) : '$&';
        }
        elsif ($op eq 'BacktickExpr') {
            # A SHELL COMMAND, capturing its output. qx{} rather than
            # backticks so the command text needs no backtick escaping.
            die "GAP: a BacktickExpr with " . scalar(@in) . " inputs is not"
              . " yet rendered\n" unless @in == 1;
            $text = sprintf('qx{${\ (%s) }}', $self->_expr($in[0]));
        }
        elsif ($op eq 'Slice') {
            # AN ARRAY SLICE, and its operands are [indices, container] --
            # measured on comp/term.t's `"@foo[0..1]b"`:
            #
            #     Slice(158) in=[157:PostfixDeref, 141:ArrayLiteral @main::foo]
            #
            # the container SECOND, which is the opposite of Subscript's order
            # and exactly what a positional guess gets backwards.
            #
            # THE SIGIL IS `@`, not the container's. `$a[0]` is one element;
            # `@a[0,1]` is a list of them, and the slice is the list form
            # however the container was spelled.
            # A LIST SLICE HAS NO CONTAINER. `(qw(p q r))[1]` slices a flat
            # list of values rather than a named aggregate, so `index_count`
            # says where the inputs split: [indices..., values...]. It is
            # absent (0) for the container form, where every input but the
            # last is an index.
            #
            # Rendered as `(VALUES)[INDICES]`, which is the source spelling
            # and needs no name for anything.
            my $f  = $n->{fields} // {};
            my $ix = $f->{index_count} // 0;
            # A KEY/VALUE SLICE (kind kvhash: R9's re-read of a hash flattened)
            # takes its keys at an earlier memory version than its values,
            # which this rendering does not order: refused, not spelled with
            # the keys read late (a key stored between would be listed).
            die "GAP: a key/value slice (its keys read before its values) is not yet rendered\n"
                if ( $f->{kind} // '' ) eq 'kvhash';
            if ($ix) {
                die "GAP: a list Slice claiming $ix indices has only "
                  . scalar(@in) . " inputs\n" if $ix >= @in;
                my @idx = map { $self->_expr($_) } @in[0 .. $ix - 1];
                my @val = map { $self->_expr($_) } @in[$ix .. $#in];
                $text = sprintf('(%s)[%s]',
                    join(', ', @val), join(', ', @idx));
            }
            else {
                # THE CONTAINER IS LAST and there is exactly one; every input
                # before it is an index. Measured on `@a[0,2]`, which gives
                # Slice(0, 2, ArrayLiteral) -- three inputs, so the old
                # `@in == 2` refusal turned a renderable multi-index slice
                # into a GAP.
                die "GAP: a Slice with no container is not yet rendered\n"
                    unless @in >= 2;
                my $agg = $nodes->{ $in[-1] };
                my $af  = ($agg->{fields} // {});
                # A CONTAINER WITHOUT A SYMBOL may still be spelled as a
                # variable -- a Phi of arrays is declared `@phiN` -- and that
                # variable is the container to slice.
                my $spelled = defined $af->{symbol} ? undef : $self->_expr($agg->{id});
                # A SCALAR HOLDING THE REFERENCE is spelled as the scalar, and
                # slices postfix: `@{$c}[...]` is `$c->@[...]`, not `@c[...]`.
                $spelled = $self->_expr($agg->{id})
                    if ($agg->{op} // '') eq 'LexicalAccess' && ($af->{sigil} // '') eq '$';
                my @idx = map { $self->_expr($_) } @in[0 .. $#in - 1];
                if (defined $spelled && $spelled =~ /\A([\@%])(\w+)\z/) {
                    my ($open, $close) = $1 eq '%' ? ('{', '}') : ('[', ']');
                    $text = sprintf('@%s%s%s%s', $2, $open, join(', ', @idx), $close);
                }
                # A DEREFERENCE SLICES POSTFIX: `$r->@[...]`, `$h->@{...}`.
                elsif (defined $spelled && $spelled =~ /\A(.+)->([\@%])\*\z/s) {
                    my ($open, $close) = $2 eq '%' ? ('{', '}') : ('[', ']');
                    $text = sprintf('%s->@%s%s%s', $1, $open, join(', ', @idx), $close);
                }
                # SO DOES A REFERENCE, which the node says the kind of.
                elsif (defined $spelled && defined $f->{kind} && $spelled =~ /\A\$/) {
                    my ($open, $close) = $f->{kind} eq 'hash' ? ('{', '}') : ('[', ']');
                    $text = sprintf('%s->@%s%s%s', $spelled, $open, join(', ', @idx), $close);
                }
                # AND ONE THE PROGRAM COMPUTED -- `$n->{in} // []` -- off the
                # parenthesised expression: no aggregate is spelled that way.
                elsif (defined $spelled && defined $f->{kind}
                       && ($agg->{stamp} // '') !~ /\A(?:Array|Hash|List)\z/
                       && ($agg->{op} // '') !~ /Literal\z/) {
                    my ($open, $close) = $f->{kind} eq 'hash' ? ('{', '}') : ('[', ']');
                    $text = sprintf('(%s)->@%s%s%s', $spelled, $open, join(', ', @idx), $close);
                }
                else {
                    die "GAP: a Slice over an anonymous `" . ($agg->{op} // '?')
                      . "` has no container to name\n"
                        unless defined $af->{symbol};
                    # A HASH SLICE SUBSCRIPTS WITH BRACES. `@h{'k1','k2'}` and
                    # `@a[0,2]` are both Slice nodes with an `@` sigil of their
                    # own; only the CONTAINER's sigil says which brackets to use,
                    # and emitting `@h[...]` would index the array `@h` -- a
                    # different variable that need not even exist.
                    #
                    # A SLICE ALWAYS TAKES `@`, whatever the container's sigil, so
                    # the symbol's own sigil is stripped rather than kept: a
                    # package aggregate records the qualified spelling and
                    # `@@main::E` does not parse.
                    my ($open, $close)
                        = ($af->{sigil} // '@') eq '%' ? ('{', '}') : ('[', ']');
                    my $bare = substr($self->_agg_name($agg), 1);
                    $text = sprintf('@%s%s%s%s', $bare, $open, join(', ', @idx), $close);
                }
            }
            # A VIVIFYING SLICE (one a loop aliases) makes each element it
            # names exist: spelled as an alias of it, which perl's does.
            $text = "(grep { 1 } $text)" if $f->{vivify};
        }
        elsif ($op eq 'Match') {
            # `=~` WITH A RUNTIME PATTERN. RegexMatch carries its pattern as a
            # string field; Match is the binop that takes a COMPUTED one --
            # measured on `$s =~ /${p}c/` with an unfoldable $p:
            #
            #     11 Concat  in=[9, 10]   stamp=Str
            #     12 Match   in=[2, 11]   stamp=Boolean
            #
            # so input 1 is the pattern value. Interpolating it back is what
            # makes it a pattern again: perl compiles the string.
            #
            # WRAPPED IN (?:...), for the reason the computed s/// pattern is:
            # the value is a whole pattern and the text around it is not, so
            # `a|z` would bind past its own extent and swallow what follows.
            die "GAP: a Match with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 2;
            # THE RIGHT-HAND SIDE MUST BE A PATTERN, not an expression that
            # happens to spell one -- `$s =~ (?:...)` is a syntax error. m{}
            # is the delimiter that needs no escaping of the value's text,
            # since the value is interpolated rather than written inline.
            #
            # EXCEPT THAT THE VALUE'S TEXT IS INSIDE THE DELIMITERS WHEN IT IS A
            # LITERAL -- a qr constant spells its pattern here -- so braces
            # that do not balance in it close `m{` early (corpus 098). The
            # delimiter is chosen over the whole body, as a match's is.
            #
            # A PATTERN BUILT FROM TEXT AND PLAIN SCALARS IS WRITTEN AS THE
            # SOURCE WROTE IT -- `/\G($p)/` arrives as Concat("\\G(", $p, ")")
            # -- because chalk's grammar reads a variable in a pattern and not
            # `${\ EXPR}`. Not a block that binds a temporary: `$1` is scoped
            # to the enclosing block, and the caller would lose the capture.
            my $inner = $self->_pattern_text($in[1]);
            $inner = defined $inner ? "(?:$inner)"
                   : sprintf('(?:${\ (%s) })', $self->_expr($in[1]));
            my ($open, $close) = _match_delimiters($inner);
            $text = sprintf('(%s =~ m%s%s%s)',
                $self->_expr($in[0]), $open, $inner, $close);
        }
        elsif ($op eq 'Defined') {
            # A unary definedness test. Parenthesised because `defined $x + 1`
            # parses as `defined($x + 1)`, which is a different question.
            die "GAP: a Defined with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = sprintf('defined(%s)', $self->_expr($in[0]));
        }
        elsif ($op eq 'Not') {
            die "GAP: a Not with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = sprintf('(!%s)', $self->_expr($in[0]));
        }
        # UNARY ARITHMETIC. Both reach the wire from ordinary Perl and
        # neither had a rule, so any graph containing one refused -- measured
        # on pvm's adjacency-04_operators, "no rule for value node `Negate`".
        # t/op-coverage.t already had fixtures PRODUCING both, which is that
        # gate's stated limit as a defect: observing a node kind is not
        # verifying it.
        #
        # THE OPERAND IS PARENTHESIZED because these bind tighter than the
        # arithmetic that may be inside them: `-$a + $b` is `(-$a) + $b`, so
        # emitting `-` against an unparenthesized sum would change the answer.
        # A RANGE IS A LIST, spelled with its two bounds. Reached only from
        # the list-context form: perl folds a constant range to a const[AV]
        # and optimises the range op away entirely inside a `foreach`, so this
        # is the `my @q = (1..$n)` shape. The bounds are parenthesized because
        # `..` binds loosely -- looser than the arithmetic that may produce a
        # bound.
        # `$o isa Foo` -- an infix operator, in=[object, class name]. The
        # class arrives as a Constant string, and `isa` wants a BAREWORD or a
        # string expression on its right; a string works for both spellings and
        # does not have to know whether the source wrote one.
        elsif ($op eq 'IsaOp') {
            die "GAP: an IsaOp with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 2;
            $text = sprintf('(%s isa %s)',
                $self->_expr($in[0]), $self->_expr($in[1]));
        }
        # A SIGNATURE PARAMETER IS A READ OF `@_` BY INDEX, which is what perl
        # itself lowers a signature to. Emitting `$_[0]` rather than
        # reconstructing `sub f ($a, $b)` keeps this a value rule: the node
        # carries index/name/sigil, and only the index is load-bearing for the
        # VALUE. A default (`$b = 3`) is a separate Constant the producer
        # already wired through a DefinedOr, so it needs nothing here.
        #
        # Ugly and faithful rather than pretty and reconstructed -- the same
        # trade the emitter's own design records.
        elsif ($op eq 'Parameter' && $self->_signature_of($current_sub)) {
            # UNDER THE SOURCE'S SIGNATURE (see _signature_of) a parameter is
            # its name -- the signature declares it, defaults and all, and a
            # slurpy `@rest` or `%opts` is no harder than a scalar.
            $text = ( $n->{fields} // {} )->{name};
        }
        elsif ($op eq 'Parameter') {
            my $ix  = ( $n->{fields} // {} )->{index} // 0;
            my $sig = ( $n->{fields} // {} )->{sigil} // '$';
            # Declared by _slurpy_params.
            if ($sig ne '$') { $text = $n->{fields}{name} }
            else {
            $text = sprintf('$_[%d]', $ix);

            # A DEFAULT, applied where perl applies it. `= E` only when the
            # caller passed too few arguments -- an explicit undef is an
            # argument -- and `//= E` / `||= E` on undef / false. The default
            # is an effect-free value (the producer refuses any other), so
            # spelling it at each read is the same value.
            my $when = ( $n->{fields} // {} )->{default_when};
            # A PARAMETER USED AS A VARIABLE reads as its name instead: it is
            # declared once, from @_, with any default applied there.
            if ($self->_param_as_variable($n)) {
                $text = ( $n->{fields} // {} )->{name};
            }
            elsif (defined $when) {
                die "GAP: a defaulted Parameter with " . scalar(@in)
                  . " inputs is not yet rendered\n" unless @in == 1;
                my $d = $self->_expr($in[0]);
                $text = $when eq 'absent' ? "(\@_ > $ix ? $text : ($d))"
                      : $when eq 'undef'  ? "($text // ($d))"
                      :                     "($text || ($d))";
            }
            }
        }
        elsif ($op eq 'Range') {
            die "GAP: a Range with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 2;
            $text = sprintf('((%s) .. (%s))',
                $self->_expr($in[0]), $self->_expr($in[1]));
        }
        elsif ($op eq 'Negate') {
            die "GAP: a Negate with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = ( $n->{fields} // {} )->{integer}
                ? sprintf( 'do { use integer; -(%s) }', $self->_plainly($in[0]) )
                : sprintf( '(-(%s))', $self->_expr($in[0]) );
        }
        elsif ($op eq 'FieldAccess') {
            # A FIELD IS NAMED IN ITS CLASS, and inside a method, an ADJUST or
            # a default the name is the field itself -- `$x`, not `$self->x`.
            # The node carries the class and the field's index; the class
            # record on the wire carries the name for that index.
            my $f   = $n->{fields} // {};
            my $cls = $sub_meta->{ $f->{field_stash} // '' } // {};
            my ($field) = grep { ($_->{fieldix} // -1) == ($f->{field_index} // -2) }
                          ($cls->{fields} // [])->@*;
            die "GAP: a FieldAccess to a field the class record does not name"
              . " is not yet rendered\n" unless $field && defined $field->{name};
            $text = $field->{name};
        }
        elsif ($op eq 'Wantarray') {
            # The calling context of the sub it runs in -- undef at file
            # scope. Spelled as itself; the emitted sub is called in the same
            # context its caller's graph records.
            $text = 'wantarray';
        }
        elsif ($op eq 'ReadOnly') {
            # PERL'S IMMORTAL yes, no or undef: spelled as the expression
            # that yields it, which perl makes the immortal again.
            die "GAP: a ReadOnly with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = $self->_expr($in[0]);
        }
        elsif ($op eq 'AliasList') {
            # AN ARRAY'S ELEMENT SCALARS, taken where it stands: _emit_loop
            # holds references to them. Its loop counts and indexes it each
            # pass; rendered as the array, those read the array live
            # (`1,3 left 1` for perl's `1,2,3 left 0`).
            # (an item of a list a loop walks, or whose scalars are taken at the
            # same memory: in place, as the list's other items are)
            my $users = sub ($x) { grep { my $u = $_; grep { defined && !ref && $_ == $x->{id} } ( $u->{inputs} // [] )->@* } $self->_nodes_in_order };
            my @lists = $users->($n);
            # (a call's argument, taken as the call is made: perl's own alias)
            my $at = $nodes->{ $n->{inputs}[-1] };
            $at = $at->{fields}{region} // $at->{id};
            my $version = sub ($c) {
                # (an If and its ways change no memory, nor a join none merges at)
                while ( defined $c && $c != $at ) {
                    my $x = $nodes->{$c};
                    return $at if $x->{op} eq 'Start' && $nodes->{$at}{op} eq 'MemStart';
                    $c = $x->{op} eq 'Proj' ? $x->{inputs}[0]
                       : $x->{op} eq 'If'   ? $x->{control_in}
                       : $x->{op} eq 'Region' && !( grep { $_->{op} eq 'Phi' && $_->{fields}{memory} && $_->{fields}{region} == $c } $self->_nodes_in_order )
                           && !( grep { $nodes->{$_}{op} ne 'Proj' } $x->{inputs}->@* ) ? $x->{inputs}[0]
                       : return undef;
                }
                return $c;
            };
            return $self->_expr( $in[0] )
                if !$alias_refs{ $n->{id} } && @lists && !grep { !( $_->{op} eq 'Call' && ( $version->( $_->{control_in} ) // -1 ) == $at ) } @lists;
            my @takers = map { $users->($_) } @lists;
            return $self->_expr( $in[0] )
                if !$alias_refs{ $n->{id} } && @takers && !( grep { $_->{op} ne 'ArrayLiteral' || defined( ( $_->{fields} // {} )->{symbol} ) } @lists )
                && !grep { $_->{op} !~ /\A(?:Count|Subscript)\z/ && ( $_->{op} ne 'AliasList' || $_->{inputs}[-1] != $n->{inputs}[-1] ) } @takers;
            die "GAP: an AliasList (scalars taken before a loop) no loop walks is not yet rendered\n"
                unless $alias_refs{ $n->{id} };
            $text = $alias_refs{ $n->{id} } =~ /\Astale/ ? '\\(' . $self->_expr( $in[0] ) . ')'
                  : "(map { \$_->\$* } \@$alias_refs{ $n->{id} })";
        }
        elsif ($op eq 'Copy') {
            # A NEW SCALAR of its input's value: a consumer that aliases its
            # list gets the copy, not the variable read.
            die "GAP: a Copy with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = sprintf('do { my $c = %s; $c }', $self->_expr($in[0]));
        }
        elsif ($op eq 'Increment') {
            # perl's `++`, magic on a string. The node is the value AFTER the
            # increment of its input, which is a value, not a variable -- so it
            # is spelled on a copy. `my $t = X` keeps X's string-or-number
            # flags, and those are what perl's magic consults.
            die "GAP: an Increment with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            $text = sprintf('do { my $inc = %s; ++$inc }', $self->_expr($in[0]));
        }
        elsif ($op eq 'Complement') {
            die "GAP: a Complement with " . scalar(@in) . " inputs is not yet"
              . " rendered\n" unless @in == 1;
            # Spelled for the target bundle, as the binary forms are.
            my $flavor = ($n->{fields} // {})->{flavor};
            my $op1 = ($flavor // '') eq 'string' ? '~.' : '~';
            $text = ($n->{fields} // {})->{integer}
                ? sprintf( 'do { use integer; ~(%s) }', $self->_plainly($in[0]) )
                : sprintf('(%s(%s))', $op1, $self->_expr($in[0]));
            $text = "do { no feature 'bitwise'; $text }" unless defined $flavor;
        }
        elsif ($op eq 'Phi') {
            # READING A LOOP PHI IS READING ITS VARIABLE. _emit_loop declares
            # one per Phi before the loop and assigns it at the bottom of the
            # body, so every read -- inside the body, in the condition, or
            # after the loop -- is that variable.
            #
            # A Phi whose region is NOT a Loop is a diamond join, and those are
            # inlined at the join rather than named. Reaching one here means a
            # merge the emitter has not placed, so it refuses rather than
            # naming a variable nothing declares.
            my $region = $nodes->{ ($n->{fields} // {})->{region} // -1 };
            die "GAP: a Phi whose region is a `"
              . (($region->{op}) // 'missing') . "` rather than a Loop is not"
              . " yet rendered (Phi $id)\n"
                unless $region && ($region->{op} // '') eq 'Loop';
            $text = $alias_refs{$id} ? "(map { \$_->\$* } \@$alias_refs{$id})" : $self->_phi_var($n);
        }
        else {
            # THE ID IS PART OF THE DIAGNOSIS. Without it this refusal names
            # a KIND, and a graph with 1400 nodes may hold dozens of that kind
            # -- finding which one required editing the message by hand every
            # time. A refusal that cannot be acted on is only half honest.
            die "GAP: no rule for value node `$op` (id $id)\n";
        }

        return $rendered{$id} = $text;
    }

    # _call_expr($n) -- a Call in whichever of its three dispatch kinds.
    #
    # Measured across the corpus files this unblocks: 105 direct, 19 builtin,
    # 8 method, and the wire discriminates them consistently -- a direct call
    # always carries `want` and never `class_name`, a method always carries
    # `class_name`, a builtin carries neither.
    # Whether a node is a point in the memory chain rather than a value.
    #
    # THESE ARE THE NODES A MEMORY EDGE CAN NAME: the chain starts at MemStart
    # and advances through every effect that stores -- a package write, an
    # element assign, a delete, an aggregate-mutating builtin -- plus a Phi
    # where two chains merge. A Call qualifies only when it is one of the
    # mutators, which is exactly a Call that itself carries a memory edge.
    # Whether a node is a point in the memory chain rather than a value.
    #
    # THESE ARE THE NODES A MEMORY EDGE CAN NAME: the chain starts at MemStart
    # and advances through every effect that stores -- a package write, an
    # element assign, a delete, an aggregate-mutating builtin -- plus a Phi
    # where two chains merge. A Call qualifies only when it is one of the
    # mutators, which is exactly a Call that itself carries a memory edge.
    #
    # ITERATIVE AND MEMOISED, not recursive. A Phi merges two CHAINS and the
    # arms can end in different kinds of effect -- measured on comp/require.t,
    # `Phi(1190) in=[Call(require), EntryWrite]`, one arm a global-state call
    # and the other a store -- so every input has to be asked, not just the
    # first. That fan-out over a chain thousands of nodes long recursed past
    # perl's warning depth and did not finish; a worklist with a cache does it
    # in one pass, and a node already on the stack contributes no evidence
    # (a loop-carried Phi names itself across the back edge).
    # _after_their_inputs(@nodes) -> @nodes, each after any of the others its
    # value is made of (through its inputs): two reads anchored at one effect
    # where one reads the other's binding -- `scalar(%g)` of a `%g` read held
    # in `%stale9` -- were spelled in id order of their passes, the count first.
    method _after_their_inputs (@list) {
        return @list if @list < 2;
        my %in_list = map { $_->{id} => 1 } @list;
        my %deps;
        for my $n (@list) {
            my ( @q, %seen ) = ( ( $n->{inputs} // [] )->@* );
            while (@q) {
                my $id = shift @q;
                next if !defined $id || ref $id || $seen{$id}++;
                if ( $in_list{$id} ) { $deps{ $n->{id} }{$id} = 1; next }
                my $c = $nodes->{$id} or next;
                next if defined $c->{control_in};
                push @q, ( $c->{inputs} // [] )->@*;
            }
        }
        my ( @out, %done );
        my $place;
        $place = sub ($n, $stack) {
            return if $done{ $n->{id} } || $stack->{ $n->{id} }++;
            $place->( $_, $stack ) for grep { $deps{ $n->{id} }{ $_->{id} } } @list;
            push @out, $n unless $done{ $n->{id} }++;
        };
        $place->( $_, {} ) for @list;
        return @out;
    }

    # _writes_this_name($node, $fields) -- is $node a store to the variable the
    # EntryDef fields name? ONE definition, because the stale-read pass asks it
    # twice (forward, to find a store the read must not see; backward, to find
    # the store to anchor the temporary after) and a copy of a four-part name
    # comparison is exactly the shape this file has lost days to.
    method _writes_this_name ($n, $f) {
        return 0 unless $n;
        my $op = $n->{op} // '';
        my $is_it = sub ($t) {
            return 0 unless $t;
            my $tf = $t->{fields} // {};
            if ( defined $f->{field_index} ) {
                return ( $t->{op} // '' ) eq 'FieldAccess'
                    && ( $tf->{field_index} // -1 ) == $f->{field_index}
                    && ( $tf->{field_stash} // '' ) eq ( $f->{field_stash} // '' ) ? 1 : 0;
            }
            return 0 unless ( $t->{op} // '' ) eq 'EntryDef' && defined $tf->{symbol} && defined $f->{symbol};
            return $tf->{symbol} eq $f->{symbol}
                && ( $tf->{package} // '' ) eq ( $f->{package} // '' )
                && ( $tf->{sigil}   // '' ) eq ( $f->{sigil}   // '' ) ? 1 : 0;
        };
        my $t = $nodes->{ ( $n->{inputs} // [] )->[0] // -1 };
        return 1 if ( defined $f->{field_index} ? $op eq 'Assign' : $op eq 'EntryWrite' ) && $is_it->($t);
        # (any of a list assign's targets)
        return 1 if $op eq 'Assign' && ( ( $n->{fields} // {} )->{targets} // 0 ) > 1
            && grep { $is_it->( $nodes->{ $_ // -1 } ) } $n->{inputs}->@[ 0 .. $n->{fields}{targets} - 1 ];
        # AN AGGREGATE READ WHOLE (a field's, a package array's or hash's) is
        # changed in place too: a store into an element of it, a builtin that
        # writes it (push, splice, delete ...).
        my $whole = ( $f->{sigil} // '' ) =~ /\A[\@%]\z/
            || defined $f->{field_index} && ( $f->{_stamp} // '' ) =~ /\A(?:Array|Hash)\z/;
        return 0 unless $whole;
        return 1 if $op =~ /\A(?:Delete|ElemRestore)\z/ && $is_it->($t);
        return 1 if $op eq 'Call' && ( ( $n->{fields} // {} )->{dispatch_kind} // '' ) eq 'builtin'
            && B::SoN::EffectTable::writes( ( $n->{fields} // {} )->{name} ) && $is_it->($t);
        if ( $op =~ /\A(?:Assign|EntryWrite)\z/ && $t && ( $t->{op} // '' ) =~ /\A(?:Subscript|Slice)\z/ ) {
            my $c = $nodes->{ ( $t->{op} eq 'Slice' ? $t->{inputs}[-1] : $t->{inputs}[0] ) // -1 };
            return 1 if $is_it->($c);
        }
        return 0;
    }

    # The id of the latest chain STORE that $n's value reads through pure
    # nodes, or undef. A value node's memory input is its named mem_in; a node
    # on the control chain is where the search stops -- it is a statement,
    # already ordered, not part of this value. "Latest" is the highest id:
    # the wire numbers nodes in topological order, and a memory version is
    # built after every version it follows.
    method _latest_store_read ($n) {
        my ( @queue, %seen, $latest ) = ( ( $n->{inputs} // [] )->@* );
        while (@queue) {
            my $id = shift @queue;
            next if !defined $id || $seen{$id}++;
            my $c = $nodes->{$id} or next;
            next if defined $c->{control_in};
            my @in = ( $c->{inputs} // [] )->@*;
            if ( defined( my $mi = $self->_mem_input($c) ) ) {
                my $m = $nodes->{$mi};
                $latest = $mi
                    if $m && defined $m->{control_in}
                    && ( !defined $latest || $mi > $latest );
                pop @in;
            }
            push @queue, @in;
        }
        return $latest;
    }

    # A CALL THAT RUNS THE PROGRAM'S CODE IS A MEMORY VERSION it makes
    # without consuming one (the producer's _call_memory_barrier), so
    # _is_memory, which asks the inputs, does not see it. Those are a sub or
    # method call and a sort with a comparator; a pinned builtin is not on
    # the memory chain, and treating `undef *v` as one bound `$v` before it.
    method _is_barrier_call ($id) {
        my $n = $nodes->{$id} // {};
        my $f = $n->{fields} // {};
        return ( $n->{op} // '' ) eq 'Call' && defined $n->{control_in}
            && ( ( $f->{dispatch_kind} // '' ) ne 'builtin'
                 || defined $f->{sort_cmp_body} ) ? 1 : 0;
    }

    # _mem_input($n) -> the id of $n's memory input (its named mem_in, which
    # SoN::Wire::as_v1 put last and marked), or undef.
    method _mem_input ($n) {
        return ( $n->{fields} // {} )->{memory_input} ? ( $n->{inputs} // [] )->[-1] : undef;
    }

    method _is_memory ($id) {
        return $mem_cache{$id} if exists $mem_cache{$id};

        # THE LEAST FIXPOINT OVER THE GRAPH, not a walk from $id. A Phi is a
        # memory point when any input is one, and memory Phis form cycles --
        # a loop's header over its back-edge, an inner loop's over the
        # outer's. A walk that answered 0 for a node still pending on the
        # cycle cached that 0 for every node it decided through it: an inner
        # loop's memory Phi over [the outer's Phi, a call] read as a value,
        # and rendered as a loop variable whose init was a store.
        my @all = values $nodes->%*;
        # A PHI THE PRODUCER MARKED is one whatever its inputs are.
        my %m = map { ( $_->{id} => 1 ) }
                grep { ( $_->{op} // '' )
                       =~ /\A(?:MemStart|EntryWrite|CellWrite|Delete|ElemRestore|Assign)\z/
                       || ( ( $_->{op} // '' ) eq 'Phi'
                            && ( $_->{fields} // {} )->{memory} )
                       # A READ PINNED WHERE IT STANDS (one through a
                       # reference may die; a tied one is a call) is the
                       # memory version after it, as a call is: a value and
                       # a memory point both.
                       || ( ( $_->{op} // '' ) =~ /\A(?:Subscript|Exists|PostfixDeref|Count|Ref)\z/
                            && defined $_->{control_in} ) } @all;
        my $changed = 1;
        while ($changed) {
            $changed = 0;
            for my $n (@all) {
                next if $m{ $n->{id} };
                my $op = $n->{op} // '';
                # The inputs that could make THIS node a memory point: the last
                # for a memory-carrying Call. NOT a Phi's: the producer marks
                # every memory Phi, and a call is a value too, so inferring it
                # from the inputs made `$cur = shift`'s latch merge a memory
                # one, and its loop lost the variable.
                my @in = ($n->{inputs} // [])->@*;
                my @ask = $op eq 'Call' ? (($n->{fields} // {})->{memory_input} ? ($in[-1]) : ())
                        :                 ();
                next unless grep { defined && $m{$_} } @ask;
                $m{ $n->{id} } = 1;
                $changed = 1;
            }
        }
        $mem_cache{ $_->{id} } = $m{ $_->{id} } // 0 for @all;
        return $mem_cache{$id} //= 0;
    }

    # _read_as_value_not_control($id) -- _read_as_value, a Loop, Region, If
    # or Proj taking the node as its control not counted.
    method _read_as_value_not_control ($id) {
        return scalar grep {
            my $c = $_;
            ( $c->{op} // '' ) !~ /\A(?:Loop|Region|If|Proj)\z/
                && $self->_reads_at_value($c, $id)
        } $self->_consumers_of($id);
    }
    method _reads_at_value ($c, $id) {
        my @in = ($c->{inputs} // [])->@*;
        my $op = $c->{op} // '';
        for my $i (grep { ($in[$_] // -1) == $id } 0 .. $#in) {
            return 1 if $op eq 'Phi' && $self->_read_as_value($c->{id});
            next if $op eq 'Phi';
            next if $i == $#in && defined $self->_mem_input($c);
            return 1;
        }
        return 0;
    }

    # Is this node read as a VALUE anywhere -- at an input position that
    # cannot be a memory edge? _is_memory cannot tell a merge of two values
    # from a merge of two memory states when an input is a call: a call is
    # both, and `$n < 2 ? $n : fib(...)`, whose `$n` is the `shift` call,
    # merged as "memory" and was never bound. A memory merge is only ever read
    # where memory goes: the trailing input a node marks memory_input, a
    # call's last input, or another Phi.
    #
    # A PHI CONSUMER PASSES THE QUESTION ON. A slot carrying `shift` whose only
    # reader is the next slot's header Phi (`$y = $x; $x = shift`) or a later
    # loop's is a value exactly when that Phi is; skipping it dropped the
    # variable and left the call a bare statement. $seen stops a cycle.
    method _read_as_value ($id, $seen = {}) {
        return 0 if $seen->{$id}++;
        for my $c ($self->_nodes_in_order) {
            my @in = ($c->{inputs} // [])->@*;
            my $op = $c->{op} // '';
            for my $i (grep { ($in[$_] // -1) == $id } 0 .. $#in) {
                if ($op eq 'Phi') {
                    return 1 if $self->_read_as_value($c->{id}, $seen);
                    next;
                }
                # A CALL SAYS WHETHER ITS LAST INPUT IS MEMORY (memory_input);
                # without it, the last input is an argument -- `n("i", $c ? $v : [])`.
                next if $i == $#in && defined $self->_mem_input($c);
                return 1;
            }
        }
        return 0;
    }

    # A RegexSubst's operands, by position: (pattern_text, replacement_text).
    #
    # ITS INPUTS ARE [target, pattern?, replacement?, memory?] AND THE ARITY IS
    # RECOVERABLE from two fields already on the node:
    #
    #   pattern present     IFF `pattern_is_input`
    #   replacement present IFF the `replacement` string is empty
    #
    # Measured across all four shapes:
    #
    #     s/a/X/          in=[target]           pattern='a' replacement='X'
    #     s/a/x${y}y/     in=[target, repl]     pattern='a' replacement=''
    #     s/a/ 1+1 /e     in=[target]           pattern='a' replacement=2
    #     s/$p b$/X/      in=[target, pattern]  pattern=''  pattern_is_input=1
    #
    # THE MEMORY EDGE IS LAST AND IS NOT AN OPERAND. A destructive s/// stores
    # into its target, so it advances the chain and carries it -- rendering it
    # emits the memory node where the replacement belongs.
    #
    # A COMPUTED PATTERN IS WRAPPED IN (?:...): the value is a whole pattern
    # and the text around it is not, so `a|z` would bind past its own extent
    # and swallow what follows.
    method _subst_operands ($n) {
        my $f   = $n->{fields} // {};
        my @in  = ($n->{inputs} // [])->@*;
        shift @in;                       # the target

        my $pat;
        if ($f->{pattern_is_input}) {
            die "GAP: a RegexSubst says its pattern is an input but has none\n"
                unless @in;
            $pat = sprintf('(?:${\ (%s) })', $self->_expr(shift @in));
        }
        else {
            $pat = $f->{pattern};
            die "GAP: a RegexSubst with no pattern is not yet rendered\n"
                unless defined $pat;
        }

        my $rep = $f->{replacement};
        die "GAP: a RegexSubst with no replacement is not yet rendered\n"
            unless defined $rep;

        # A REPLACEMENT BODY (s///ge) IS CALLED ONCE PER MATCH, and an
        # interpolated replacement is evaluated once per match too -- so the
        # call goes in the replacement, where the body reads that match's
        # captures. Ahead of the inputs test: the body is not an input.
        if (defined(my $body = $f->{replacement_body})) {
            die "GAP: a s///ge replacement body `$body`, which is not in the"
              . " graph, cannot be rendered -- the substitution would call"
              . " nothing\n"
                unless exists $all_methods->{$body};
            my $ident = $self->_sub_ident($body);
            $ident = "main::$ident" unless $ident =~ /::/;
            return ($pat, sprintf('${\ (%s()) }', $ident));
        }

        # An EMPTY replacement field means the replacement is a computed value
        # on inputs -- interpolated, or an /e result. Distinguishing it from a
        # genuinely empty replacement (`s/a//`) is the input's presence, once
        # the pattern and the memory edge are accounted for.
        if (!length $rep && @in && !$self->_is_memory($in[0])) {
            return ($pat, sprintf('${\ (%s) }', $self->_expr(shift @in)));
        }

        # A CONSTANT REPLACEMENT IS ITS VALUE, and the replacement half of
        # s{}{} interpolates: spelled raw, the value `\\` yielded one
        # backslash and `\n` a newline (chalk's BNF::Target::C::_c_string,
        # whose C then failed to compile). Escaped, it spells itself. An /e
        # replacement is code, and stays as it is.
        $rep =~ s/([\\\$\@{}])/\\$1/g unless ($f->{flags} // '') =~ /e/;

        return ($pat, $rep);
    }

    method _call_expr ($n) {
        my $f    = $n->{fields} // {};
        my $kind = $f->{dispatch_kind} // '';
        my $name = $f->{name};

        # AN INDIRECT CALL HAS NO NAME BY CONSTRUCTION -- its callee is a
        # value on inputs, which is the whole point of the kind. A
        # `dynamic_method` is the same situation one step over: `$o->$m` has a
        # name, but it is a VALUE the runtime computes, so it rides on inputs
        # too and the `name` field would be a lie. Every other kind names its
        # callee and an empty name there is a real gap.
        die "GAP: a Call with no name is not yet rendered\n"
            unless $kind eq 'indirect'
                || $kind eq 'dynamic_method'
                || (defined $name && length $name);

        # A MEMORY INPUT IS AN ORDERING EDGE, NOT AN ARGUMENT. The builtins
        # that read or mutate a whole container carry one so they observe
        # stores; rendering it emits the memory node as an extra operand, and
        # a MemStart has no spelling at all.
        #
        # THE DISCRIMINATOR IS STRUCTURAL, NOT A NAME LIST. This filtered on
        # `keys|values|each`, and the producer appends memory at THREE sites
        # covering more names than that:
        #
        #     FromOptree.pm:5981   keys values each
        #     FromOptree.pm:6027   push unshift splice
        #     FromOptree.pm:6060   shift pop
        #
        # so `shift` rendered its edge as a second argument and refused --
        # measured on comp/package.t, `Call(shift, [ArgsSource, MemStart])`.
        # A name list fails asymmetrically: it silently drops whichever name
        # nobody thought of, and the next one added would fail the same way.
        # What every site shares is that it APPENDED one, and each now says
        # so on the node: `memory_input`. Asking the input's position and
        # kind instead could not tell a `shift` passed as the last ARGUMENT --
        # a memory point too -- from the edge, and dropped it: `push @o, $n`
        # rendered `push(@o)`.
        my @in = (($n->{inputs} // [])->@*);
        pop @in if $f->{memory_input};
        # A READ BOUND AT THE TOP OF ITS PASS is passed to a user call by
        # name: the argument is an alias, which the binding is not.
        my $by_alias = ( ( $n->{fields} // {} )->{dispatch_kind} // '' ) ne 'builtin';
        my @args = map {
            my $id = $_;
            $by_alias && $pass_top_node{$id}
                ? do { delete local $bound{$id}; $self->_expr_uncached($id) }
                : $self->_expr($id)
        } @in;
        # A MUTATOR'S CONTAINER IS THE AGGREGATE, never a copy bound for a
        # read of it (the list-deref stale pass).
        # ONLY FOR SUCH A COPY: a join Phi's binding is the join variable,
        # which IS the aggregate, and uncached it refused.
        $args[0] = $self->_expr_uncached($in[0])
            if $f->{memory_input} && @in
            && ($name // '') =~ /\A(?:push|unshift|splice|pop|shift)\z/
            && !( ( $nodes->{ $in[0] }{op} // '' ) eq 'Phi'
                  && ( $bound{ $in[0] } // '' ) !~ /(?:stale|saved)\d+\z/ );
        # A FOUR-ARGUMENT substr REWRITES ITS FIRST ARGUMENT IN PLACE, so that
        # argument is a location -- see _location. (Through its Coerce.)
        if ( ( $f->{name} // '' ) eq 'substr' && @in == 4 ) {
            my $s = $in[0];
            $s = $nodes->{$s}{inputs}[0] while ( $nodes->{$s}{op} // '' ) eq 'Coerce';
            $args[0] = $self->_location($s);
        }
        $args[0] = $self->_location($in[0]) if ( $f->{name} // '' ) eq 'set_arylen';

        if ($kind eq 'direct') {
            # PARENTHESISED ALWAYS. `f $x` is a syntax error unless f was
            # predeclared, and the emitted program defines its subs in whatever
            # order `sort` gives -- so never rely on the callee being visible.
            # A SUB NAMED AFTER AN OPERATOR NEEDS THE AMPERSAND. comp/opsubs.t
            # defines subs called `s`, `tr`, `y`, `q`, `m`, `qq` and friends,
            # and `s("main")` parses as the SUBSTITUTION OPERATOR -- measured,
            # "syntax error ... near \"my \"" where the emitted line was
            # `my $eff114 = s("main");`.
            #
            # `&s(...)` is unambiguous and calls the sub, so it is used for
            # any name perl would otherwise read as a quote-like operator.
            # The parens stay: `&s` without them passes the CALLER's @_.
            # A CALLEE THE GRAPH DOES NOT CONTAIN CANNOT BE CALLED. Every sub
            # is its own `methods` entry on the wire, and a sub the PRODUCER
            # refused is simply absent -- while its CALLSITE survives, because
            # that lives in __PROGRAM__, which translated fine.
            #
            # Rendering the call anyway emitted a program that died:
            #
            #     Undefined subroutine &main::test_string called at ... line 168
            #
            # Measured on base/rs.t, whose test_string/test_record are refused
            # for assigning to a glob -- perl prints 44 lines, the emitted
            # program printed 2 and died. That reads as a successful render,
            # which is the one outcome worse than a GAP.
            #
            # BUILTINS ARE NOT THIS CASE: a builtin has no `methods` entry by
            # construction. Only a name that LOOKS like a user sub and is
            # absent is a call into nothing -- and an anon body called where it
            # is written (`sub {...}->()`) IS named, `...::__ANON__:1:2`, so its
            # `:line:targ` tail is part of the shape. One reached through a
            # reference is refused at its AnonSub instead.
            #
            # UNLESS THE PROGRAM DEFINES IT AT RUNTIME, which the graph says in
            # two ways: a glob assignment into the name's CODE slot (`*sq =
            # sub {...}` is an EntryWrite to `&main::sq`, corpus 202), or an
            # AUTOLOAD in its package, which perl calls for any sub it cannot
            # find (corpus 204). Either way the emitted program defines what
            # the call reaches.
            die "GAP: a call to `$name`, which is not in the graph, cannot be"
              . " rendered -- the emitted program would die calling it\n"
                # A LIFTED BODY -- an anon or `my sub` body named
                # `<enclosing>::__ANON__:<line>:<targ>` -- is called by that
                # name too, and is just as absent when it was refused.
                if ($name =~ /\A\w+(?:::\w+)*\z/
                    || $name =~ /::__ANON__:\d+:\d+\z/)
                && !exists $all_methods->{$name}
                && !$f->{external}
                && !$self->_defined_at_runtime($name)
                # A PACKAGE THIS PROGRAM NEVER DEFINES is another module's,
                # the way an import is: LLVM.pm and its Context call into
                # each other, each loaded at run time.
                && $self->_package_defined_here($name);

            return sprintf('%s->(%s)', $closure_var{$name}, join(', ', @args))
                if exists $closure_var{$name};

            my $ident = $self->_call_ident($name);

            # A CALL TO A FORMAT BODY IS A `write`. The body is formline,
            # which only APPENDS to the accumulator $^A; write is what prints
            # $^A to the handle and empties it. Calling the body alone put
            # nothing on stdout (corpus 102, 103). The handle is the one the
            # producer resolved, named in the body's key. Top-of-form ($^)
            # is not modelled.
            if ($name =~ /\Amain::__FORMAT__:(.+)\z/) {
                my $handle = $1;
                return sprintf('do { %s(); print {*%s} $^A; $^A = ""; 1 }',
                    $ident, $handle);
            }

            # `&name;` HANDS ON THE CALLER'S @_, and only this spelling does;
            # `&name()` and `name()` pass a fresh, empty one (corpus 197).
            return sprintf('&%s', $ident) if $f->{shares_args};

            return sprintf('&%s(%s)', $ident, join(', ', @args))
                if $ident =~ /\A(?:s|m|y|tr|q|qq|qw|qr)\z/;

            # A PROTOTYPED CALLEE IS CALLED WITH `&`, which skips the check.
            # The arguments here are what perl produced AFTER applying the
            # prototype -- `_` already filled with $_, `($)` context already
            # imposed -- so checking them again rejects correct calls:
            # comp/uproto.t "Not enough arguments for main::f", comp/redef.t
            # "Too many arguments for main::ok", once the header declared it.
            return sprintf('&%s(%s)', $ident, join(', ', @args))
                if length $self->_sub_prototype($name);

            return sprintf('%s(%s)', $ident, join(', ', @args));
        }

        if ($kind eq 'builtin') {
            # `caller` CANNOT BE LOWERED TO PERL IDENTICALLY, whatever it is
            # rendered as. It reports the CALL STACK, and the deparsed program
            # is a different program: a sub emitted here sits at a different
            # depth, is called from a different line of a different file, and
            # `(caller)[0..2]` answers accordingly. Even a perfect spelling
            # gives a different -- correct -- answer.
            #
            # THIS DEPARSER IS A T2 CONSUMER, and refusing is what a T2 does
            # with an operation it cannot lower faithfully. T1 records that
            # the stack read HAPPENED (it is pinned to the control chain, see
            # %STACK_READ_BUILTIN in FromOptree) so a backend that CAN lower
            # it has everything it needs; this one cannot, and says so.
            #
            # NARROWED TO THE SHAPE THAT CANNOT BE SPELLED. A blanket refusal
            # cost nine corpus files, and measurement says it was refusing the
            # wrong thing: with the GAP removed, `comp/our.t` dies on
            # TIESCALAR and `comp/opsubs.t` differs from test 2 -- neither
            # because of `caller`. In four of them it sits in a
            # `sub failed { ... }` diagnostic that emits ZERO lines on a
            # passing run, and the emitted program agreed with perl exactly.
            #
            # What CANNOT round-trip is a caller BOUND TO A LIST. `my
            # ($p,$f,$l) = caller` needs the Call evaluated in list context by
            # the assignment, and a pinned Call binds to a scalar `$effN`
            # first -- `my $eff1 = caller(); my ($p,$f,$l) = ($eff1)` -- which
            # hands two targets undef. That is a wrong ANSWER, not merely a
            # different stack, so it refuses.
            #
            # The other shapes render. They will report this program's stack
            # rather than the original's, which is the honest T2 answer for a
            # construct whose meaning is its frame; a consumer that needs the
            # original's frame cannot get it from any deparse.
            if ($name eq 'caller' && $self->_feeds_list_assign($n->{id})) {
                die "GAP: a `caller` bound to a list cannot be rendered --"
                  . " the Call binds to a scalar temporary first, so the"
                  . " remaining targets would take undef\n";
            }

            # A SORT'S ORDER IS ON THE NODE, NOT IN ITS ARGUMENTS. Spelled
            # `sort(LIST)` whatever the node said, every sort came out string
            # ascending -- measured, `sort { $b <=> $a } 3,1,2` printed 1,2,3
            # with no GAP. See _sort_expr.
            return $self->_sort_expr($f, join(', ', @args)) if $name eq 'sort';

            # AN OP NAME IS NOT ALWAYS THE PERL SPELLING. The producer takes
            # `name` from the OP, and perl's op names do not all match the
            # keyword that produced them -- `printf` is the op `prtf`, and
            # emitting that verbatim gave "Undefined subroutine &main::prtf"
            # on comp/bproto.t, which died on its first test.
            #
            # A FILETEST IS AN OPERATOR, not a function: `-e $f`, whose op is
            # `ftis`. `ftis($f)` is a call to a sub that does not exist.
            #
            # THE TEST IS PERL'S OWN. `prototype("CORE::$name")` throws for a
            # name that is not a keyword, so the check does not depend on a
            # list of names anyone has to keep current -- which is how the
            # unspellable ones got here in the first place.
            if (my $spelling = $BUILTIN_SPELLING{$name}) {
                return sprintf('%s(%s)', $spelling, join(', ', @args))
                    unless ref $spelling;
                return $spelling->(@args);
            }
            # A builtin:: FUNCTION is an op named for it -- blessed, refaddr,
            # is_bool -- and not a CORE keyword. Perl's own answer again: the
            # sub builtin::NAME is defined, and that is its spelling.
            if (!eval { my $p = prototype("CORE::$name"); 1 }
                    && do { no strict 'refs'; defined &{"builtin::$name"} }) {
                return sprintf('builtin::%s(%s)', $name, join(', ', @args));
            }
            die "GAP: the builtin op `$name` has no Perl spelling -- emitting"
              . " it verbatim would call a sub that does not exist\n"
                unless eval { my $p = prototype("CORE::$name"); 1 };

            # ONE-ARGUMENT `bless` BLESSES INTO THE CURRENT PACKAGE, and the
            # graph does not record which that was -- perl resolves it at
            # compile time from the enclosing `package` statement, so the node
            # carries only the referent.
            #
            # The SUB'S OWN NAME carries it. `xyz::new` runs in `xyz`, and the
            # emitted sub is now defined there too, but a `bless []` inside it
            # would still bless into whatever package the emitted file is in
            # at that point. Naming the class explicitly makes the emitted
            # program independent of that -- measured on
            # `package xyz; sub new { bless [] }`, where `ref($o)` came back
            # `main` instead of `xyz`.
            if ($name eq 'bless' && @args == 1) {
                # A package name is a bare identifier chain, so a single-quoted
                # literal needs no escaping.
                my $pkg = ($current_sub // '') =~ /\A(.*)::[^:]+\z/ ? $1 : 'main';
                return sprintf("bless(%s, '%s')", $args[0], $pkg);
            }

            # `keys`, `values` and `each` TAKE A CONTAINER, not a list --
            # `keys(("a",1))` is a compile error ("Type of arg 1 to keys must
            # be hash or array"). The operand here is a HashLiteral/ArrayLiteral
            # with no variable to name, so there is nothing to hand them.
            #
            # REFUSED rather than spelled around: binding a temporary would
            # emit a program whose aggregate is a DIFFERENT container from the
            # one the graph names, and the defect this tool exists to catch
            # (docs/plans/2026-09-06, keys/values/each do not observe stores)
            # is exactly about which container a read sees. A spelled-around
            # round-trip would agree with itself and hide it.
            # AN AGGREGATE-WIDE READ TAKES ITS CONTAINER, AND ITS MEMORY IS
            # NOT AN ARGUMENT. `keys` now carries [container, memory] so it can
            # observe stores; the memory edge orders the read and must not be
            # emitted as a second operand.
            #
            # A NAMED container renders as its variable. An ANONYMOUS one still
            # cannot: `keys(("a",1))` is a compile error, and binding a
            # temporary would name a DIFFERENT container from the one the graph
            # reads -- which is the whole question these ops were wrong about.
            if ($name =~ /\A(?:keys|values|each)\z/) {
                my $arg = $nodes->{ ($n->{inputs} // [])->[0] // -1 };
                die "GAP: `$name` over an anonymous aggregate has no container"
                  . " to name -- `keys((\"a\",1))` is not valid Perl\n"
                    if $arg && ($arg->{op} // '') =~ /Literal\z/
                    && !defined(($arg->{fields} // {})->{symbol});
                # THE STAMP CARRIES THE CONTEXT. `keys %h` in scalar context
                # is the COUNT and the producer stamps it Int; in list context
                # it is the keys and the stamp is a List kind. Emitting the
                # list form for a counted read printed the keys themselves --
                # measured, "ba" where perl printed 2.
                my $st = $n->{stamp} // '';
                my $call = sprintf('%s(%s)', $name, $args[0] // '');
                return $st eq 'Int' ? "scalar($call)" : $call;
            }

            # THE SAME RULE FOR THE REST OF THE FAMILY the producer stamps by
            # context (_context_builtin_stamp): a List stamp is the list
            # reading, anything narrower is the scalar one. Spelled bare, the
            # scalar reading takes the context of wherever it lands --
            # `my $s = localtime; my @c = ($s)` inlined as `(localtime())`,
            # nine elements for perl's one (corpus 121).
            if ($name =~ /\A(?:localtime|gmtime|caller|reverse)\z/) {
                my $st = $n->{stamp} // '';
                my $call = sprintf('%s(%s)', $name, join(', ', @args));
                return $st ne '' && $st ne 'List' && $st ne 'Unknown'
                    ? "scalar($call)" : $call;
            }
            return sprintf('%s(%s)', $name, join(', ', @args));
        }

        if ($kind eq 'method') {
            # THE INVOCANT IS INPUT 0, AND class_name IS NOT IT. Measured on
            # `my $o = Thing->new; $o->greet("bob"); Thing->greet("amy")`:
            #
            #      4 Call name=new   class=Thing  in=[]
            #      6 Call name=greet class=Thing  in=[Call(4), "bob"]
            #     10 Call name=greet class=Thing  in=[Constant "Thing", "amy"]
            #
            # BOTH carry class_name=Thing -- it records where the method was
            # RESOLVED, not who it is called on. Input 0 is the invocant: the
            # object for an instance call, the class name itself for a class
            # call.
            #
            # Rendering `class_name->name(ALL inputs)` did two wrong things at
            # once: `$o->name` became `Thing->name($o)` -- the method called
            # on the CLASS with the instance as an argument -- and
            # `Thing->new("inst")` became `Thing->new("Thing", "inst")`,
            # passing the class twice.
            #
            # SO class_name IS NOT USED FOR THE SPELLING AT ALL. A call with
            # no class_name (an invocant in a variable, which is what
            # comp/opsubs.t holds) needs no special case: the invocant is in
            # the same place either way.
            # A CLASS CALL SOMETIMES HAS NO INPUTS AT ALL. Measured, the
            # invocant of `Thing->new` is a `Constant "Thing"` in one program
            # and absent in another -- so class_name is the FALLBACK when
            # input 0 is missing, not the primary spelling. Without an
            # invocant and without a class_name there is nothing to call the
            # method on.
            # A CONSTRUCTOR WITH NAMED PARAMS HAS NO INVOCANT INPUT. Its inputs
            # are the VALUES, paired positionally with `param_names` -- measured,
            # `Pt->new(x => 3, why => 1)` is Call(new, class=Pt,
            # param_names=[x, why]) in=[3, 1] -- so reading input 0 as the
            # invocant emitted `3->new(1)`. When every input has a name, the
            # class is the invocant and the pairs are the arguments.
            my @pn = ($f->{param_names} // [])->@*;
            if (@pn && @pn == @args && defined $f->{class_name}) {
                return sprintf('%s->%s(%s)', $f->{class_name}, $name,
                    join(', ', map { "'$pn[$_]' => $args[$_]" } 0 .. $#pn));
            }

            my $invocant;
            if (@args) { $invocant = shift @args }
            elsif (defined $f->{class_name}) {
                $invocant = $f->{class_name};
            }
            die "GAP: a method Call with no invocant and no class_name is"
              . " not yet rendered\n" unless defined $invocant;

            return sprintf('%s->%s(%s)',
                $invocant, $name, join(', ', @args));
        }

        if ($kind eq 'indirect') {
            # THE CALLEE IS INPUT 0, because it is a VALUE and cannot be a
            # name -- a code ref from a parameter, an element, a field. The
            # other three kinds all name their callee; this one is the case
            # that cannot, which is what the field distinguishes.
            #
            # Before it existed, such a call carried `dispatch_kind='direct'`
            # with the literal name 'unknown' and NO inputs, so the callee was
            # dropped and the emitted program called a sub nothing defines.
            die "GAP: an indirect Call with no callee is not yet rendered\n"
                unless @args;
            my $callee = shift @args;

            # `->` BINDS TIGHTER THAN `\`, so a callee that is an EXPRESSION
            # needs its own parens or the arrow lands inside it. Measured,
            # perl's own deparse of `\(&twice)->(21)`:
            #
            #     my $x = \&twice->(21);
            #
            # which calls `&twice` with no arguments -- the `&` form inherits
            # an empty @_ -- and then calls the RESULT as a code ref:
            #
            #     Undefined subroutine &main::0 called
            #
            # Two corpus cases died exactly that way, and it read as a missing
            # sub rather than as a precedence defect. The reference is fine on
            # its own: `\(&twice)` IS a CODE ref and `(\(&twice))->(21)` is 42.
            #
            # A SIMPLE VARIABLE NEEDS NO PARENS, and must not grow any: `$ref`,
            # `$self->{cb}` and `$h{k}` are already tighter than `->`, so
            # wrapping them would be noise in every ordinary call. The test is
            # the spelling rather than the node kind -- what matters is whether
            # `->` can bind to part of it, which is a question about the TEXT.
            # `&$ref;` HANDS ON THE CALLER'S @_, as `&name;` does; `->()`
            # would pass an empty one.
            return sprintf('&{%s}', $callee) if $f->{shares_args};
            $callee = "($callee)"
                unless $callee =~ /\A\$[\w:]+ (?: (?:->)? [\[{] .* [\]}] )* \z/x;
            return sprintf('%s->(%s)', $callee, join(', ', @args));
        }

        # `$o->$m` -- THE NAME IS INPUT 1, a value only the runtime knows.
        # Input 0 is the invocant, input 1 the method name, the rest arguments.
        # perl accepts a scalar holding a name directly in the method slot, so
        # the emission is the same shape as the source.
        #
        # Distinct from `indirect`, where input 0 is a CODE REF and there is no
        # name at all: here the name exists and is computed. Emitting this as
        # indirect produced `$o->()` and dropped the name, which died with
        # "Can't use an undefined value as a subroutine reference".
        if ($kind eq 'dynamic_method') {
            die "GAP: a dynamic method Call needs an invocant and a name\n"
                unless @args >= 2;
            my $invocant = shift @args;
            my $meth     = shift @args;
            # `->${\ EXPR}` takes a scalar ref to the name, which perl
            # accepts in the method slot for ANY expression -- verified, where
            # a bare `->$expr` only accepts a simple scalar variable and would
            # refuse a computed one.
            return sprintf('%s->${\\ %s}(%s)',
                $invocant, $meth, join(', ', @args));
        }

        die "GAP: a Call with dispatch_kind `$kind` is not yet rendered\n";
    }

    # A PATTERN'S FLAGS WITH ITS CHARSET SPELLED. The producer marks a charset
    # only when the source's was not perl's default (l, u, a, aa); unmarked is
    # /d, and saying so matters because the emission's bundle turns
    # unicode_strings on, under which an unmarked pattern is /u -- `qr/abc/`
    # stringified `(?^u:abc)` for the source's `(?^:abc)` (corpus 010, 191).
    sub _with_charset ($flags) {
        return $flags =~ /[lua]/ ? $flags : $flags . 'd';
    }

    # _plainly($id) -> an operand of an op spelled under `use integer`, itself
    # out of its scope: the graph says which of the operand's ops are under it.
    method _plainly ($id) {
        my $text = $self->_expr($id);
        return $text =~ /\A\$?\w+\z/ ? $text : "do { no integer; $text }";
    }

    method _binop ($perl_op, $l, $r) {
        return sprintf('(%s %s %s)',
            $self->_expr($l), $perl_op, $self->_expr($r));
    }

    # A Constant's Perl literal. The wire carries `value` as a string plus a
    # `const_type`, so the spelling is decided here rather than guessed from
    # the text -- "1" as a Str and 1 as an Int are different programs.
    # A Print's filehandle (already spelled, with its trailing space) and its
    # arguments.
    #
    # THE HANDLE IS OPERAND 0 WHEN THE NODE SAYS SO. `has_filehandle` is on the
    # wire precisely because operand 0 is otherwise an ordinary argument --
    # measured on comp/multiline.t, `Print(37) in=[14, 9] has_filehandle=1`
    # where 14 is the bareword glob Constant. Ignoring it printed the handle's
    # NAME to stdout and left the file empty: a program that runs and silently
    # writes nowhere.
    #
    # NO COMMA AFTER THE HANDLE. `print FH, LIST` passes the handle as a value
    # and prints to the default handle; only `print FH LIST` selects it.
    method _print_parts ($n) {
        my @in = ($n->{inputs} // [])->@*;
        return ('', map { $self->_expr($_) } @in)
            unless ($n->{fields} // {})->{has_filehandle};

        die "GAP: a Print says it has a filehandle but has no inputs\n"
            unless @in;
        my $h = shift @in;
        # A GLOB HANDLE GOES IN A BLOCK: `print *FH LIST` is not a handle,
        # `print {*FH} LIST` is.
        my $ht = $self->_expr($h);
        $ht = "{$ht}" if $ht =~ /\A\*/;
        return ("$ht ", map { $self->_expr($_) } @in);
    }

    # A DEREFERENCE IS SPELLED POSTFIX -- `EXPR->@*`, never `@{EXPR}`. Chalk's
    # grammar has no circumfix dereference; its own lib/ is written postfix.
    # Anything but a plain scalar is parenthesised, so `->` binds to all of it.
    method _postfix_deref ($sigil, $text) {
        return $text =~ /\A\$\w+\z/ ? "$text->$sigil*" : "($text)->$sigil*";
    }

    # A COMPUTED PATTERN AS PATTERN TEXT, or undef when it cannot be one.
    # The leaves of its Concat tree are written in order: a string constant
    # raw -- a pattern literal hands its backslashes to the regex engine --
    # and a plain scalar as itself, which interpolates its value. Anything a
    # pattern literal would read differently from the string is refused:
    # `$`, `@`, the \Q \E \U \L \u \l escapes, and a trailing backslash in
    # text; text after a variable that would extend it (`[`, `{`, a word
    # character, `:`, `->`); any leaf that is not a plain scalar.
    method _pattern_text ($id) {
        my @leaves = $self->_concat_leaves($id);
        my $text = '';
        for my $i (0 .. $#leaves) {
            my ($kind, $s) = $leaves[$i]->@*;
            if ($kind eq 'text') {
                return undef if $s =~ /[\$\@]|\\[QEULul]|\\\z/;
            }
            else {
                return undef unless $s =~ /\A\$(?:\w+|_\[\d+\])\z/;
                my $next = $leaves[$i + 1];
                return undef if $next && $next->[0] eq 'text'
                             && $next->[1] =~ /\A(?:[\[\{\w:]|->)/;
            }
            $text .= $s;
        }
        return $text;
    }

    # A CONCATENATION AS THE INTERPOLATED STRING THE SOURCE WROTE --
    # `"    $code\n"`, which perl compiles to one multiconcat -- or undef. The
    # same string either way to perl; chalk reads lib/ as source and its
    # generator mangled the `.` chain. Text is escaped as _constant escapes
    # it; a variable must be a plain scalar, and text after it must not
    # extend it -- `[`, `{`, a word character, `:`, `->`, or `'` (the old
    # package separator).
    method _interpolation ($id) {
        my @leaves = $self->_concat_leaves($id);
        return undef unless grep { $_->[0] eq 'var' } @leaves;
        my $text = '';
        for my $i (0 .. $#leaves) {
            my ($kind, $s) = $leaves[$i]->@*;
            if ($kind eq 'text') {
                my $c = $self->_constant({ op => 'Constant',
                    fields => { const_type => 'string', value => $s } });
                return undef unless $c =~ /\A"(.*)"\z/s;
                $text .= $1;
                next;
            }
            return undef unless $s =~ /\A\$\w+\z/;
            my $next = $leaves[$i + 1];
            return undef if $next && $next->[0] eq 'text'
                         && $next->[1] =~ /\A(?:[\[\{\w:']|->)/;
            $text .= $s;
        }
        return qq{"$text"};
    }

    method _concat_leaves ($id) {
        my $n  = $nodes->{$id} // {};
        my $op = $n->{op} // '';
        my @in = ($n->{inputs} // [])->@*;
        return map { $self->_concat_leaves($_) } @in
            if $op eq 'Concat' && @in == 2;
        my $f = $n->{fields} // {};
        return ['text', $f->{value}]
            if $op eq 'Constant' && ($f->{const_type} // '') eq 'string'
               && defined $f->{value};
        return ['var', $self->_expr($id)];
    }

    method _constant ($n) {
        my $f = $n->{fields} // {};
        my $t = $f->{const_type} // '';
        my $v = $f->{value};

        # `(undef)`, NOT BARE: as an operand the bare word takes what follows
        # as ITS operand -- `undef + 1` is undef(+1), "Can't modify constant
        # item" -- and `undef ? a : b` warns it is ambiguous. Measured on a
        # flip-flop outside a loop, whose undef start state is inlined.
        # Parenthesised rather than called: chalk's grammar reads `(undef)`
        # and not `undef()`.
        return '(undef)' if $t eq 'undef' || !defined $v;
        return $v      if $t eq 'integer' || $t eq 'number';
        if ($t eq 'string') {
            # DOUBLE-QUOTED WITH EXPLICIT ESCAPES. A single-quoted literal
            # cannot carry a newline as \n, and these constants routinely hold
            # one ("ok 1 - if eq\n"). Escape the metacharacters rather than
            # relying on the shape of the text.
            my $s = $v;
            $s =~ s/\\/\\\\/g;
            $s =~ s/"/\\"/g;
            $s =~ s/\$/\\\$/g;
            $s =~ s/\@/\\\@/g;
            $s =~ s/\n/\\n/g;
            $s =~ s/\t/\\t/g;
            $s =~ s/\r/\\r/g;
            # EVERYTHING ELSE OUTSIDE PRINTABLE ASCII BY CODE POINT: the target
            # bundle puts the source under `source::encoding "ascii"`, and a
            # raw non-ASCII character there does not compile.
            $s =~ s/([^\x20-\x7e])/sprintf('\\x{%X}', ord $1)/ge;
            return '"' . $s . '"';
        }
        # A qr// LITERAL. The producer records the compiled pattern's text, and
        # it is emitted as a pattern rather than as a string -- the two are
        # different values, and only one of them matches.
        if ($t eq 'regex') {
            # THE SAME DELIMITER RULE AS A MATCH: a pattern whose braces do
            # not balance -- corpus 098's `(?{ ... "}}" })` -- closes `qr{`
            # early.
            my ($open, $close) = _match_delimiters($v);
            return "qr$open$v$close" . _with_charset($f->{flags} // '');
        }

        # A BAREWORD FILEHANDLE, and the bareword IS the spelling. Measured on
        # comp/line_debug.t and comp/multiline.t, a `glob` Constant holds the
        # bare name and is an operand of open, close, readline and a
        # filehandle-Print -- so quoting it would open a file NAMED "TRY"
        # rather than use the handle, a program that runs and does the wrong
        # thing.
        #
        # Only a plain identifier is emitted bare: anything else is not a
        # bareword and would parse as something other than a handle.
        #
        # SPELLED AS ITS GLOB, `*TRY`, which is the same handle: the target
        # bundle turns bareword_filehandles off, and a bare `TRY` is then a
        # compile error ("Bareword filehandle not allowed", corpus 219).
        # A REFERENCE TO A CONSTANT. base/rs.t sets `$/ = \2`, the
        # record-separator form that reads fixed-size records -- measured,
        # `Constant const_type=ref value=2` read by an EntryWrite into $/.
        #
        # THE VALUE IS THE REFERENT, so the backslash is not decoration:
        # dropping it assigns the NUMBER to $/, which sets the separator to
        # that string and reads different records.
        if ($t eq 'ref') {
            # THE REFERENT NEEDS ITS OWN SPELLING. `\2` and `\"x\n"` are both
            # folded to a ref Constant holding the REFERENT, and only the
            # numeric one is legal bare. Emitted raw, a string referent became
            #
            #     open($fh, "<", \x
            #     );
            #
            # which COMPILES -- bareword `x` followed by a literal newline --
            # and opens a handle on the string "x" rather than on "x\n". A
            # wrong answer that passes a compile check, which is why the
            # corpus's in-memory handles read nothing rather than refusing.
            #
            # Numeric stays bare: `$/ = \2` reads fixed-size records, and
            # `\"2"` would set the separator to the STRING and read different
            # ones.
            return sprintf('\\%s', $v) if $v =~ /\A-?[0-9]+(?:\.[0-9]+)?\z/;
            return sprintf('\\%s',
                $self->_constant({ fields =>
                    { const_type => 'string', value => $v } }));
        }

        if ($t eq 'glob') {
            die "GAP: a glob Constant whose name is `$v` is not a bareword\n"
                unless $v =~ /\A[A-Za-z_]\w*\z/;
            return "*$v";
        }

        # A CV NAMED AS A REFERENT. `\&foo` puts the SUB where a value goes,
        # and the producer records that as a `code` Constant holding the name
        # (there is no address at compile time, so the name is the only handle
        # on which sub it is) -- the same shape a `glob` Constant has for
        # `\*STDOUT`.
        #
        # SPELLED WITH THE AMPERSAND, which is what makes it the sub rather
        # than a bareword string: the enclosing Ref renders `\` and this
        # supplies `&foo`, so the pair comes back as `\&foo`. A package-
        # qualified name is as valid here as a plain one, unlike the bareword
        # handle above, because `&` already forces the sub interpretation.
        if ($t eq 'code') {
            die "GAP: a code Constant whose name is `$v` is not a sub name\n"
                unless $v =~ /\A[A-Za-z_]\w*(?:::\w+)*\z/;
            return '&' . $v;
        }

        # PERL'S OWN BOOLEANS. `!!1` and `!!0` are the immortal true and false
        # -- builtin::is_bool says so -- where `1` and `""` print the same and
        # are not booleans. The producer records true as "1", false as "".
        if ($t eq 'boolean') {
            return $v ? '!!1' : '!!0';
        }

        die "GAP: no rule for a `$t` Constant\n";
    }
}

1;
