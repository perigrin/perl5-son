# ABOUTME: Perl compiler backend that dumps SoN IR graphs.
# ABOUTME: Usage: perl -MO=SoN file.pm (text) or perl -MO=SoN,sereal file.pm (the wire).

package B::SoN;

use v5.42.0;
use utf8;

use B qw(svref_2object);
use Scalar::Util ();
use SoN::FromOptree;
use SoN::MOP;
use SoN::MOP::ConstructGraph;
use SoN::Render::Text;
use SoN::Serialize::Sereal qw(to_sereal);
use SoN;
use SoN::IR::NodeFactory;
use SoN::IR::Graph;
use B::SoN::TypeLibrary;
use SoN::MOP::Type;

# Suppress the peephole optimizer for the duration of the target program's
# compilation. B::SoN loads via -MO=SoN at BEGIN, before the target body
# compiles, so installing the no-op rpeep here keeps element access, list
# intro, and similar in canonical, unfused form (aelem/helem/pushmark+padsv
# rather than aelemfast/multideref/padrange) -- which map directly to the IR.
# (What of rpeep the code needs to run right, FieldInfo.xs still does.)
BEGIN { SoN::OptSuppress::suppress_peep(); }

# Each file the program loads is kept past its run: its own statements are
# code of the program's (_file_graphs).
BEGIN { SoN::FileMain::keep(); }

# The keys of %main:: once this backend has loaded, before the program
# compiles: what the toolchain made there, which plain perl would not have.
# A key the program then adds is its own (%SoN::Serialize::Sereal::STASH_KEYS).
our %LOADED_KEYS = map { $_ => 1 } keys %main::;

# The files in %INC once this backend has loaded, before the program compiles:
# the compiler's own modules. A file the program's `use` or literal `require`
# then loads is followed (_followed_modules).
our %LOADED_INC = %INC;

# _followed_modules() -> { Module::Name => file } -- the modules the program
# loaded, whose subs are compiled with it (perigrin, 2026-10-31: B::SoN follows
# use/require as other languages follow imports). By the time B::SoN walks,
# perl has run every `use` and literal `require`, so %INC names them.
#
# A PRAGMA IS A SWITCH, NOT CODE: a module named in lower case (strict, lib,
# warnings, feature) is not followed (perlmodlib's convention).
#
# shortcut: a module the compiler itself had loaded (Carp, Scalar::Util) is in
# %LOADED_INC and so not followed even when the program uses it too; follow it
# when a program needs one of those compiled rather than provided.
#
# A MODULE PERL LOADS TO IMPLEMENT A BUILTIN is that builtin, which a backend
# lowers itself; the program never named it (perlvar, perlfunc): glob loads
# File::Glob, %! Errno, %+ and %- Tie::Hash::NamedCapture.
our %BUILTIN_MODULE = map { $_ => 1 } qw(File::Glob Errno Tie::Hash::NamedCapture);
our %REFUSED;    # { sub name => GAP } for every refused sub, the program's and a followed module's
our $START_UP;   # "GAP: ..." when what runs before the main line is not on the wire (_start_up_refusal)
our %START_UP_PKGS;   # packages a followed module's file-level code stores into: their variables are start state too
our %FILE_GRAPHS;     # a followed module's file => the key its own statements' graph has in %graphs until it joins the phase blocks
our $FOLLOWED;   # set at CHECK, before the walk can load anything (B::Op_private)
sub _followed_modules {
    return $FOLLOWED if $FOLLOWED;
    my %m;
    for my $key ( keys %INC ) {
        # A .pl FILE THE PROGRAM REQUIRED (perl's t/test.pl) is followed as a
        # module is, by its path: its subs are the program's library.
        if ( !exists $LOADED_INC{$key} && $key =~ /\.pl\z/ && defined $INC{$key} && !ref $INC{$key} ) {
            $m{$key} = $INC{$key};
            next;
        }
        next if exists $LOADED_INC{$key} || $key !~ /\.pm\z/;
        ( my $name = $key ) =~ s{\.pm\z}{};
        $name =~ s{/}{::}g;
        next if $name =~ /\A[a-z]/ || $BUILTIN_MODULE{$name};
        my $file = $INC{$key};
        $m{$name} = $file if defined $file && !ref $file;
    }
    # A MODULE THE COMPILER HAD ALREADY LOADED (Carp, Exporter) is in
    # %LOADED_INC, so the delta misses it: follow it when a `use` in the
    # program or in a followed file names it.
    # shortcut: such a module's own `use`s ran before B::SoN saved BEGIN
    # blocks, so what it loads in turn is followed only if named elsewhere.
    my %ours = ( _compilation_file() => 1, map { $_ => 1 } values %m );
    my $begins = B::begin_av();
    for my $cv ( ref($begins) && $begins->isa('B::AV') ? $begins->ARRAY : () ) {
        next unless ref($cv) && $cv->isa('B::CV') && $ours{ eval { $cv->FILE } // '' };
        for my $key ( _required_files($cv) ) {
            next unless exists $LOADED_INC{$key} && $key =~ /\.pm\z/;
            ( my $name = $key ) =~ s{\.pm\z}{};
            $name =~ s{/}{::}g;
            next if $name =~ /\A[a-z]/ || $BUILTIN_MODULE{$name}
                 || $name =~ /\A(?:B|O|SoN)(?:::|\z)/;   # the compiler itself
            my $file = $INC{$key};
            $m{$name} = $file if defined $file && !ref $file;
        }
    }
    return \%m;
}

# _recompile_preloaded(\%modules): a followed module the compiler had loaded
# before B::SoN (Carp, Exporter) was compiled with perl's peephole optimizer
# on -- multideref, padrange, aelemfast, ops the walk does not take (Carp's
# trusts: "Stack underflow"). Compiled again here, peep suppressed as for every
# other file, its subs are the canonical ops. Not a module that loads XS of its own,
# which would bootstrap again.
sub _recompile_preloaded {
    my ($mods) = @_;
    for my $name ( sort keys %$mods ) {
        ( my $key = $name ) =~ s{::}{/}g;
        next unless exists $LOADED_INC{"$key.pm"};
        my $src = do { open my $fh, '<', $mods->{$name} or next; local $/; <$fh> };
        next if $src =~ /\b(?:XSLoader|DynaLoader|bootstrap)\b/;   # (its own XS; aliased core XS is fine)
        local $SIG{__WARN__} = sub { };   # (each sub is redefined)
        local $@;
        do $mods->{$name};
        die "B::SoN: compiling $mods->{$name} again: $@" if $@;
    }
}

# _required_files($cv) -> the files a `require` of a constant names in this
# CV's own ops ("Carp.pm": a `use Carp` is a BEGIN of that require).
# The walk follows op_next, which CYCLES: a loop with no condition (`while (1)`,
# `for (...; ; ...)`, as in Math::BigInt::Calc's BEGIN) leaves only by `last`,
# through the loop's lastop, so its chain comes back round. It stops at an op
# it has seen; a chain with no cycle is walked exactly as before.
sub _required_files {
    my ($cv) = @_;
    my ( @files, %seen );
    for ( my $op = eval { $cv->START }; $op && $$op && !$seen{$$op}++; $op = eval { $op->next } ) {
        next unless $op->name eq 'require';
        my $k = eval { $op->first } or next;
        next unless $$k && $k->name eq 'const';
        my $sv = eval { $k->sv };
        $sv = eval { $cv->PADLIST->ARRAYelt(1)->ARRAYelt( $k->targ ) } unless $sv && $$sv;
        my $pv = eval { $sv->PV };
        push @files, $pv if defined $pv;
    }
    return @files;
}

# _graph_modules(\%graphs) -> { graph name => module } for the subs that came
# from a followed module: an emitter loads that module rather than re-emitting
# its subs, which a backend that compiles the whole program still reads.
sub _graph_modules {
    my ($graphs) = @_;
    my %m;
    no strict 'refs';
    for my $key ( keys %$graphs ) {
        # A BODY LIFTED FROM A SUB (an anon sub, a sort comparator, an s///e
        # replacement) is keyed under that sub's name: it is that sub's file's.
        ( my $name = $key ) =~ s/::__(?:ANON|SORTCMP|SUBSTREPL)__:.*\z//s;
        my ( $pkg, $sub ) = $name =~ /\A(.+)::(\w+)\z/ or next;
        my $glob = ${"${pkg}::"}{$sub} // next;
        my $gv = eval { svref_2object( \$glob ) };
        next unless $gv && $gv->isa('B::GV');
        my $cv = eval { $gv->CV };
        next unless $cv && $$cv && !$cv->isa('B::SPECIAL');
        my $mod = _cv_module($cv);
        $m{$key} = $mod if defined $mod;
    }
    return \%m;
}

# XS WHILE THE PROGRAM COMPILES (perigrin, 2026-11-08: PerlOnJava's model).
# B::SoN compiles Perl, not C. A module that loads its XS inside an eval of its
# own has a pure-Perl fallback (Data::Dumper sets $Useperl): the load dies with
# PerlOnJava's wording, the fallback loads, and that is what is followed. A
# bare load has no fallback: it loads, and a call into it carries `xs` on the
# wire, which a backend refuses by name.
my %XS_REAL;
sub _xs_loads_die_in_an_eval {
    require XSLoader;
    require DynaLoader;
    no strict 'refs';
    no warnings 'redefine';
    for my $name (qw(XSLoader::load DynaLoader::bootstrap)) {
        my $real = $XS_REAL{$name} //= \&{$name};
        *{$name} = sub {
            my $module = $_[0] // caller;
            die "Can't load loadable object for module $module: B::SoN compiles Perl, not XS\n"
                if _in_a_fallback_eval();
            goto &$real;
        };
    }
}

# Driven by O, B::SoN loads before the program compiles: install them now.
_xs_loads_die_in_an_eval() if $INC{'O.pm'};

sub _xs_loads_restored {
    no strict 'refs';
    no warnings 'redefine';
    *{$_} = $XS_REAL{$_} for keys %XS_REAL;
}

# Is the XS load inside an eval of the loading module's own -- an eval frame
# met before the require that is loading that module?
sub _in_a_fallback_eval {
    for ( my $i = 2; my @f = caller $i; $i++ ) {
        next unless $f[3] eq '(eval)';
        return $f[7] ? 0 : 1;   # [7] is_require: reached the module's require first
    }
    return 0;
}

# _make_package_filter(\%include, \@exclude_prefixes) -> coderef
#
# One predicate answering "emit this package?". An INCLUDE list, when
# non-empty, is authoritative and exact -- preserving package=NAME's existing
# meaning exactly. Otherwise every package is emitted except those under an
# excluded prefix.
#
# Both may be given: the include list narrows first, then exclusions subtract.
# That combination is unusual but well-defined, and it keeps the two options
# from needing to know about each other at the call sites.
sub _make_package_filter {
    my ( $include, $exclude ) = @_;
    my @prefixes = @$exclude;
    my $has_include = %$include ? 1 : 0;

    return sub {
        my ($pkg) = @_;
        return 0 if $has_include && !exists $include->{$pkg};
        for my $prefix (@prefixes) {
            return 0 if rindex( $pkg, $prefix, 0 ) == 0;
        }
        return 1;
    };
}

# _emit_package($filter, $pkg) -> bool
#
# The single question every filter site asks. A filter of undef means no
# filtering was requested, so everything is emitted.
sub _emit_package {
    my ( $filter, $pkg ) = @_;
    return 1 unless $filter;
    return $filter->($pkg) ? 1 : 0;
}

# compile(\@opts) — called by O.pm; returns a CODE ref that O.pm invokes
# after the program has been compiled and the full optree is available.
sub compile {
    # O calls this at CHECK: the program has compiled, its XS loads are done.
    # Unless it has not: perl runs CHECK after a parse that reported errors
    # ("had compilation errors"), and its failure status is in $? (tk45).
    # shortcut: a BEGIN whose system() failed also leaves $? set and is refused; key on the parser's error count if that shows up.
    # `partial` is the verifier's: it checks what compiled (chalk's Node/*.pm
    # do not compile alone) and runs nothing.
    die "B::SoN: perl reports compilation errors; no wire for a program that does not compile\n"
        if $? && !grep { $_ eq 'partial' } @_;
    _xs_loads_restored();
    my @opts   = @_;
    my $format = 'text';
    $format    = 'sereal' if grep { $_ eq 'sereal' } @opts;
    # THE WIRE IS VERSION 2 (docs/plans/2026-11-20-wire-v2.md, stage 6). `wire=2`
    # names it and changes nothing; any other `wire=` asks for a wire this
    # producer no longer writes, and is refused rather than answered with v2.
    for my $w ( map { /\Awire=(.*)\z/ ? $1 : () } @opts ) {
        die "B::SoN: wire=$w: the wire is version 2 (wire v1 is gone)\n" unless $w eq '2';
    }

    # Two filters, and the difference is which way they fail.
    #
    # package=NAME is INCLUSION, exact match, multiple allowed. It emits only
    # what it is told about, which is right for a caller that KNOWS its input's
    # shape -- a corpus case whose classes are parsed out of the source. It is
    # wrong for a caller consuming arbitrary real files: anything it was not
    # told about vanishes silently, and a call into the vanished package then
    # arrives with no resolved callee and no return type, GAPping downstream
    # with a message that names the wrong layer.
    #
    # not_package=PREFIX is EXCLUSION, prefix match, multiple allowed. It emits
    # everything except the named trees. It fails toward NOISE (an
    # unanticipated internal leaks into the wire) rather than toward SILENCE
    # (an unanticipated user package disappears), which is the right direction
    # when the input's shape is not known in advance.
    #
    # PREFIX rather than exact, because the use case is "drop the SoN:: tree"
    # -- ~90 classes -- and enumerating them is not maintainable. Exclusion
    # also catches namespaces no source scan would find: perl's own
    # t/base/lex.t creates `xyz` via `sub xyz::foo {...}` with no `package`
    # statement anywhere.
    my ( %pkg_filter, @pkg_exclude );
    for my $opt (@opts) {
        if    ( $opt =~ /^package=(.+)$/ )     { $pkg_filter{$1} = 1 }
        elsif ( $opt =~ /^not_package=(.+)$/ ) { push @pkg_exclude, $1 }
    }

    # Resolved to ONE predicate so the three call sites stay a single question
    # ("emit this package?") rather than growing a second one. undef means
    # emit everything, preserving the no-filter path exactly.
    my $filter;
    if ( %pkg_filter || @pkg_exclude ) {
        $filter = _make_package_filter( \%pkg_filter, \@pkg_exclude );
    }

    return sub {
        # HOW PERL RUNS THE PROGRAM'S WARNINGS, read before anything here runs:
        # -w (or $^W set at compile time), -W, -X -- PL_dowarn's G_WARN_ON,
        # G_WARN_ALL_ON and G_WARN_ALL_OFF. A __WARN__ handler is called for
        # perl's own warnings, and outside a `use warnings` this decides
        # whether there are any.
        my $dowarn = B::dowarn();
        my %switch = ( on => $dowarn & 1, all_on => $dowarn & 2, all_off => $dowarn & 4 );
        # ...and these its modules, taken before the walk loads its own.
        local $FOLLOWED = _followed_modules();
        _recompile_preloaded($FOLLOWED);
        local %REFUSED;
        local $START_UP;
        local %START_UP_PKGS;
        local %FILE_GRAPHS;
        # At CHECK the program has compiled: these are its keys, imports and all.
        local %SoN::Serialize::Sereal::STASH_KEYS =
            map { $_ => ( $LOADED_KEYS{$_} ? undef : 1 ) } keys %main::;
        my ( $graphs, $classes, $phases ) = _translate_program($filter);
        # A REFUSAL STOPS THE COMPILE (perigrin, 2026-12-24): each was named on
        # stderr as it was met, and a wire without them would hide a T1 bug.
        warn "B::SoN: $START_UP\n" if defined $START_UP;
        if ( my $n = keys(%REFUSED) + defined $START_UP ) { die "B::SoN: no wire: $n refused\n" }

        if ( $format eq 'sereal' ) {
            my $mods = _followed_modules();
            # (WHICH SUBS CODE THE WIRE CANNOT SEE MAY CALL -- a code value, a
            # dynamic method -- for the promotion pass's P2: such a sub may be
            # handed places by no call on the wire)
            local %SoN::Promote::CALLED_UNKNOWN = map {
                my $name = $_;
                no strict 'refs';
                ( $name => ( $name =~ /__ANON__|__PROGRAM__|__SORTCMP__|__FILE__/ || !defined &{$name} ) ? 1
                    : SoN::FromOptree::ModSets::may_be_called_unknown( B::svref_2object( \&{$name} ) ) ? 1 : 0 )
            } keys %$graphs;
            binmode STDOUT;
            print to_sereal( $graphs, $classes, _data_section(),
                $phases,
                [ map { { name => $_, file => $mods->{$_} } } sort keys %$mods ],
                _graph_modules($graphs), \%switch );
            # (tools/alias-fastpath.pl: how often the alias fast path held;
            # shortcut: a sub walked again inside one translation counts twice)
            print STDERR 'ALIAS_STATS ' . do { my %st = ( %SoN::FromOptree::ALIAS_STATS, %SoN::Promote::STATS ); join( ' ', map { "$_=$st{$_}" } sort keys %st ) } . "\n"
                if $ENV{SON_ALIAS_STATS};
        }
        else {
            for my $name ( sort keys $graphs->%* ) {
                print "=== $name ===\n";
                my $renderer = SoN::Render::Text->new();
                print $renderer->render( $graphs->{$name} );
                print "\n";
            }
        }
    };
}

# _translate_program($filter) -> ($graphs, $classes, $phase_blocks): the
# whole wire, translated once.
#
# WHICH PACKAGE SCALARS ARE WRITTEN decides how every graph reads them
# (FromOptree's _package_scalars_written), and some writers are met only as
# the walk goes: a class the program calls from a file that is not followed,
# an ADJUST block. Until branch single-walk a graph translated before such a
# writer was read sent this round the whole program again (the settle pass).
# Now a scalar of a package the first scan did not read whole is taken as
# written, and a writer of any other met late is refused by name
# (_scan_run_set_cv): every sub is walked once (clause 3).
# overload_table() -> ({ package => { key => method name } }, $why): each
# package's own handlers by METHOD NAME -- the `(key` glob of its stash whose
# CODE is overload::nil and whose SCALAR holds the name, overload.pm's record --
# and why the program is refused (a key the wire does not lower, fallback =>
# 0), or undef. A code handler is not here. Read once, after BEGIN.
my %OV_LOWERED = map { $_ => 1 } ( '+', '-', '*', '""', '0+' );
my @OV_TABLE;
# (the packages whose fallback is true; whether some package has none)
our ( %FALLBACK, $NO_FALLBACK );
sub overload_table {
    return @OV_TABLE if @OV_TABLE;
    require overload;
    no strict 'refs';
    my ( %t, $why );
    my @todo = ('main::');
    my %seen;
    while ( defined( my $st = shift @todo ) ) {
        next if $seen{$st}++;
        my $pkg = $st eq 'main::' ? 'main' : $st =~ s/::\z//r;
        my $stash = \%{$st};
        for my $k ( keys %$stash ) {
            if ( $k =~ /::\z/ && $k ne 'main::' ) { push @todo, ( $st eq 'main::' ? '' : $st ) . $k; next }
            next unless $k =~ /\A\((.+)\z/s;
            my $key = $1;
            next if $key eq '(' || $key eq ')';   # (`((` marks it overloaded, `()` keeps fallback)
            my $g = $stash->{$k};
            next unless ref( \$g ) eq 'GLOB' && ( *$g{CODE} // 0 ) == \&overload::nil && defined ${ *$g{SCALAR} };
            $t{$pkg}{$key} = ${ *$g{SCALAR} };
            $why //= "of `$key` by method name (in $pkg)" unless $OV_LOWERED{$key};
        }
        if ( $t{$pkg} ) {
            my $fb = $stash->{'()'};
            my $v = ref( \$fb ) eq 'GLOB' ? ${ *$fb{SCALAR} } : undef;
            $why //= "with fallback => 0 (in $pkg)" if defined $v && !$v;
            # (`fallback => 1`: an op with no handler is perl's plain op, its
            # conversions the class's; undef: perl dies where none is found)
            $FALLBACK{$pkg} = 1 if $v;
            $NO_FALLBACK = 1 unless $v;
        }
    }
    return @OV_TABLE = ( \%t, $why );
}

sub _translate_program {
    my ($filter) = @_;
    local $SoN::FromOptree::FILE_SHARED = {};
    local $SoN::IR::Graph::KEPT;    # (kept from where the graphs are finished on)
    my ( $graphs, $classes ) = _discover_and_translate($filter);
    # OPERATOR OVERLOADING BY METHOD NAME rides with its class (audit 8 R25,
    # docs/research/2026-12-05-wire-overload-by-method-name.md): the table, and
    # the walk made `+ - *` of what may be an object an overload_binop. A key
    # not lowered, or fallback => 0, refuses the program by name.
    my ( $table, $why ) = overload_table();
    if ( defined $why ) {
        my $g = 'main::__PROGRAM__';
        delete $graphs->{$g};
        $REFUSED{$g} = "GAP: operator overloading $why is not yet lowered";
        warn "B::SoN: skipped $g: $REFUSED{$g}\n";
    }
    else {
        for ( grep { $classes->{$_} } keys %$table ) {
            $classes->{$_}{overloads} = $table->{$_};
            $classes->{$_}{overload_fallback} = !!1 if $FALLBACK{$_};
        }
    }
    my $phases = _phase_blocks($graphs);
    _start_up_refusal( $graphs, $phases );    # (before the start state joins the BEGIN blocks)
    _module_start_state( $graphs, $phases );
    return ( $graphs, $classes, $phases );
}

# _start_up_refusal(\%graphs, \@phase_blocks) -- WHAT RUNS BEFORE THE MAIN
# LINE AND IS NOT ON THE WIRE refuses the program, by name (third final audit,
# N9): the GAP goes on the wire as `start_up`. The wire starts the main
# line from the program's BEGIN and END blocks and a followed module's
# package data as it stood at CHECK (_module_start_state). That is exact
# for plain data and nothing else:
#
#   - an INIT or CHECK block, of the program or a followed module, and a
#     followed module's END block: they run, and are not on the wire;
#   - a followed module's file-level code with an effect of its own --
#     output, a die or an exit, a store into another package's variable --
#     or an import of its own that stores into another package: whether or
#     not the program reads the module, it ran at `use` time;
#   - a followed module the wire reads (a sub on it, a variable a graph
#     names) whose file-level code is anything beyond plain `our`
#     assignments of literals: a file lexical its subs close over, a
#     reference two variables share, state built by code (B::SoN::StartUp
#     compiles the file again to see its main line, which perl has freed);
#   - a BEGIN block of the program that calls a followed module's sub: it
#     runs before the start state the wire sets.
sub _start_up_refusal {
    my ( $graphs, $phases ) = @_;
    return unless $graphs->{'main::__PROGRAM__'};
    my $mods  = _followed_modules();
    my %file  = map { $mods->{$_} => $_ } keys %$mods;
    my $prog  = _compilation_file();
    my $why;
    BLOCK: for my $p ( [ 'INIT', B::init_av() ], [ 'CHECK', B::check_av() ], [ 'END', B::end_av() ] ) {
        my ( $kind, $av ) = @$p;
        for my $cv ( ref($av) && $av->isa('B::AV') ? $av->ARRAY : () ) {
            my $f = eval { $cv->FILE } // next;
            next unless $file{$f} || ( $kind ne 'END' && $f eq $prog );
            $why = $file{$f} ? "a followed module's $kind block ($file{$f})" : "an $kind block of the program";
            $why =~ s/\Aan CHECK/a CHECK/;
            last BLOCK;
        }
    }
    # (what the program reads of a module: a sub of it the program reaches
    # by its calls, a variable a reached graph names)
    my $gm = _graph_modules($graphs);
    my %named;    # the name after the last `::` -> graphs
    push $named{ s/\A.*:://sr }->@*, $_ for keys %$graphs;
    my %reads;
    my @q = ( $graphs->{'main::__PROGRAM__'}, map { $_->[1] } @$phases );
    my %seen;
    while ( my $g = shift @q ) {
        next if $seen{ Scalar::Util::refaddr($g) }++;
        for my $n ( $g->nodes->@* ) {
            next unless ref $n;
            if ( $n->isa('SoN::IR::Node::EntryDef') ) {
                my $pkg = eval { $n->package } // next;
                $reads{$pkg} = 1 if $pkg ne 'main' && $mods->{$pkg};
            }
            # (an anon sub's body runs where it is called: `subtest x => sub { M::f() }`)
            elsif ( $n->isa('SoN::IR::Node::AnonSub') ) {
                # (exists: grep's aliasing would vivify a missing key, a refused body)
                my $name = $n->name;
                push @q, grep { defined } $n->graph, ( defined $name && exists $graphs->{$name} ? $graphs->{$name} : () );
            }
            elsif ( $n->isa('SoN::IR::Node::Call') && ( $n->dispatch_kind // '' ) ne 'builtin' ) {
                my $name = $n->name // next;
                # (a method by its name, any class's -- but `import`, which a
                # class of the program's own may define and call by hand)
                next if $name =~ /\A(?:un)?import\z/;
                my @hit = ( $named{ $name =~ s/\A.*:://sr } // [] )->@*;
                @hit = grep { $_ eq $name || /::\Q$name\E\z/ } @hit if $name =~ /:/;
                for my $h (@hit) { $reads{ $gm->{$h} } = 1 if defined $gm->{$h}; push @q, $graphs->{$h} }
            }
        }
    }
    no strict 'refs';
    _ask_start_up( grep { defined && !$FILE_GRAPHS{$_} && -f && /\.pm\z/ } @$mods{ sort keys %$mods } ) unless $why;
    for my $m ( sort keys %$mods ) {
        last if $why;
        my $f = $mods->{$m};
        next unless defined $f && -f $f && $f =~ /\.pm\z/;
        my @seen = $FILE_GRAPHS{$f} ? () : _start_up_of($f);
        # (A STORE INTO ANOTHER PACKAGE'S VARIABLE is state the start state
        # reads at CHECK, as a followed module's own is -- `$Test::Builder::Level
        # = 1` in Test::Chalk -- but for the program's package, main, whose
        # variables its own main line sets.)
        for ( grep { /\Aeffect store-into-(.+)\z/s && $1 ne 'main' } @seen ) {
            $START_UP_PKGS{ s/\Aeffect store-into-//r } = 1;
        }
        @seen = grep { !( /\Aeffect store-into-(.+)\z/s && $1 ne 'main' ) } @seen;
        my ($effect) = grep { /\Aeffect / } @seen;
        my ($code)   = grep { /\Acode / } @seen;
        $why = "a followed module's file-level code ($m: " . ( $effect =~ s/\Aeffect //r ) . ')' if $effect;
        $why //= "a followed module's file-level code beyond plain `our` data ($m: " . ( $code =~ s/\Acode //r ) . ')'
            if $code && $reads{$m};
        # (its own import: a store into another package, a call's caller's)
        for my $sub (qw(import unimport)) {
            last if $why;
            my $cv = eval { B::svref_2object( \&{"${m}::$sub"} ) } or next;
            next unless $$cv && !$cv->isa('B::SPECIAL') && ( eval { $cv->FILE } // '' ) eq $f && ${ $cv->ROOT };
            $why = "the $sub of a followed module ($m) storing into another package"
                if grep { $_->[0] eq 'store' && $_->[1] ne $m && !$mods->{ $_->[1] } } _foreign_stores($cv);
        }
    }
    unless ($why) {
        for my $b ( grep { $_->[0] eq 'BEGIN' } @$phases ) {
            for my $n ( $b->[1]->nodes('Call')->@* ) {
                next unless ( $n->dispatch_kind // '' ) eq 'direct';
                my ( $pkg, $sub ) = ( $n->name // '' ) =~ /\A(.+)::(\w+)\z/ or next;
                next if $sub =~ /\A(?:un)?import\z/ || !$mods->{$pkg} || $FILE_GRAPHS{ $mods->{$pkg} };    # (its file's code is before it)
                $why = "a BEGIN block of the program calling a followed module's sub ($pkg\::$sub)";
                last;
            }
            last if $why;
        }
    }
    return unless $why;
    # (ON THE WIRE, not a skipped graph: a consumer that runs the program
    # from the wire refuses it; the deparser's output `use`s the modules, and
    # perl runs them)
    $START_UP = "GAP: $why runs before the main line and is not on the wire -- not yet lowered";
    return;
}

# _start_up_of($file) -> what a followed module's file-level code does beyond
# plain package data (B::SoN::StartUp's lines), compiled again in a child.
my %START_UP_OF;
sub _start_up_of {
    my ($file) = @_;
    _ask_start_up($file);
    return $START_UP_OF{$file}->@*;
}

# _ask_start_up(@files) -> asks it of each not asked yet, four children at a time.
sub _ask_start_up {
    my @files = grep { !$START_UP_OF{$_} } @_;
    local $ENV{PERL5LIB} = join ':', grep { !ref } @INC;
    while ( my @four = splice @files, 0, 4 ) {
        my @out = map { my $h; open( $h, '-|', qq{"$^X" -MO=-q,SoN::StartUp "$_" 2>/dev/null} ) ? $h : undef } @four;
        for my $i ( 0 .. $#four ) {
            my @lines = $out[$i] ? readline( $out[$i] ) : ();
            chomp @lines;
            $START_UP_OF{ $four[$i] } = [ map { s/\ASTARTUP //r } grep { /\ASTARTUP / } @lines ];
        }
    }
    return;
}

# _foreign_stores($cv) -> [ 'store', package ] for each package scalar,
# array or hash $cv's ops store by name.
sub _foreign_stores {
    my ($cv) = @_;
    my @out;
    my @q = ( $cv->ROOT );
    while ( my $o = shift @q ) {
        next unless ref($o) && $$o;
        if ( $o->name =~ /\A(?:gv|gvsv)\z/ ) {
            my $gv = eval { $o->isa('B::PADOP') ? ( $cv->PADLIST->ARRAYelt(1)->ARRAY )[ $o->padix ] : $o->gv };
            # (its place: the ex-rv2sv over a gvsv, the rv2Xv over a gv)
            my $place = eval { $o->parent };
            $place = $o if $o->name eq 'gvsv' && !( $place && $$place && $place->name eq 'null' );
            # (a variable of a name: `@_` and `$_` are main's by spelling, the
            # call's and the topic; a `local` saves and puts back)
            push @out, [ 'store', eval { $gv->STASH->NAME } // '' ]
                if $gv && $place && $$place && ( ( $o->flags | $place->flags ) & B::OPf_MOD() )
                && ( eval { $gv->NAME } // '' ) =~ /\A[A-Za-z]/ && !( ( $o->private | $place->private ) & B::OPpLVAL_INTRO() );
        }
        if ( $o->flags & B::OPf_KIDS() ) { for ( my $k = $o->first; $k && $$k; $k = $k->sibling ) { push @q, $k } }
    }
    return @out;
}

# _module_start_state(\%graphs, \@phase_blocks) -- A FOLLOWED MODULE'S FILE RAN
# AT `use` TIME (audit 2, K9): `our $n = 1` in ZUp.pm set $ZUp::n before the
# program began, and perl freed that code. Its effect is read here, at CHECK,
# for every package variable of a followed module some graph names, and put on
# the wire as a BEGIN block of plain stores, AFTER the program's own BEGIN
# blocks: the state read here is the state after them, so what they wrote is
# in it, and it is what the program's main line starts from. A value a store
# of a literal cannot say -- an object, code, a glob, a cycle -- is refused by
# name in each graph that names it, and so is a variable a program BEGIN block
# reads by name (it ran, in perl, before the state read here was final).
# shortcut: a sub a BEGIN block calls (a followed module's import) that reads
# one reads it as the wire has it then, unset; upgrade when one is seen
# printing or dying by it.
sub _module_start_state {
    my ( $graphs, $phases ) = @_;
    no strict 'refs';
    my %named;    # "sigil pkg name" => [ graph names ]
    for my $g ( sort keys %$graphs ) {
        for my $n ( $graphs->{$g}->nodes('EntryDef')->@* ) {
            my ( $pkg, $sym, $sig ) = map { scalar eval { $n->$_ } } qw(package symbol sigil);
            next unless defined $pkg && defined $sym && $pkg ne 'main' && $sym =~ /\A\w+\z/;
            next unless _stash_is_followed( $pkg, \%{"${pkg}::"} ) || $START_UP_PKGS{$pkg};
            next if $FILE_GRAPHS{ _followed_modules()->{$pkg} // '' } || !grep { !$FILE_GRAPHS{$_} } values _followed_modules()->%*;    # (its file's code sets it)
            my $k = join ' ', $sig // '$', $pkg, $sym;
            push $named{$k}->@*, $g unless grep { $_ eq $g } ( $named{$k} // [] )->@*;
        }
    }
    # (a literal for a plain value: a string, a number, undef, and arrays and
    # hashes of them; undef for anything else)
    my $lit;
    $lit = sub ( $v, $depth ) {
        return undef if $depth > 32;
        if ( !ref $v ) {
            return 'undef' unless defined $v;
            my $f = B::svref_2object( \$v )->FLAGS;
            return $f & B::SVf_POK ? B::perlstring($v) : $f & B::SVf_IOK ? int($v) : $f & B::SVf_NOK ? sprintf( '%.17g', $v ) : undef;
        }
        return undef if Scalar::Util::blessed($v);
        # (a reference to a plain value -- POSIX's `bsearch => \'not supplied'`)
        if ( ref $v eq 'SCALAR' ) {
            return undef if ref $$v;
            my $e = $lit->( $$v, $depth + 1 ) // return undef;
            return "\\($e)";
        }
        if ( ref $v eq 'ARRAY' ) {
            my @e;
            for (@$v) { push @e, $lit->( $_, $depth + 1 ) // return undef }
            return '[' . join( ',', @e ) . ']';
        }
        if ( ref $v eq 'HASH' ) {
            my @e;
            for ( sort keys %$v ) { push @e, B::perlstring($_) . '=>' . ( $lit->( $v->{$_}, $depth + 1 ) // return undef ) }
            return '{' . join( ',', @e ) . '}';
        }
        return undef;
    };
    my ( @lines, %refuse );
    # A PACKAGE SCALAR WITH TWO NAMES, OR TIED, AT CHECK (audit 3, N12): `use
    # English` aliases $PROGRAM_NAME to $0 by a glob, an exporter shares one
    # scalar between two packages, `use Env` ties $HOME to %ENV. The wire
    # names each by its own name, and a tie's FETCH is not on it: refused by
    # name in each graph that names one (`$PROGRAM_NAME` read "" for "-e").
    {
        my %seen;
        # (each scalar the wire names, by the SV it is: an import shares one
        # SV between two names, refused only where the wire names both --
        # `$TODO` a test imports and its module reads by a name made at run
        # time is one name on the wire)
        my %names_of;
        for my $g ( keys %$graphs ) {
            for my $n ( grep { ( eval { $_->sigil } // '' ) eq '$' } $graphs->{$g}->nodes('EntryDef')->@* ) {
                my ( $pkg, $sym ) = map { scalar eval { $n->$_ } } qw(package symbol);
                next unless defined $pkg && defined $sym && $sym =~ /\A[A-Za-z_]\w*\z/;
                my $stash = \%{"${pkg}::"};
                next unless exists $stash->{$sym};
                my $gv = B::svref_2object( \$stash->{$sym} );
                next unless $gv->isa('B::GV');
                my $sv = $gv->SV;
                $names_of{ $$sv }{"$pkg\0$sym"} = 1 if $sv && $$sv;
            }
        }
        for my $g ( sort keys %$graphs ) {
            for my $n ( $graphs->{$g}->nodes('EntryDef')->@* ) {
                next unless ( eval { $n->sigil } // '' ) eq '$';
                my ( $pkg, $sym ) = map { scalar eval { $n->$_ } } qw(package symbol);
                next unless defined $pkg && defined $sym && length $sym;
                my $why = $seen{"$pkg\0$sym"} //= do {
                    my $stash = \%{"${pkg}::"};
                    my $gv = exists $stash->{$sym} ? B::svref_2object( \$stash->{$sym} ) : undef;
                    my $w = '';
                    if ( $gv && $gv->isa('B::GV') ) {
                        my $sv = $gv->SV;
                        my $tied = 0;
                        for ( my $mg = $sv && $$sv ? eval { $sv->MAGIC } : undef; $mg; $mg = $mg->MOREMAGIC ) { $tied = 1 if $mg->TYPE eq 'q' }
                        $w = $tied ? "\$${pkg}::$sym is tied (use Env, a tie at compile time)"
                           : $gv->GvREFCNT > 1 && $sym =~ /\A[A-Za-z_]\w*\z/ && $sym ne 'ARGV' ? "\$${pkg}::$sym is another variable's name too (a glob alias: use English)"
                           : $sv && $$sv && $sv->REFCNT > 1 && $sym =~ /\A[A-Za-z_]\w*\z/ && keys( ( $names_of{$$sv} // {} )->%* ) > 1 ? "\$${pkg}::$sym is one scalar with another package's (an import)"
                           : '';
                    }
                    $w;
                };
                next unless length $why;
                next if exists $REFUSED{$g};
                delete $graphs->{$g};
                $REFUSED{$g} = "GAP: a package scalar with two names or a tie at compile time ($why) is not yet lowered -- the wire names each by its own name";
                warn "B::SoN: skipped $g: $REFUSED{$g}\n";
                last;
            }
        }
    }
    for my $k ( sort keys %named ) {
        my ( $sig, $pkg, $sym ) = split / /, $k;
        my $full = "${pkg}::$sym";
        if ( $sig eq '$' ) {
            my $v = ${$full};
            next unless defined $v;
            my $l = ref $v ? $lit->( $v, 0 ) : do {
                my $f = B::svref_2object( \${$full} )->FLAGS;
                $f & B::SVf_POK ? B::perlstring($v) : $f & B::SVf_IOK ? int($v) : $f & B::SVf_NOK ? sprintf( '%.17g', $v ) : undef;
            };
            if ( defined $l ) { push @lines, [ $k, "\$$full = $l;" ] } else { $refuse{$k} = "\$$full" }
        }
        elsif ( $sig eq '@' ) {
            next unless @{$full};
            my $l = $lit->( \@{$full}, 0 );
            if ( defined $l ) { push @lines, [ $k, "\@$full = (" . substr( $l, 1, -1 ) . ");" ] } else { $refuse{$k} = "\@$full" }
        }
        elsif ( $sig eq '%' ) {
            next unless %{$full};
            my $l = $lit->( \%{$full}, 0 );
            if ( defined $l ) { push @lines, [ $k, "\%$full = (" . substr( $l, 1, -1 ) . ");" ] } else { $refuse{$k} = "\%$full" }
        }
    }
    # (a variable a program BEGIN block reads or writes by name)
    my %init = map { $_->[0] => 1 } @lines;
    for my $b ( grep { $_->[0] eq 'BEGIN' } @$phases ) {
        my %target = map { ( Scalar::Util::refaddr( $_->inputs->[0] ) => 1 ) }
            $b->[1]->nodes('EntryWrite')->@*;
        for my $n ( $b->[1]->nodes('EntryDef')->@* ) {
            next unless !$target{ Scalar::Util::refaddr($n) };
            my $k = join ' ', $n->sigil // '$', $n->package // '', $n->symbol // '';
            $refuse{$k} = ( $k =~ s/\A(\S) (\S+) (\S+)\z/$1$2::$3/r ) . ', read by a BEGIN block of the program' if $init{$k};
        }
    }
    @lines = grep { !$refuse{ $_->[0] } } @lines;
    for my $k ( sort keys %refuse ) {
        for my $g ( $named{$k}->@* ) {
            next if exists $REFUSED{$g};
            delete $graphs->{$g};
            $REFUSED{$g} = "GAP: a followed module's package variable its file-level code set ($refuse{$k}) is not yet lowered"
              . " -- the module's file runs at `use` time and is not on the wire";
            warn "B::SoN: skipped $g: $REFUSED{$g}\n";
        }
    }
    # (after the program's BEGIN blocks, before its END blocks)
    my $at = 0;
    $at++ while $at < @$phases && $phases->[$at][0] eq 'BEGIN';
    for my $graph ( _module_file_lexicals( $graphs, $lit ) ) { splice @$phases, $at, 0, [ 'BEGIN', $graph, 'main' ] }
    return unless @lines;
    my $src = join "\n", 'no strict; no warnings; sub {', ( map { $_->[1] } @lines ), 'return }';
    my $code = eval $src or die "B::SoN: the modules' start state did not compile: $@";
    my $graph = do { local $SoN::FromOptree::START_STATE = 1; SoN::FromOptree->translate($code) };
    splice @$phases, $at, 0, [ 'BEGIN', $graph, 'main' ];
    return;
}

# _module_file_lexicals(\%graphs, $lit) -> start-up graphs, one per followed
# module file whose file lexicals (`my $DEFAULT = '/usr/bin/lli'` -- one
# variable its subs share, named on the wire by its file) a graph names:
# each stores those variables' values at CHECK. The store is a named sub
# compiled as a file of its own -- its `my`s are that file's lexicals, as the
# module's are its own -- and named by the module's file (START_FILE), so
# its stores are the module's variables. A graph naming one whose value is
# not plain data, or a name two variables of one file share (`{ my $x; sub
# a {$x} } { my $x; sub b {$x} }`), is refused by name. See
# docs/plans/2026-09-29-a-named-sub-shares-the-file-lexical.md.
sub _module_file_lexicals {
    my ( $graphs, $lit ) = @_;
    my %named;    # "file\0sigil.symbol" => [ graph names ]
    for my $g ( sort keys %$graphs ) {
        for my $n ( $graphs->{$g}->nodes('LexicalAccess')->@* ) {
            my $f = $n->file;
            next unless $f && $f ne '1' && !$FILE_GRAPHS{$f};    # (its own code sets it)
            my $k = join "\0", $f, $n->sigil . $n->symbol;
            push $named{$k}->@*, $g unless grep { $_ eq $g } ( $named{$k} // [] )->@*;
        }
    }
    my ( %lines, %refuse );
    for my $k ( sort keys %named ) {
        my ( $f, $var ) = split /\0/, $k, 2;
        my $svs = $SoN::FromOptree::FILE_LEXICALS{$f}{$var} // {};
        if ( keys %$svs != 1 ) {
            $refuse{$k} = keys %$svs
                ? "GAP: two file lexicals of one name in a followed module ($var) would be one variable on the wire -- not yet lowered"
                : "GAP: a followed module's file lexical whose value at CHECK was not seen ($var) -- not yet lowered";
            next;
        }
        my ($ref) = values %$svs;
        my ( $sig, $name ) = ( substr( $var, 0, 1 ), substr( $var, 1 ) );
        my $l = $sig eq '$' ? ( defined $$ref ? $lit->( $$ref, 0 ) : next )
              : $sig eq '@' ? ( @$ref ? $lit->( $ref, 0 ) : next )
              : $sig eq '%' ? ( %$ref ? $lit->( $ref, 0 ) : next )
              : undef;
        if ( !defined $l ) {
            $refuse{$k} = "GAP: a followed module's file lexical its file-level code set ($var) is not plain data -- not yet lowered";
            next;
        }
        $l = '(' . substr( $l, 1, -1 ) . ')' if $sig ne '$';
        push $lines{$f}->@*, [ $var, "$var = $l;" ];
    }
    for my $k ( sort keys %refuse ) {
        for my $g ( $named{$k}->@* ) {
            next if exists $REFUSED{$g};
            delete $graphs->{$g};
            $REFUSED{$g} = $refuse{$k};
            warn "B::SoN: skipped $g: $REFUSED{$g}\n";
        }
    }
    my @out;
    state $n = 0;
    for my $f ( sort keys %lines ) {
        my $pkg = 'B::SoN::StartLexicals::F' . ++$n;
        ( my $inc = "$pkg.pm" ) =~ s{::}{/}g;
        my $src = join "\n", "package $pkg; no strict; no warnings;", ( map { "my $_->[0];" } $lines{$f}->@* ),
            'sub start {', ( map { $_->[1] } $lines{$f}->@* ), 'return }', '1;', '';
        local @INC = ( sub { $_[1] eq $inc ? do { open my $fh, '<', \$src; $fh } : () }, @INC );
        require $inc;
        delete $INC{$inc};
        no strict 'refs';
        local $SoN::FromOptree::START_STATE = 1;
        local $SoN::FromOptree::START_FILE  = $f;
        push @out, SoN::FromOptree->translate( \&{"${pkg}::start"} );
    }
    return @out;
}

# _phase_blocks() -- the program's own BEGIN and END blocks, in order, as
# [ [ 'BEGIN'|'END', $graph ], ... ].
#
# NOT IN THE PROGRAM'S OPTREE. A BEGIN block runs while the file compiles and
# is freed; `use` is one (require, then import). O.pm calls B::save_BEGINs so
# a backend can still see them, and nothing here looked -- the emission ran
# the main line only, and `use POSIX` imported nothing (corpus 070, 125, 126).
#
# begin_av holds EVERY block compiled after that, including those of each
# module the program loads; only the program's own file is its code, the
# same test the stash walk applies. A block that does not translate is
# reported and left out -- the round trip then differs, which says so.
sub _phase_blocks {
    my ($graphs) = @_;
    my @blocks;
    my $files = _files_by_loader();
    # (a followed module's block is walked with its file as the program, as its subs are)
    local %SoN::FromOptree::FILES = map { ( ${ $_->[1] } => $_ ) } _followed_files();
    my $block_of = sub ( $phase, $cv ) {
        my $graph = eval { SoN::FromOptree->translate( $cv->object_2svref ) };
        if ( !$graph ) {
            _warn_skipped( "a $phase block", $@ );
            return;
        }
        # THE PACKAGE IT RAN IN: a `use` imports into it, and `use
        # parent` sets its @ISA -- the BEGIN's own stash says which.
        return [ $phase, $graph, eval { $cv->STASH->NAME } // 'main' ];
    };
    # (A FOLLOWED FILE'S OWN BEGIN BLOCKS ran before its statements)
    my %own;
    my $begins = B::begin_av();
    for my $cv ( ref($begins) && $begins->isa('B::AV') ? $begins->ARRAY : () ) {
        next unless ref($cv) && $cv->isa('B::CV') && $FILE_GRAPHS{ $cv->FILE // '' } && _is_a_modules_begin($cv);
        push $own{ $cv->FILE }->@*, $cv;
    }
    my $file_block = sub ($file) {
        ( ( map { $block_of->( 'BEGIN', $_ ) } ( $own{$file} // [] )->@* ),
            [ 'BEGIN', delete $graphs->{ $FILE_GRAPHS{$file} } // die("B::SoN: no graph for $file"), 'main' ] );
    };
    for my $pair ( [ BEGIN => B::begin_av() ], [ END => B::end_av() ] ) {
        my ( $phase, $av ) = @$pair;
        next unless ref($av) && $av->isa('B::AV');
        for my $cv ( $av->ARRAY ) {
            next unless ref($cv) && $cv->isa('B::CV') && _cv_is_program_code($cv);
            push @blocks, map { $file_block->($_) } ( delete $files->{$$cv} // [] )->@*;
            push @blocks, $block_of->( $phase, $cv );
        }
    }
    return \@blocks;
}

# _data_section() -- the text after __DATA__ / __END__, or undef.
#
# NOT IN THE OPTREE. perl leaves it unread on main::DATA, positioned at the
# first byte after the marker, and the program reads it at runtime -- so a
# graph that reads DATA says nothing about what it will get, and the emission
# read an empty handle (corpus 166, 167). This runs after compilation and
# before any runtime, so the handle is exactly where perl left it; the
# position is restored so nothing downstream sees a moved handle.
sub _data_section {
    no strict 'refs';
    my $fh = \*{'main::DATA'};
    return undef unless defined fileno($fh);
    my $pos = tell($fh);
    my $text = do { local $/; readline($fh) };
    seek( $fh, $pos, 0 ) if $pos >= 0;
    return $text;
}

# _file_graphs(\%graphs) -- A FOLLOWED MODULE'S FILE IS CODE OF THE PROGRAM'S
# (perigrin, 2026-12-23): its own statements run once, where the `use` that
# loads it stands, before its import. Each is walked as the program is, from
# the optree SoN::FileMain kept, and stands in %graphs while the passes over
# them all run; _phase_blocks takes it out, to its place.
sub _file_graphs {
    my ($graphs) = @_;
    for my $f ( _followed_files() ) {
        my ( $file, $cv, $key ) = @$f;
        next if $FILE_GRAPHS{$file};    # (kept twice: compiled again)
        try {
            $graphs->{$key} = SoN::FromOptree->translate_file( $file, $cv, $key );
            $FILE_GRAPHS{$file} = $key;
        }
        catch ($e) {
            chomp $e;
            $REFUSED{$key} = $e =~ /\AGAP:/ ? $e : "GAP: internal error: $e";
            warn "B::SoN: skipped $key: $e\n";
        }
    }
    return;
}

# _followed_files() -> [ file, its CV, the name of its graph ] for each
# followed module's file perl loaded, in the order they finished.
sub _followed_files {
    my $mods = _followed_modules();
    my %name = map { ( $mods->{$_} => $_ ) } reverse sort grep { defined $mods->{$_} } keys %$mods;
    return map { [ $_->[0], B::svref_2object( $_->[1] ), ( $name{ $_->[0] } =~ s/[^\w:]+/_/gr ) . '::__FILE__' ] }
        grep { defined $name{ $_->[0] } } SoN::FileMain::kept();
}

# _files_by_loader() -> { address of a BEGIN block's CV => [ the followed files
# its `use` loaded, in the order they ran ] }: a file a module uses is loaded
# by the BEGIN that loads the module.
sub _files_by_loader {
    my ( %loader, %of, %early, @placed );
    for my $kept ( SoN::FileMain::kept() ) {
        my ( $file, undef, undef, $by ) = @$kept;
        $loader{$file} //= $by;
    }
    for my $kept ( SoN::FileMain::kept() ) {
        my $file = $kept->[0];
        next unless $FILE_GRAPHS{$file};
        my ( $by, %seen ) = $loader{$file};
        while ( ref $by ) {
            my $from = B::svref_2object($by)->FILE;
            last if $seen{$from}++ || !ref $loader{$from};
            $by = $loader{$from};
        }
        push @placed, [ $file, ref $by ? Scalar::Util::refaddr($by) : 0 ];
    }
    # A FILE NO BLOCK OF THE PROGRAM LOADED -- one the compiler had loaded
    # before it (_recompile_preloaded) -- goes to the first block that
    # requires it, itself or through the files it requires; to the front of
    # the program where none does.
    my ( @blocks, %in );
    my $begins = B::begin_av();
    for my $cv ( ref($begins) && $begins->isa('B::AV') ? $begins->ARRAY : () ) {
        next unless ref($cv) && $cv->isa('B::CV');
        my @req = grep { defined } map { $INC{$_} } _required_files($cv);
        if ( _cv_is_program_code($cv) ) { push @blocks, [ $$cv, @req ] }
        else                            { push $in{ eval { $cv->FILE } // '' }->@*, @req }
    }
    my ( %first, $visit );
    $visit = sub ( $file, $block ) {
        return if exists $first{$file};
        $first{$file} = $block;
        $visit->( $_, $block ) for ( $in{$file} // [] )->@*;
    };
    for my $b (@blocks) { my ( $addr, @req ) = @$b; $visit->( $_, $addr ) for @req }
    undef $visit;
    my %is_block = map { ( $_->[0] => 1 ) } @blocks;
    for my $p (@placed) {
        my ( $file, $by ) = @$p;
        if ( $is_block{$by} ) { push $of{$by}->@*, $file }
        else                  { push $early{ $first{$file} // ( @blocks ? $blocks[0][0] : 0 ) }->@*, $file }
    }
    unshift $of{$_}->@*, $early{$_}->@* for keys %early;
    return \%of;
}

# _discover_and_translate() — walk all package stashes, translating CVs to SoN
# graphs and collecting feature-class structure. Returns ($graphs, $classes):
# $graphs is fully-qualified name => graph; $classes is class name => declarative
# class structure (parent, fields, methods) for the MOP replay.
our %TRANSLATED_ONCE;
sub _discover_and_translate {
    my ($filter) = @_;
    my %graphs;
    my %classes;
    # Anon bodies are recorded during EVERY walk -- named subs as well as the
    # program -- so the registry is cleared before the first of them, not
    # between. Clearing it after _walk_package silently discarded every anon
    # sub defined inside a named sub, leaving its Call naming a methods key
    # that was never emitted.
    %SoN::FromOptree::ANON_BODIES = %SoN::FromOptree::ANON_NAME = ();
    # Inline sort comparator bodies, cleared on the same schedule and for the
    # same reason: a sort inside a named sub registers during that sub's walk.
    %SoN::FromOptree::SORT_BODIES = ();
    %SoN::FromOptree::SUBST_BODIES = ();
    %SoN::FromOptree::CODE_BODIES = ();
    # String evals compiled here, per run (a record holds a body it registered).
    %SoN::FromOptree::EVAL_COMPILED = ();
    %SoN::FromOptree::EVAL_ORDINAL = ();
    %SoN::FromOptree::REPLROOT_OF = ();
    $SoN::FromOptree::EVAL_SCANNED = 0;
    # Evals are numbered from 1 in each compile: a program compiled twice in
    # one process is the same wire, byte for byte.
    $SoN::FromOptree::EVAL_COUNT = 0;
    %SoN::FromOptree::QR_CODE_BODIES = ();
    %SoN::FromOptree::SORT_BODY_SEQ = ();
    # Per-run, like the body registry: the marked nodes of a previous
    # compilation unit are not held past it.
    %SoN::FromOptree::MUTATED_LITERALS = ();
    %TRANSLATED_ONCE = ();
    # (a module's subs are walked with their file as the program)
    local %SoN::FromOptree::FILES = map { ( ${ $_->[1] } => $_ ) } _followed_files();

    _walk_package( \%graphs, \%classes, 'main', \%main::, $filter );

    # The bare file's own top-level statements (main_root/main_start/main_cv)
    # are not a CV in any stash, so _walk_package never sees them -- translate
    # them separately into main::__PROGRAM__, the entry protocol's exit graph
    # (t/bootstrap/corpus/executable-gate.t in the chalk repo looks for this
    # key first). Respect package=main the same way a CV emission would; an
    # empty main_root (nothing at top level) is common (a library file with
    # no top-level statements) and not an error.
    my $emit_program = _emit_package($filter, q{main});
    if ( $emit_program && ${ B::main_root() } ) {
        try {
            $graphs{'main::__PROGRAM__'} = SoN::FromOptree->translate_root();
        }
        catch ($e) {
            _warn_skipped( 'main::__PROGRAM__', $e );
        }
    }

    _file_graphs( \%graphs ) if $graphs{'main::__PROGRAM__'};

    # Under a package= filter, a class referenced from an emitted sub (e.g.
    # `Counter->new` / `$c->get` inside main::) is not itself in the filter, so
    # its MOP + method graphs were skipped -- leaving the method Call with no
    # return repr to infer from. Transitively emit the MOP of every class
    # actually referenced (via a method Call's class_name) from the graphs we
    # have, and only those classes: the whole stash would leak every internal
    # SoN class. A newly-emitted method graph may reference further classes, so
    # fixpoint until no new class appears.
    _emit_referenced_classes( \%graphs, \%classes, $filter ) if $filter;
    _record_plain_parents( \%graphs, \%classes );
    _record_main_package( \%classes );
    _emit_constructors( \%graphs, \%classes );

    # AN ANON SUB'S BODY IS ITS OWN GRAPH, beside every other sub in %graphs
    # rather than nested inside the AnonSub node -- a nested graph has no
    # serializer arm on either side of the wire and would be silently dropped.
    # The walker cannot translate them itself (it is mid-walk on another CV),
    # so it records them and they are drained here.
    #
    # FIXPOINT, because an anon body may contain a further anon sub: translating
    # it registers more entries, so keep going until a pass adds none.
    # ATTEMPTED, NOT SUCCEEDED, IS WHAT BOUNDS THIS LOOP. Pending means "not
    # in %graphs", and the catch below DELETES the entry on failure -- so a
    # body that cannot translate was pending again on the next round, forever.
    # An infinite loop by construction, and it is the same defect behind
    # op/gmagic.t emitting 40,930 skip messages (two anon CVs at ~27,000 each,
    # bounded only by the file running out of other work).
    #
    # Measured: `sub mk { sub { state sub s1; state sub s2 {\&s1} sub s1 {\&s2}
    # if (@_) { return \&s1 } return s1(); } }` -- perl's own t/op/lexsub.t --
    # spun emitting one identical "INTERNAL ERROR ... Stack underflow" per
    # round until killed.
    #
    # %attempted records every body the loop has TRIED, so a failure is
    # reported once and the fixpoint still terminates. The fixpoint itself is
    # unchanged: a body that registers further anon subs still gets them
    # drained, because those are new names and have not been attempted.
    my %attempted;
    while (1) {
        my @pending = grep { !exists $graphs{$_} && !$attempted{$_} }
                      sort keys %SoN::FromOptree::ANON_BODIES,
                           keys %SoN::FromOptree::SORT_BODIES,
                           keys %SoN::FromOptree::SUBST_BODIES,
                           keys %SoN::FromOptree::CODE_BODIES;
        last unless @pending;
        for my $anon_name (@pending) {
            $attempted{$anon_name} = 1;
            my $body_cv = $SoN::FromOptree::ANON_BODIES{$anon_name};
            try {
                # A sort comparator body is a SUBTREE, not a CV (see
                # %SORT_BODIES), so it takes the op-based entry point. Both
                # kinds share this fixpoint because either can contain the
                # other -- a sort inside an anon sub, an anon sub inside a
                # comparator -- and a separate loop would miss the second hop.
                my $subst = $SoN::FromOptree::SUBST_BODIES{$anon_name};
                $graphs{$anon_name} = defined $body_cv
                    ? SoN::FromOptree->translate( $body_cv->object_2svref )
                    : $SoN::FromOptree::CODE_BODIES{$anon_name}
                    ? SoN::FromOptree->translate_regex_code_body( $SoN::FromOptree::CODE_BODIES{$anon_name} )
                    : defined $subst
                    ? SoN::FromOptree->translate_subst_body($subst)
                    : SoN::FromOptree->translate_sort_body(
                          $SoN::FromOptree::SORT_BODIES{$anon_name} );
            }
            catch ($e) {
                delete $graphs{$anon_name};
                _warn_skipped( $anon_name, $e );
            }
        }
    }

    # AN ANON BODY NOTHING NAMES MUST NOT SHIP. Emitting the body while its
    # call says name="unknown" is the original silent-drop defect returned, and
    # worse: the graph looks complete while the call goes nowhere. Measured --
    # `my @subs = (sub{1}, sub{2}); $subs[0]->() + $subs[1]->()` gave two
    # bodies and two Call(name="unknown"); perl prints 3, the graph calls
    # nothing.
    #
    # CHECKED HERE, not at the anoncode site, because only here is it knowable.
    # A guess based on the following op was wrong in both directions: it
    # refused `sub {...}->()` (its entersub is reached through a null) and
    # `$SIG{__WARN__} = sub {...}` (an Assign that DOES consume the AnonSub).
    # Whether a node is referenced is a fact about the finished graph.
    $SoN::IR::Graph::KEPT = {};    # (the graphs are finished: each pass from here on says what it changes)
    _refuse_orphan_anon_bodies( \%graphs );

    _resolve_deferred_stamps( \%graphs, \%classes );

    # AFTER INFERENCE, NOT DURING THE WALK. A glob binding's slot follows the
    # RHS's TYPE, and the walk does not have one yet -- see _resolve_glob_slots.
    _resolve_glob_slots( \%graphs );

    return ( \%graphs, \%classes );
}

# _resolve_glob_slots(\%graphs) -- fill in which slot a glob assignment binds,
# now that the RHS has a type, and refuse only where it still has none.
#
# `*NAME = RHS` binds ONE slot and the RHS's type picks which -- measured:
#
#     our @SRC=(1,2,3); our $SRC="scalar"; sub SRC { "code" }
#     *D1 = \@SRC  ->  @D1 = 1 2 3   $D1 = UNDEF    the ARRAY slot alone
#     *D2 = \$SRC  ->  $D2 = scalar  @D2 = 0 elems  the SCALAR slot alone
#     *D3 = \&SRC  ->  D3() = code                  the CODE slot alone
#
# THE PRODUCER CANNOT ANSWER THAT. Measured at its sassign handler, four of the
# six corpus shapes arrive with stamp=Unknown -- `*foo3 = \&SRC`, `*crackers =
# \@SRC` and `*d = \$S` among them -- because the rule that types them ("\OPERAND:
# the reference kind follows the operand's kind", _derived_type above) runs HERE,
# one phase later. The walk records the binding with a placeholder `*` sigil and
# this pass replaces it with the slot the type selects.
#
# WHAT STILL REFUSES, and why it is a FACT rather than a phase artifact:
# `*FH = shift` is a Call whose type nothing in the graph narrows, and perl
# itself defers the choice -- measured, ONE call site aliases a different slot
# per call:
#
#     sub f { *D = shift }
#     f(\@V);  # a[array] s[UNDEF]
#     f(\$V);  # s[scalar]
#
# So the refusal moves to where the answer is finally known to be absent. The
# graph is dropped the way _refuse_orphan_anon_bodies drops one: keeping it
# would ship a binding that names no slot.
sub _resolve_glob_slots {
    my ($graphs) = @_;
    my $factory = SoN::IR::NodeFactory->new;

    # The same map the producer uses, and for the same reason: the slot IS a
    # sigil, which an EntryDef already carries as part of its identity.
    my %SLOT = (
        ArrayRef  => '@',
        HashRef   => '%',
        CodeRef   => '&',
        ScalarRef => '$',
    );

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        my @unresolved;

        for my $node ( $graph->nodes('EntryWrite')->@* ) {
            my @in = ( $node->v1_inputs // [] )->@*;
            my $entry = $in[0] or next;
            next unless $entry->operation eq 'EntryDef';
            next unless ( eval { $entry->sigil } // '' ) eq '*';

            my $value = $in[1];
            my $type  = $value && $value->stamp ? $value->stamp->plain->name : 'Unknown';

            # AN ALL-SLOT ALIAS KEEPS ITS `*`, which IS the expression. A glob
            # RHS reaching here means inference derived it rather than the walk
            # seeing it, and either way the answer is the same: leave the
            # EntryDef alone. The emission is the source spelling and perl does
            # the aliasing.
            #
            # A `Str` RHS is the same operation -- measured, `*T = "S"` aliases
            # every slot exactly as `*T = *S` does, by NAME.
            if ( $type eq 'Glob' || $type eq 'GlobRef' || $type eq 'Str' ) {
                next;
            }

            # AN UNNARROWED STAMP IS A STATEMENT, NOT A MISSING ANSWER. `*FH =
            # shift` stamps `Scalar` -- probed on base/rs.t as `type=Scalar
            # value_op=Call` -- which says "one slot, kind chosen at runtime".
            # That is what the program says, so the EntryDef keeps `*` and a
            # consumer narrows it with its own inference or declines the node.
            #
            # THE TABLE IS EXACT-MATCH AGAINST A LATTICE, which was the defect:
            # `Scalar` and `Ref` sit ABOVE the four keys, missed, and the whole
            # graph was deleted. Asked of the lattice instead -- exactly one ref
            # kind under the stamp resolves, more than one does not.
            # The stamp counts as its own kind: `is_subtype_of` is reflexive
            # (it was strict until 2026-11-25, when an `eq` arm here made
            # `ArrayRef` resolve to itself).
            my @kinds = grep {
                SoN::MOP::Type->named($_)
                    ->is_subtype( SoN::MOP::Type->named($type) )
            } qw(ArrayRef HashRef CodeRef ScalarRef GlobRef);
            next if @kinds != 1;

            my $sigil = $SLOT{ $kinds[0] };
            next if !defined $sigil;

            # REPLACED, NOT MUTATED. The sigil is part of an EntryDef's
            # content_hash AND of its node id -- setting it in place would
            # leave a node filed in the factory cache under a hash its content
            # no longer matches, and would defeat the very consing this exists
            # for: a later read of `@crackers` must reach THIS node. Building
            # the resolved EntryDef through the factory conses it correctly,
            # and the same input-swap `_insert_type_coercions` already uses
            # puts it in place.
            my $bound = $factory->make( 'EntryDef',
                package => $entry->package,
                sigil   => $sigil,
                symbol  => $entry->symbol );
            $node->inputs->[0] = $bound;
            $graph->merge($bound);
        }

        next unless @unresolved;
        delete $graphs->{$gname};
        my ( $sym, $why ) = $unresolved[0]->@*;
        _warn_skipped( $gname, "GAP: assigning to a glob (*$sym) "
           . ( $why eq 'every slot'
               ? "aliases every slot -- scalar, array, hash and code at once"
                 . " -- which no single typed binding expresses"
               : "is not yet lowered -- which slot it aliases is not known"
                 . " until runtime, and perl itself defers the choice" ) );
    }
    return;
}

# _refuse_orphan_anon_bodies(\%graphs) -- drop any anon body that nothing
# names, and the graph that should have named it.
#
# The name reaches a consumer either as a Call's `name` (the sub was called) or
# as an AnonSub node's `name` (it was stored as a value). If neither appears
# anywhere, the body is unreachable: its callsite is a Call to "unknown", so
# shipping it would be a silent wrong answer rather than a missing feature.
#
# The ENCLOSING graph is dropped too, with a GAP. Keeping it would ship exactly
# the call-to-nowhere this exists to prevent.
sub _refuse_orphan_anon_bodies {
    my ($graphs) = @_;

    my %named;
    for my $gname ( keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( $graph->nodes->@* ) {
            next unless $node->can('name');
            my $n = eval { $node->name };
            $named{$n} = 1 if defined $n;
        }
    }

    # AN ANON SUB'S OWN KEY ENDS IN ITS SITE. A comparator or replacement
    # body nested in one carries `__ANON__` too, and is named by its sort or
    # substitution rather than by a node's `name`.
    for my $anon ( sort grep { /__ANON__:\d+:\d+\z/ } keys $graphs->%* ) {
        next if $named{$anon};
        delete $graphs->{$anon};

        # The name is `<enclosing>::__ANON__:<line>:<targ>`, so the enclosing
        # graph is the part before that marker.
        my ($encl) = $anon =~ /\A(.*)::__ANON__:/;
        next unless defined $encl && exists $graphs->{$encl};
        delete $graphs->{$encl};
        _warn_skipped( $encl, "GAP: an anonymous sub whose value is"
           . " neither called nor bound where the wire can name it"
           . " ($anon) is not yet lowered -- its body would ship with"
           . " nothing pointing at it" );
    }
    return;
}

# _resolve_deferred_stamps(\%graphs, \%classes) -- answer, once every graph
# exists, the stamp questions a single-CV walk could not.
#
# WHY A POST-PASS AT ALL. The walk translates one CV at a time in stash order.
# A Call is built while translating its CALLER, so the callee's graph may not
# exist yet -- and for a recursive call no order helps. A class field's declared
# type is recorded by _wire_field_defaults during class extraction, which for a
# method walked first has not run. Both answers exist once the walk is done.
# This is the same late-decoration shape as Call::set_resolved_graph and the
# loop-header Phi patch in Node::set_stamp: build first, then fill in what only
# the completed set knows.
#
# ORDER IS LOAD-BEARING, and it is a dependency chain, not a preference:
#
#   field type -> FieldAccess stamp -> method return type -> Call stamp
#
# `method val { return $n }` returns a FieldAccess. Until that read is typed,
# _graph_return_type reports Unknown for the method, and a callsite reading that
# record learns nothing. Stamping fields first and RE-deriving the method return
# types is what turns one root fix into the whole chain. Run in the other order
# and every step still reads the value from before the step below it landed.
#
# The literal-subscript pass runs last and joins the chain rather than starting
# it: an aggregate's elements may themselves be calls or field reads, so it wants
# those already stamped.
# _set_type($graph, $node, $type) -- every type these passes set goes through
# here, so a graph says how many it was given: a pass that reads nothing beyond
# the graph has nothing to add until that moves (_settled). $type: a type, or its name.
my %TYPES_SET;    # graph address => how many
sub _set_type {
    my ( $graph, $node, $type ) = @_;
    $node->set_stamp( ref $type ? $type : SoN::MOP::Type->named($type) );
    $TYPES_SET{ Scalar::Util::refaddr($graph) }++;
    return;
}

# _settled($pass, $graph) -> true when no type was set in $graph since $pass
# last began on it; else $pass begins on it now.
my %BEGUN;    # pass => graph address => the types set in it then
sub _settled {
    my ( $pass, $graph ) = @_;
    my $at    = Scalar::Util::refaddr($graph);
    my $types = $TYPES_SET{$at} // 0;
    return 1 if ( $BEGUN{$pass}{$at} // -1 ) == $types;
    $BEGUN{$pass}{$at} = $types;
    return 0;
}

# _untyped($graph) -> its nodes still stamped Unknown, in nodes() order. The
# passes only fill an Unknown, so each asks the ones the last left, not every
# node; the one that takes a stamp back (_insert_type_coercions) empties it.
my %UNTYPED;    # graph address => [ the types set in it when listed, nodes ]
sub _untyped {
    my ( $graph, $kind ) = @_;
    my $at    = Scalar::Util::refaddr($graph);
    my $types = $TYPES_SET{$at} // 0;
    my $was   = $UNTYPED{$at};
    my $left  = $was && $was->[0] == $types
        ? $was->[1]
        : [ grep { my $s = $_->stamp; $s && $s->name eq 'Unknown' } ( $was ? $was->[1] : $graph->nodes )->@* ];
    $UNTYPED{$at} = [ $types, $left ];
    return defined $kind ? grep { $_->isa("SoN::IR::Node::$kind") } @$left : @$left;
}

my %RECEIVER;         # call address => _receiver_classes (no pass changes what leads to a call)
my %TYPED_OPERANDS;    # graph address => [ [ node, input, the type it wants ] ... ]

# _forget_types() -- what is kept above of every graph, begun again.
sub _forget_types {
    %UNTYPED = %TYPED_OPERANDS = %TYPES_SET = %BEGUN = %RECEIVER = ();
    return;
}

sub _resolve_deferred_stamps {
    my ( $graphs, $classes ) = @_;

    # BEFORE THE LOOP, and once. It rewrites node KINDS rather than filling
    # stamps, so it has nothing to converge to -- and running it first lets
    # _stamp_field_reads type the FieldAccess it produces on the very next
    # line, instead of needing a second path to type it.
    _readers_read_fields( $graphs, $classes );
    _widen_stored_fields( $graphs, $classes );

    # (from here only _insert_type_coercions changes an edge)
    _forget_types();

    # TO A FIXPOINT, because the passes FEED EACH OTHER and no hand-ordering
    # resolves that. Measured: backward inference types `$x` in
    # `sub add1 { my ($x) = @_; return $x + 1 }`, but the Add above it is typed
    # by _stamp_derived, which runs LATER -- so the return type was re-derived
    # from a still-Unknown Add and stayed Unknown, and every callsite with it.
    # Reordering only moves which pass is starved: the true dependency is a
    # cycle (backward -> arithmetic -> return type -> callsite -> arithmetic).
    #
    # Terminating because every pass only ever writes a stamp to a node that
    # had `Unknown`, and never widens one. The lattice has finite height and the
    # untyped set shrinks monotonically, so the sweep count is bounded by it.
    # The cap is a backstop against a pass that violates that, not a schedule.
    my $ROUNDS  = 8;
    my $unknown = _count_unknown_stamps($graphs);
    for my $round ( 1 .. $ROUNDS ) {
        my $before = $unknown;

        # BACKWARD INFERENCE RUNS LAST. A forward pass derives an ACTUAL
        # type (the field record says Int; the callee return type says Str).
        # Backward inference derives only a CONSTRAINT: `*` requires Num, which
        # Int already satisfies and is strictly weaker than. Run it first and it
        # PREEMPTS the better answer -- measured, `field $val :param = 0` has
        # type Int on its record, but backward inference stamped the FieldAccess
        # Num from the `*` above it, and _stamp_field_reads then skipped the node
        # because its own only-fill-Unknown guard saw a stamp already there.
        # Both guards are correct; the ORDER was wrong. Int * Int came out Num.
        _stamp_field_reads( $graphs, $classes );
        _stamp_reader_accessors( $graphs, $classes );
        _rederive_method_return_types( $graphs, $classes );
        _rederive_sub_return_types( $graphs, $classes );
        _stamp_calls_from_callees( $graphs, $classes );
        _stamp_literal_subscripts($graphs);
        _stamp_merges($graphs);
        _stamp_derived($graphs);
        # (once: it asks what a graph's edges require, which no stamp changes)
        _infer_backward($graphs) if $round == 1;

        last if ( $unknown = _count_unknown_stamps($graphs) ) == $before;
    }

    # AFTER THE FIXPOINT, NOT INSIDE IT. The floor answers `Scalar`, which is
    # the weakest possible answer, and every narrowing pass above guards on
    # only-fill-Unknown. Run inside the loop it stamps on round 1 and each
    # narrowing pass then SKIPS the node -- measured: `field $items = [10,20,30];
    # method first { $items->[0] }` came out `Scalar` where `Int` is provable,
    # and chalk's loader refused the graph over the disagreement with its own
    # derivation. Same ordering rule the loop comment states for backward
    # inference, one step weaker.
    _floor_subscripts($graphs);
    _floor_element_removals($graphs);
    _floor_param_fields( $graphs, $classes );
    _floor_package_globals($graphs);
    _floor_list_assigns($graphs);
    $unknown = _count_unknown_stamps($graphs);


    # AND RE-RUN THE CHAIN ABOVE IT. A Return whose value is floored must carry
    # the floor too, or the wire contradicts itself: the node says Scalar while
    # its method's return_type record still says Unknown.
    #
    # A FLOORED NODE IS NOT A LEAF. A floored Subscript is one -- it takes no
    # Unknown input it could have inherited from -- but a floored `shift` sits
    # at the BOTTOM OF A CHAIN: it retypes its sub's return type, which retypes
    # every CALL to that sub, which retypes whatever those calls feed. Running
    # only the two return-type passes left `sub f { my $n = shift; return $n }`
    # with `return_type: Scalar` on its record and `Unknown` on its callsite --
    # the same contradiction one level up. So the dependent chain runs to a
    # fixpoint of its own, bounded the same way the main loop is.
    #
    # COERCION INSERTION RUNS INSIDE THAT FIXPOINT, because the dependency goes
    # BOTH WAYS and neither order alone terminates it:
    #
    #   insertion needs the chain   a coercion is decided from the operand's
    #                               TYPE, and `$p->left + $p->right` has Calls
    #                               that are Unknown until the chain types them
    #                               from their callee. Asked first, the pass
    #                               correctly declines and never returns.
    #
    #   the chain needs insertion   inserting a Coerce re-derives the consuming
    #                               node, which invalidates its sub's
    #                               return_type and every callsite reading it.
    #
    # Measured: with insertion ahead of the chain, 4 positions across
    # classes-013/014 wanted a Coerce and never got one -- exactly the
    # `:param`-field Calls the chain types on its own next round. Inside the
    # loop they are typed, then coerced, then re-derived.
    for my $round ( 1 .. $ROUNDS ) {
        my $before = $unknown;
        _rederive_method_return_types( $graphs, $classes );
        _rederive_sub_return_types( $graphs, $classes );
        _stamp_calls_from_callees( $graphs, $classes );
        _stamp_derived($graphs);
        # A MERGE MUST BE RE-ASKED AFTER THE FLOOR. `_stamp_merges` already
        # runs in the FIRST loop and already implements the right rule, but
        # that loop settles while an arm can still be Unknown -- it declines,
        # correctly. `_stamp_derived` above then types that arm, and nothing
        # put the question again, so a Phi ended with both inputs narrowed and
        # itself still Unknown.
        #
        # Measured on base/rs.t: a merge of Add/Num against Constant/Str,
        # where the Add is typed only after _floor_package_globals. The
        # poisoning rule is unaffected -- an Unknown arm still yields Unknown,
        # which is the lattice's answer and not a special case.
        _stamp_merges($graphs);
        my $coerced = _insert_type_coercions( $graphs, $classes );
        # The Unknown count alone cannot see this pass: a Str -> Num repair
        # moves no node off Unknown. So a round that inserted anything is a
        # round that changed something, and the loop must go again.
        $unknown = _count_unknown_stamps($graphs);
        next if $coerced || $unknown != $before;
        # A CALL STILL UNTYPED gives what its context says, and what reads it is asked again.
        _floor_calls($graphs) or last;
        $unknown = _count_unknown_stamps($graphs);
    }
    _floor_calls($graphs);    # (the rounds ran out)

    return;
}

# _floor_subscripts(\%graphs) -- a Subscript that nothing narrowed is `Scalar`.
#
# A SUBSCRIPT IS NEVER `Unknown`. `$a[...]` and `$h{...}` read ONE slot, and one
# slot of any Perl aggregate holds a scalar. There is no program in which a
# subscript is plural: a slice is a different node kind entirely
# (`Slice :isa(Aggregate)`, against `Subscript :isa(Access)`). So a read nothing
# could narrow still has a TRUE answer, and it is `Scalar`.
#
# WHY THAT IS WORTH EMITTING, given `Scalar` is barely a type. Chalk compiles
# AHEAD OF TIME, so there is no runtime to defer to: an `Unknown` is not a
# missing annotation, it is a HOLE IN THE EMITTED PROGRAM. `Scalar` lowers to
# `%Slot`, the tagged `{i1 defined, i64 payload}` carrier chalk already emits in
# every prologue and object struct. That is slower than an `i64` and it RUNS.
# The ranking is: narrow type > `%Slot` > nothing. An unconverged type costs
# SPEED; a missing representation costs the PROGRAM.
#
# THE FLOOR IS A FLOOR, NOT AN ANSWER. `Scalar` where `Int` is provable is also
# a T1 failure, just a less obvious one. This runs last precisely so it claims
# only what nothing else could.
#
# AN LVALUE SUBSCRIPT IS AN ADDRESS, NOT A VALUE, and stamping one is wrong in
# KIND rather than in width. A store TARGET is built as a 2-input node
# (container, index) with NO memory input, so that it never hash-conses with a
# pre-store rvalue read of the same slot (FromOptree, the aelem/helem handler).
# The input count is the discriminator.
sub _floor_subscripts {
    my ($graphs) = @_;

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( $graph->nodes('Subscript')->@* ) {
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';
            my @in = ( $node->v1_inputs // [] )->@*;
            # (A COPY OF AN ARGUMENT OF @_ stays untyped, as a parameter of the record
            # the promotion pass may make of it does -- P2)
            next if $SoN::FromOptree::ARGS_COPY{ Scalar::Util::refaddr($node) };

            # ARITY IS NOT THE QUESTION. `$x[0] = 'foo'` compiles to a single
            # `aelemfast[*x] sM` with no separate memory operand, so its
            # Subscript carries only (array, index) -- two inputs. Keying this
            # pass on `@in >= 3` skipped exactly those and left them Unknown on
            # the wire. What makes a floor apply is that the node is an element
            # access whose type nothing narrowed, which is true at either arity.
            #
            # TAKE THE STORE'S TYPE BEFORE FALLING TO THE FLOOR. The third
            # input IS the memory this read is threaded to, and when that is
            # the Assign that put the value there, the stored type is already
            # sitting on it:
            #
            #     Assign     in=(Subscript, Constant:Str)  stamp=Str
            #     Subscript  in=(EntryDef, Constant:Int, Assign:Str)
            #
            # `$a[0] = "foo"; $a[0]` was floored to Scalar with Str on the
            # input. Scalar was not WRONG -- an element is one scalar slot --
            # it was the weakest true answer where a stronger one was present.
            my $mem = @in >= 3 ? $in[2] : undef;
            $mem = _before_pinned_reads($mem);
            # ONLY AN ELEMENT STORE says what an element holds: a whole
            # `@F = (...)` is stamped Array, and an element took it.
            # AND ONLY OF THIS SLOT: the store being this read's memory
            # version says it came first, not that it wrote here. `$h{d} = 4`
            # then a read of each sorted key took Int for the keys (another
            # container) and for $h{$_} (another key).
            if ( $mem && $mem->isa('SoN::IR::Node::Assign')
                 && ( $mem->v1_inputs->[0] // 0 )->isa('SoN::IR::Node::Subscript')
                 && _same_slot( $mem->v1_inputs->[0], $node ) ) {
                my $st = $mem->stamp;
                if ( $st && $st->name ne 'Unknown'
                     && $st->name !~ /\A(?:Array|Hash|List)\z/ ) {
                    _set_type( $graph, $node, $st );
                    next;
                }
            }

            # Threaded to something that cannot say -- a MemStart, a Phi, or a
            # store whose own type is undetermined. One element is one scalar
            # slot, which stays true whatever it holds.
            _set_type( $graph, $node, 'Scalar' );
        }
    }
    return;
}

# _same_slot($target, $read) -- do a store target and a read name one slot:
# the same container and the same index, each the same node, an equal
# constant, or a variable of the same name.
sub _same_slot {
    my ( $t, $r ) = @_;
    for my $i ( 0, 1 ) {
        my ( $a, $b ) = ( $t->v1_inputs->[$i], $r->v1_inputs->[$i] );
        return 0 unless defined $a && defined $b;
        next if $a == $b;
        if ( $a->isa('SoN::IR::Node::Constant') && $b->isa('SoN::IR::Node::Constant') ) {
            next if defined $a->value && defined $b->value && $a->value eq $b->value;
            return 0;
        }
        my $name = sub ($n) {
            return $n->can('symbol') && $n->can('sigil') && defined $n->symbol
                ? ( $n->can('package') ? ( $n->package // '' ) : '' ) . ( $n->sigil // '' ) . $n->symbol
                : undef;
        };
        my ( $na, $nb ) = ( $name->($a), $name->($b) );
        next if defined $na && defined $nb && $na eq $nb && ref($a) eq ref($b);
        return 0;
    }
    return 1;
}

# _floor_list_assigns(\%graphs) -- a list assignment says what its two contexts
# agree on.
#
# `my ($a,$b,$c) = @_` yields TWO different things in perl, measured:
#
#     scalar context   ( ($a,$b,$c) = @src )  is 3    -- the COUNT of RHS
#                                                        elements, an Int
#     list context     ( ($a,$b,$c) = @src )  is (7,8,9) -- the assigned LHS
#
# A context-sensitive node is still floorable at the JOIN of its results: sound,
# and vaguer than reading OPf_WANT at the construction site would be, but never
# wrong. The lattice decides what that join is; this pass does not name a type.
#
# A FLOOR, NOT A TABLE ROW, because the two shapes are not equally knowable. A
# two-input scalar assign is already stamped from its RHS by the walker
# (`$a[0] = "foo"` is Assign:Str) -- strictly more precise than any join. A row
# in TypeLibrary would answer for every Assign and overwrite those; a floor
# fills an Unknown and leaves a narrowed node alone. Same discipline as
# _floor_subscripts, which takes the store's type before falling back.
sub _floor_list_assigns {
    my ($graphs) = @_;

    my $lub = SoN::MOP::Type->named('Int')->join(SoN::MOP::Type->named('List'))->name;

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( $graph->nodes('Assign')->@* ) {

            # AN Array/List STAMP HERE IS THE RHS ECHOING THROUGH, not a
            # narrowing to protect. A list assign's TARGETS are scalars --
            # measured, `sub p { my ($x) = @_ }` gives Int for p(5) and Str for
            # p("s"), never an array however many arguments arrive -- so a node
            # claiming the slot holds Array is wrong, not merely wide.
            #
            # The write-once guard is right for a genuine narrowing (`$a[0] =
            # "foo"` is Assign:Str and must survive) and wrong here, because
            # what it is protecting was never a narrowing.
            my $st = $node->stamp ? $node->stamp->plain->name : '';
            next unless $st eq 'Unknown' || $st eq 'Array' || $st eq 'List'
                     || $st eq 'Hash';

            # ONLY THE LIST SHAPE. A scalar assign carries (target, value) and
            # takes its type from the VALUE -- a narrowing that runs after this
            # pass, so flooring one here would win a race it has no business
            # winning and pin `$a[0] = $n` to List. The list form is the one
            # with several targets and no single RHS operand to echo.
            # SHAPE, NOT ARITY. `@in > 2` means "several targets and an RHS",
            # which misses the SINGLE-target list assign: `my ($x) = @_` has
            # exactly two inputs and read as a scalar assign, keeping the RHS's
            # Array stamp. Arity is the wrong discriminator -- the same mistake
            # the map-body allow-list made -- because `my ($x) = @_` and
            # `my $x = shift` differ in SHAPE, not in node count.
            #
            # A LIST ASSIGN IS RECOGNISED BY ITS RHS being an aggregate the
            # targets are distributed FROM. A scalar assign's RHS is the value
            # itself, so its stamp is the answer and is left alone above.
            my @in = ( $node->v1_inputs // [] )->@*;
            next unless @in >= 2;
            if ( @in == 2 ) {
                my $rhs = $in[1] or next;
                my $rt  = $rhs->can('stamp') && $rhs->stamp
                        ? $rhs->stamp->plain->name : '';
                next unless $rt eq 'Array' || $rt eq 'Hash' || $rt eq 'List';
            }

            _set_type( $graph, $node, $lub );
        }
    }
    return;
}

# _floor_package_globals(\%graphs) -- a package global read that nothing
# narrowed is what its SIGIL says it is.
#
# perl guarantees the CONTAINER even when it says nothing about the contents:
# `$x` is one scalar, `@x` an array, `%x` a hash. That is the weakest true
# statement about the node, which is exactly what a floor is. Measured over
# perl's t/base, EntryDef was the largest single source of wire Unknowns (7 of
# 22), and every derived Unknown -- Add, Or, Subscript, Assign -- was Unknown
# only because an operand was.
#
# SCALAR IS THE CONTAINER, NOT THE CONTENTS. A package `$x` holding an arrayref
# is still a scalar: Scalar excludes Array, Hash, Code and Glob but INCLUDES
# references, so the floor stays true for `$x = [1,2]` and for a tied or
# aliased global. It claims nothing about what is inside.
#
# ONLY EntryDef, NOT Call. A Call floored here would carry a stamp into the
# dependent-chain fixpoint below, whose passes all guard on only-fill-Unknown
# -- so the floor would PREEMPT the answer that chain exists to compute. That
# is the failure recorded above for :param fields, and 89b0008 reverted a
# guessed Scalar for the same reason: it launders a missing inference into a
# legitimate-looking annotation. A global has no such chain; a Call does.
sub _floor_package_globals {
    my ($graphs) = @_;

    my %BY_SIGIL = ( '$' => 'Scalar', '@' => 'Array', '%' => 'Hash' );

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( $graph->nodes('EntryDef')->@* ) {
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';

            my $type = $BY_SIGIL{ $node->sigil // '' } or next;
            _set_type( $graph, $node, $type );
        }
    }
    return;
}

# _floor_element_removals(\%graphs) -- `shift`/`pop` that nothing narrowed
# takes the floor B::SoN::TypeLibrary's builtin index states for it.
#
# THE ANSWER MOVED INTO THE TABLE; THE TIMING STAYED HERE. This pass used to
# spell `Scalar` out itself, which made it one row of a builtin result index
# written as a graph walk. The row now lives in TypeLibrary beside every other
# result type, and this asks for it -- but the ASKING still has to happen after
# the fixpoint, for the reason the caller's comment gives: `Scalar` is the
# weakest possible answer, and every narrowing pass guards on only-fill-Unknown,
# so a floor stamped inside the loop is a floor no later pass can lift. Measured
# both ways: inside the loop, `my $u = shift; ... if ($u > 1) { $x = $u }` gave
# the merge Phi `Scalar` instead of leaving it honestly Unknown.
#
# WHAT THE ROW SAYS, and why it is sound: `shift @a` and `pop @a` REMOVE AND
# RETURN ONE element, so whatever the array holds, the result is a scalar --
# in ANY context, unlike `splice`. FromOptree stamps the array's own element
# type where it can read it (`my @q=(1,2,3); shift @q` is `Int`), and that
# narrower answer keeps precedence; this only covers where it declined.
#
# @_ IS THE CASE THAT MATTERS. Bare `shift` is `shift @_`, and an `ArgsSource`
# has no element nodes to read, so the element stamp always declines there. That
# left `my $n = shift` Unknown, which made the sub's `return_type` Unknown, which
# made every CALL to it Unknown: measured over chalk's corpus, `shift` was 5
# roots carrying most of the 21 callee-return cascades behind it.
#
# THE OTHER shift/pop SITES ARE NOT RESULT TYPES and are untouched: FromOptree's
# implicit-@_ argument synthesis, its memory-SSA effect modelling,
# `_body_stores_memory` / `_cond_drains_array`, and `_op_uses_args` all ask what
# shift/pop DO, not what they yield.
sub _floor_element_removals {
    my ($graphs) = @_;

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( $graph->nodes('Call')->@* ) {
            next unless ( $node->dispatch_kind // '' ) eq 'builtin';
            my $name = $node->name // '';
            next unless $name eq 'shift' || $name eq 'pop';
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';

            my $type = B::SoN::TypeLibrary::result_for( [ 'Call', $name ] )
                // next;
            _set_type( $graph, $node, $type );
        }
    }
    return;
}

# _stamp_field_reads(\%graphs, \%classes) -- give each class-field read the type
# its field was declared with.
#
# WHAT WAS WRONG. _wire_field_defaults derives a field's type from its default
# and records it on the class section as `type`. A FieldAccess node carries
# field_stash and field_index, which select exactly that record -- and nothing
# read it back, so every class-field read reached the wire `Unknown`. Measured
# over chalk's 231 corpus cases, 21 of 233 wire Unknowns were this node kind,
# and they fed a further chain of Add/Assign/method-return Unknowns above them.
#
# ONLY PROPAGATES. A scalar field with no default has no derived type, and its
# reads stay Unknown -- the honest answer. (An array's or a hash's is its sigil.)
sub _stamp_field_reads {
    my ( $graphs, $classes ) = @_;

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( _untyped( $graph, 'FieldAccess' ) ) {
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';

            my $cls = $classes->{ $node->field_stash // '' } or next;
            my $fix = $node->field_index;
            next unless defined $fix;

            # Keyed by the DECLARED fieldix, not by array position: the two
            # coincide today, but a field the extractor skips would silently
            # shift every later index and mistype every read above it.
            my ($rec) = grep { ( $_->{fieldix} // -1 ) == $fix }
                        ( $cls->{fields} // [] )->@*;
            next unless $rec;
            my $type = $rec->{type} // { '@' => 'Array', '%' => 'Hash' }->{ substr $rec->{name} // '', 0, 1 } // 'Unknown';
            next if $type eq 'Unknown';

            _set_type( $graph, $node, $type );
        }
    }
    return;
}


# _readers_read_fields(\%graphs, \%classes) -- a `:reader` accessor's body reads
# a FIELD, so it is a FieldAccess, exactly like the method it stands in for.
#
# WHAT WAS WRONG. Two methods that do the same thing reached the wire as
# different node kinds:
#
#     class P { field $x :param :reader = 1 }
#       P::x     ->  Start, LexicalAccess:Scalar,   Return
#     class Q { field $y :param = 1; method get { $y } }
#       Q::get   ->  Start, FieldAccess:Scalar, Return
#
# A LexicalAccess is a LEXICAL read and the field lives in the object, so the reader
# graph described reading somewhere the value is not. Reported by chalk, which
# never hit it as a miscompile only because its backend SYNTHESISES the accessor
# from the field record rather than lowering this graph -- the wrong-shaped
# graph shipped and was discarded.
#
# THE WALKER WAS NOT GUESSING. perl's own metadata differs between the two.
# Measured on 5.42.0: the pad entry for `$y` in Q::get answers PadnameFIELDINFO
# (is_field true), while `$x` in P::x carries FLAGS 0x0 and answers false --
# perl compiles the generated reader against a REAL pad slot, not a field alias.
# `_make_pad_or_field` asks that question and gets an honest "not a field", so
# the correction cannot come from the pad. It comes from the CLASS RECORD, the
# only place that knows `$x` is a reader and which fieldix it reads.
#
# A KIND REWRITE, NOT A STAMP, which is why it is separate from
# _stamp_reader_accessors and runs before the fixpoint rather than inside it.
sub _readers_read_fields {
    my ( $graphs, $classes ) = @_;
    my $factory = SoN::IR::NodeFactory->new;

    for my $cname ( sort keys $classes->%* ) {
        my $fields = $classes->{$cname}{fields} or next;
        for my $f (@$fields) {
            next unless $f->{is_reader};
            my $fname = $f->{name} // next;          # '$x'
            my $fidx  = $f->{fieldix} // next;
            ( my $bare = $fname ) =~ s/^[\$\@\%]//;  # 'x'

            # `field $x` synthesizes the accessor `Class::x`.
            my $graph = $graphs->{"${cname}::${bare}"} or next;

            # The reader body is one LexicalAccess of the field's own name. Rewire
            # every consumer of it -- a Return here, but nothing depends on
            # that -- so no stale LexicalAccess is left reachable.
            # COMPOSED FROM THE PARTS. A LexicalAccess carries `sigil` and
            # `symbol` separately; the field record's name arrives with its
            # sigil attached ('$n'), so the comparison composes rather than
            # splitting one of them by hand.
            my @stale = grep {
                $_->isa('SoN::IR::Node::LexicalAccess')
                    && ( ( $_->sigil // '' ) . ( $_->symbol // '' ) ) eq $fname
            } $graph->nodes->@*;
            next unless @stale;

            # READ AT THE ACCESSOR'S ENTRY MEMORY (its one version: the body
            # stores nothing), as a method's own field read is.
            my ($mem) = grep { defined } map { $_->mem_in } ( $graph->returns // [] )->@*;
            my $field_read = $factory->make( 'FieldAccess',
                field_index => $fidx,
                field_stash => $cname,
                ( $mem ? ( mem => $mem ) : () ),
            );

            for my $node ( $graph->nodes->@* ) {
                my $inputs = $node->inputs or next;
                for my $i ( 0 .. $#$inputs ) {
                    my $in = $inputs->[$i] // next;
                    next unless ref $in;
                    $inputs->[$i] = $field_read
                        if grep { $_ == $in } @stale;
                }
            }
            $graph->edges_changed;
        }
    }
    return;
}

# _stamp_reader_accessors(\%graphs, \%classes) -- a `:reader` accessor returns
# its field's declared type.
#
# WHAT WAS MISSING. The accessor body is synthesized as a `LexicalAccess` read of
# the field slot, NOT a `FieldAccess` -- so `_stamp_field_reads` never sees it,
# and the accessor reached the wire `Unknown` while the field record beside it
# said `type: Int`. Found while unblocking chalk's vtable ABI probe:
# `class Box { field $v :param :reader = 0 }` put `Box::v` on the wire untyped.
#
# NEITHER OF THE OTHER PASSES CAN DO THIS, and that is the point. Backward
# inference correctly DECLINES -- `return $v` publishes no operator requirement,
# so a use site has nothing to say. `_stamp_field_reads` is looking for the
# wrong node kind. The hole is real and its AUTHORITATIVE SOURCE is the field's
# declared type; this is the connection, not an analysis.
#
# MATCHED ON THE FIELD NAME, not on the graph name. A reader for `field $n` is
# the graph `Class::n` and its body reads sigil '$' + symbol 'n', so the
# sigil-less graph name and the node's composed name both identify it -- but
# the node's parts are what it CARRIES, and matching the node against the field
# record it actually reads is the honest join. Guarded on is_reader so an ordinary method
# that happens to share a field's name is not caught by it.
#
# ONLY PROPAGATES. A field with no declared `type` (a `:param` with no default
# has none -- its type depends on what a caller passes) leaves its reader
# `Unknown`.
sub _stamp_reader_accessors {
    my ( $graphs, $classes ) = @_;
    my $changed = 0;

    for my $cname ( sort keys $classes->%* ) {
        my $fields = $classes->{$cname}{fields} or next;
        for my $f (@$fields) {
            next unless $f->{is_reader};
            my $ftype = $f->{type};
            next unless defined $ftype && $ftype ne 'Unknown';

            # `field $n` synthesizes the accessor `Class::n`.
            my $fname = $f->{name} // next;          # '$n'
            ( my $bare = $fname ) =~ s/^[\$\@\%]//;  # 'n'
            my $graph = $graphs->{"${cname}::${bare}"} or next;

            # THE BODY IS A FieldAccess, rewritten from the pad read by
            # _readers_read_fields. Matching it by the fieldix it carries is
            # exact where the old varname match was a name coincidence.
            #
            # _stamp_field_reads types the same node from the same record, but
            # only INSIDE the fixpoint -- and a `:param` with no default is not
            # typed until _floor_param_fields, which runs after it. This pass is
            # in the post-floor chain, so it is what closes that case.
            for my $node ( $graph->nodes('FieldAccess')->@* ) {
                next unless ( $node->field_index // -1 ) == ( $f->{fieldix} // -2 );
                next unless ( $node->field_stash // '' ) eq $cname;
                next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';
                _set_type( $graph, $node, $ftype );
                $changed++;
            }

            # The accessor is synthesized from the field attribute rather than
            # emitted as a method, so `methods` does not list it and
            # _rederive_method_return_types will not reach it. Record the
            # return type here, from the same source.
            $classes->{$cname}{method_return_types}{$bare} = $ftype
                unless ( $classes->{$cname}{method_return_types}{$bare} // 'Unknown' )
                       ne 'Unknown';
        }
    }
    return $changed;
}

# _widen_stored_fields(\%graphs, \%classes) -- a scalar field a method stores
# to holds any scalar, whatever its default (`field $s = undef`, then `$s =
# $v`). A store of any kind is through a FieldAccess that names no memory
# version, the place; a read names the version it reads.
# shortcut: Scalar, not the join of what is stored, until fields are typed by flow (stage C)
sub _widen_stored_fields {
    my ( $graphs, $classes ) = @_;
    my %stored;
    for my $graph ( grep { defined } values $graphs->%* ) {
        $stored{ $_->field_stash }{ $_->field_index } = 1 for grep { !defined $_->mem_in } $graph->nodes('FieldAccess')->@*;
    }
    for my $cname ( keys %stored ) {
        for my $f ( ( $classes->{$cname}{fields} // [] )->@* ) {
            $f->{type} = 'Scalar' if $f->{type} && $f->{name} =~ /\A\$/ && $stored{$cname}{ $f->{fieldix} // -1 };
        }
    }
    return;
}

# _floor_param_fields(\%graphs, \%classes) -- a `:param` field admits any
# scalar, so one nothing else could type is `Scalar`, not nothing.
#
# THE ANSWER WAS ALREADY WRITTEN DOWN ONE BRANCH AWAY. _extract_fields records
# join(default, Scalar) = Scalar for a `:param` field WITH a default, and its
# comment gives the reason: `:param` lets a caller pass anything, so the default
# types the INITIALISER, not the field --
#
#     Box->new(v => "hello")  ->  hello
#     Box->new(v => [1,2])    ->  an ARRAY ref
#
# A `:param` with NO default admits exactly the same set. Same `Scalar`, reached
# from strictly less evidence. The producer recorded no type at all instead,
# which is the audit's bucket two: the evidence was in hand, the question never
# asked.
#
# `Scalar` IS NOT NOTHING. It excludes Array, Hash, Code and Glob, and it is
# refinable: `field $bal :param; method half { $bal / 2 }` still yields Num,
# because the narrowing passes run BEFORE this one and `/` imposes its own
# requirement.
#
# A FLOOR, NOT A SEED -- and this is the whole reason it lives here rather than
# at extraction time. Written into the field record when the record is BUILT, it
# arrives before the narrowing chain, every pass above guards on
# only-fill-Unknown, and each one then SKIPS the node. Measured, and it broke
# three tests that pin exactly this: `field $n :param; method inc { $n + 1 }`
# came out `Scalar` where `Num` is provable, and the sub-return and callsite
# cascade lost it too. Identical to the ordering rule already stated for
# _floor_subscripts and for backward inference: the weakest answer must speak
# LAST.
#
# ONLY FOR A `:param`. A field nothing stores to (_widen_stored_fields) keeps
# whatever narrow type its default gives it -- the whole truth about it.
sub _floor_param_fields {
    my ( $graphs, $classes ) = @_;
    my $changed = 0;

    for my $cname ( sort keys $classes->%* ) {
        my $fields = $classes->{$cname}{fields} or next;
        for my $f (@$fields) {
            next unless $f->{is_param};
            next if defined $f->{type} && $f->{type} ne 'Unknown';
            $f->{type} = 'Scalar';
            $changed++;
        }
    }

    # The readers are stamped from the field record, so re-running the pass that
    # reads it is what carries the floor onto the wire -- and it records the
    # method return type from the same source.
    $changed += _stamp_reader_accessors( $graphs, $classes );
    return $changed;
}

# _coercion_sites($graph) -> [ node, input, the type it has, the type wanted ]...
sub _coercion_sites {
    my ($graph) = @_;
    my $operands = $TYPED_OPERANDS{ Scalar::Util::refaddr($graph) } //= do {
        my @o;
        for my $node ( $graph->nodes->@* ) {
            my $n = ( $node->inputs // next )->@* or next;
            my $key = B::SoN::TypeLibrary::type_key($node);
            push @o, map { my $want = B::SoN::TypeLibrary::operand_type( $key, $_ ); defined $want ? [ $node, $_, $want ] : () } 0 .. $n - 1;
        }
        \@o;
    };
    my @sites;
    for my $o (@$operands) {
        my ( $node, $i, $want ) = @$o;
        my $inputs = $node->inputs;
        # PRINT'S FILEHANDLE IS A DESTINATION, NOT AN ARGUMENT.
        # %NODE_OPERAND_TYPE says Print requires Str in "every
        # position", which is true of everything it PRINTS and false of
        # operand 0 when a handle is stacked there: `print STDERR "x"`
        # writes "x" to stderr, it does not write "STDERR".
        #
        # This was invisible while the gv handler stamped a bareword
        # handle Str -- the coercion predicate declines a Str operand,
        # so a wrong rule and a wrongly-typed operand cancelled. Once
        # the handle became an honest Glob the rule fired and
        # Coerce(Glob->Str) took operand 0, displacing the handle.
        next if $i == 0
            && $node->operation eq 'Print'
            && $node->can('has_filehandle')
            && $node->has_filehandle;

        my $operand = $inputs->[$i] or next;
        next unless ref $operand && $operand->isa('SoN::IR::Value');

        # An operand nothing typed cannot be tested. Leave it: the pass
        # reads types, it does not invent them.
        my $from = $operand->stamp ? $operand->stamp->plain->name : 'Unknown';
        next if $from eq 'Unknown';

        # AND NEVER STACK ONE ON A COERCE. Its result is already the
        # target type, so the predicate would decline anyway -- but
        # saying so here keeps a second pass over the same graph from
        # depending on that.
        next if $operand->operation eq 'Coerce';
        # NOR ON A PLACE (a field at no memory version): it is stored through.
        next if $operand->operation eq 'FieldAccess' && !defined $operand->mem_in;

        my $meet = SoN::MOP::Type->named($from)->meet(SoN::MOP::Type->named($want));
        next if $meet->name eq $from;
        push @sites, [ $node, $i, $from, $want ];
    }
    return @sites;
}

# _insert_type_coercions(\%graphs) -- materialise a Coerce wherever an operand's
# TYPE must change to satisfy the position it is used in.
#
# THE PREDICATE IS `meet(from, to) != from`, and the two halves do different
# jobs: the MEET is the test, the REQUIREMENT is the target. If the meet IS the
# source, the source already satisfies the target and nothing changes -- no
# node. Otherwise the value's type genuinely differs from what the position
# needs, and the conversion is `Coerce[from -> to]`.
#
# DIRECTED, THOUGH MEET IS SYMMETRIC. Comparing the result against ONE side is
# what makes it so:
#
#     meet(Str, Num) = Num, and Num ne Str   -> coerce Str to Num
#     meet(Num, Str) = Num, and Num eq Num   -> do not
#
# One direction of each pair fires, so the coercion relation is ACYCLIC and
# cannot oscillate. That matters: a symmetric trigger over Perl's mutually
# convertible Int/Num/Str would admit two coercion paths between the same pair,
# which is the classical ambiguity hazard (Swamy/Hicks/Bierman, ICFP 2009).
#
# NOT `meet == None`. That is the narrower case of two INCOMPARABLE types and
# misses every NARROWING: `Str -> Num` and `Scalar -> Str` both need a real
# conversion and neither meets to None. Measured over chalk's 240-block corpus,
# the ==None rule finds ZERO sites and this one finds 28.
#
# TYPE CHANGES ONLY -- this pass is not the producer's stringification path.
# `Int` in a `Str` position meets to `Int`, so nothing fires: an Int already
# satisfies a Str requirement on the type axis. Rendering it as characters is a
# REPRESENTATION change, a different axis and a different layer's decision.
sub _insert_type_coercions {
    my ( $graphs, $classes ) = @_;
    my $inserted = 0;
    my %restamp;    # graph name => node id => node, for operands replaced

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        # ONE FACTORY PER GRAPH. Ids are per-graph (`Call#3` exists in main and
        # in a sub), so a node reading each has one content hash across both;
        # a factory shared across graphs hash-conses them to ONE Coerce and
        # hands a sub its caller's nodes -- a `my $k = shift` became the
        # caller's own `f(3)`, and the emitted f recursed without end.
        my $factory = SoN::IR::NodeFactory->new;
        # (which operands a type is wanted of: the same until an edge changes)
        for my $site ( _coercion_sites($graph) ) {
            my ( $node, $i, $from, $want ) = @$site;
            my $inputs = $node->inputs;
            $inputs->[$i] = $factory->make(
                'Coerce',
                from_repr => $from,
                to_repr   => $want,
                inputs    => [ $inputs->[$i] ],
                stamp     => SoN::MOP::Type->named($want),
            );
            $inserted++;
            $restamp{$gname}{ $node->id } = $node;
        }
        if ( $restamp{$gname} ) { $graph->edges_changed }
    }

    # RE-DERIVE WHAT THE OLD OPERAND DECIDED. A node's stamp was computed while
    # the graph was built, from the operand that is no longer there -- so a node
    # this pass rewrote is carrying an answer to a superseded question.
    #
    # `my $h = "hello"; $h + 1` is the case: Add takes join(Str, Int) = Str and
    # is stamped Str, which is not merely imprecise but WRONG -- perl returns 1,
    # a number. With the operand converted the join is over Num and Int, and the
    # cap in _derived_type makes it Num.
    #
    # UNCONDITIONALLY, not only-fill-Unknown. Every other pass in this file
    # fills gaps and must not overrule a better answer; this one is REPAIRING a
    # stamp it invalidated itself, so declining to overwrite would leave the
    # wrong value in place.
    my %touched;    # graph name => 1, for graphs whose stamps this pass moved
    for my $gname ( sort keys %restamp ) {
        for my $node ( values $restamp{$gname}->%* ) {
            my $type = _derived_type($node) or next;
            _set_type( $graphs->{$gname}, $node, $type );
            $touched{$gname} = 1;
        }
    }

    # AND INVALIDATE THE RECORDS DERIVED FROM THOSE STAMPS. A re-derived node is
    # not a leaf: `sub f { my $h = "hello"; return $h + 1 }` now returns Num, so
    # the sub's `return_type` record -- computed from the Add BEFORE this pass
    # corrected it -- says Str, and every callsite reading that record says Str
    # too. The Return yields Num. That is the wire contradicting itself.
    #
    # CLEARED, NOT RECOMPUTED HERE. _rederive_sub_return_types already knows how
    # to derive it and runs right after this pass; it declines only because it
    # fills gaps and will not overrule an answer that is already present. So the
    # honest move is to remove the answer this pass invalidated and let the pass
    # that owns the question answer it again.
    my %stale_callee;    # callee graph name => 1
    for my $cname ( %touched ? sort keys $classes->%* : () ) {
        my $subs = $classes->{$cname}{subs} or next;
        for my $sname ( sort keys $subs->%* ) {
            my $rec = $subs->{$sname} or next;
            next unless $touched{ $rec->{graph} // '' };
            $rec->{return_type} = 'Unknown';
            $stale_callee{"${cname}::${sname}"} = 1;
            $stale_callee{$sname}              = 1;
        }
    }

    # AND THE CALLSITES, one level further out, for the same reason. A Call
    # carries its callee's return type, so a Call to a sub whose record just
    # became stale is stale too -- and _stamp_calls_from_callees fills only
    # `Unknown`, so it will not correct a stamp that is merely wrong. Clear
    # those and let it answer again from the record it owns.
    for my $gname ( %stale_callee ? sort keys $graphs->%* : () ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( $graph->nodes('Call')->@* ) {
            my $name = $node->can('name') ? ( $node->name // '' ) : '';
            next unless $stale_callee{$name};
            _set_type( $graph, $node, 'Unknown' );
        }
    }

    _forget_types() if $inserted;    # (stamps taken back and edges changed, above)
    return $inserted;
}

# _rederive_method_return_types(\%graphs, \%classes) -- recompute each method's
# return type now that its body's reads are typed.
#
# The first derivation runs during class extraction, before the field reads in
# the body have a type. Re-asking the same question of the same function against
# the now-stamped graph is what carries a field's type out through the method
# that returns it. Only ever narrows: an entry that is already determined is
# left alone, so this cannot widen a type the walk got right.
sub _rederive_method_return_types {
    my ( $graphs, $classes ) = @_;

    for my $cname ( sort keys $classes->%* ) {
        my $rts = $classes->{$cname}{method_return_types} or next;
        for my $mname ( sort keys $rts->%* ) {
            next unless ( $rts->{$mname} // 'Unknown' ) eq 'Unknown';
            my $g = $graphs->{"${cname}::${mname}"} or next;
            $rts->{$mname} = _graph_return_type($g);
        }
    }
    return;
}

# _rederive_sub_return_types(\%graphs, \%classes) -- recompute each sub's return
# type now that its body is typed.
#
# The sibling of _rederive_method_return_types, and needed for the same reason:
# `_record_sub` computes `return_type` during the CV walk, BEFORE any of the
# deferred-stamp passes run. A sub whose body only became typeable by BACKWARD
# inference -- `sub add1 { my ($x) = @_; return $x + 1 }`, where `+` types $x
# from its use -- reports Unknown at record time and would keep it.
#
# Re-asking the same question of the same function against the now-stamped graph
# is what carries a parameter's inferred type out through the sub's signature,
# and from there to every callsite via _stamp_calls_from_callees.
#
# Only ever narrows: an entry already determined is left alone, so this cannot
# widen a type the walk got right.
sub _rederive_sub_return_types {
    my ( $graphs, $classes ) = @_;

    for my $cname ( sort keys $classes->%* ) {
        my $subs = $classes->{$cname}{subs} or next;
        for my $sname ( sort keys $subs->%* ) {
            my $rec = $subs->{$sname} or next;
            next unless ( $rec->{return_type} // 'Unknown' ) eq 'Unknown';
            my $g = $graphs->{ $rec->{graph} // '' } or next;
            $rec->{return_type} = _graph_return_type($g);
        }
    }
    return;
}

# _stamp_calls_from_callees(\%graphs, \%classes) -- give each statically-resolved
# Call the return type its callee already declared.
#
# WHAT WAS WRONG. `return_type` is computed by _graph_return_type and written
# onto the sub record (and method_return_types for methods) -- and nothing read
# it back. The callsite went to the wire stamped `Unknown` while the answer sat
# in the same wire on a different record. Measured over chalk's 231
# corpus cases: 60 of 233 wire Unknowns were Calls, and every one of them
# resolved statically (dispatch_kind direct/method/builtin, name known). None
# were runtime-polymorphic.
#
# ONLY PROPAGATES, NEVER INVENTS. A callee whose own return is undetermined
# reports `Unknown`, and the callsite stays `Unknown` -- which is the honest
# answer, not a failure. Builtins are left alone: their result type is a
# property of the builtin, not of a callee graph, and `shift`'s element type is
# the Array[Scalar] wall, still a GAP. Anything not resolved here keeps the
# stamp it was constructed with.
my %RETURNS;    # what _return_type_in answered, for one round of the passes: "want sub" => type
sub _stamp_calls_from_callees {
    my ( $graphs, $classes ) = @_;
    %RETURNS = ();

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( _untyped( $graph, 'Call' ) ) {
            # Already typed by the walk (a constructor knows it returns its
            # class): a caller that KNOWS still wins, as at the factory default.
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';

            my $type = _call_type_in( $node, $node->want, $graphs ) 
                // ( $graphs->{ $node->name // '' } ? undef : _callee_return_type( $node, $classes ) );
            next unless defined $type && $type ne 'Unknown';

            _set_type( $graph, $node, $type );
        }
    }
    return;
}

# _floor_calls(\%graphs) -> how many calls of a sub nothing typed were given
# their context's own type: a scalar, a list, or nothing. (perigrin,
# 2026-12-27: every perl sub gives a List of Scalars, nothing, or never returns.)
sub _floor_calls {
    my ($graphs) = @_;
    my $n = 0;
    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        for my $node ( _untyped( $graph, 'Call' ) ) {
            next if $node->dispatch_kind !~ /\A(?:direct|indirect|method|dynamic_method)\z/ || $node->stamp->plain->name ne 'Unknown';
            my $want = $node->want // 'caller';
            _set_type( $graph, $node, $want eq 'scalar' ? 'Scalar' : $want eq 'void' ? 'Void' : 'List' );
            $n++;
        }
    }
    return $n;
}

# _call_type_in($call, $want, \%graphs, \%seen) -> the type a call gives where
# $want ('scalar', 'list', 'void', or 'caller': either) is wanted of it: the
# union over every sub it can reach; None where each always dies; undef where
# one is not known.
sub _call_type_in {
    my ( $call, $want, $graphs, $seen ) = @_;
    $want //= 'caller';
    if ( $want eq 'caller' ) {
        my ( $one, $many ) = map { _call_type_in( $call, $_, $graphs, $seen ) } qw(scalar list);
        return $one && $many && $one == $many ? $one : undef;
    }
    my $kind = $call->dispatch_kind // '';
    my $subs = $kind eq 'method' ? _reachable_subs( $call, $graphs )
             : $kind eq 'direct' && $graphs->{ $call->name // '' } ? [ $call->name ]
             : $kind eq 'indirect' ? _sub_of_a_ref( $call->v1_inputs->[0], $graphs ) : undef;
    my $none = SoN::MOP::Type->named('None');
    my $type = $subs ? $none : $kind eq 'method' ? _perls_own_type($call) : undef;
    for my $sub ( $subs ? @$subs : () ) {
        my $gives = _return_type_in( $sub, $want eq 'void' ? 'list' : $want, $graphs, $seen );
        $type = $gives && $type ? $type->join($gives) : undef;
        last unless $type;
    }
    return $want eq 'void' && !( $type && $type == $none ) ? SoN::MOP::Type->named('Void') : $type;
}

# _sub_of_a_ref($value, \%graphs) -> [ the one sub `\&name` is of ], where none
# is made in its stead; undef for any other value.
sub _sub_of_a_ref {
    my ( $value, $graphs ) = @_;
    my $code = $value isa SoN::IR::Node::Ref ? $value->v1_inputs->[0] : undef;
    return undef unless $code isa SoN::IR::Node::Constant && ( $code->const_type // '' ) eq 'code' && $graphs->{ $code->value };
    return SoN::FromOptree::ModSets::may_be_made( $code->value =~ s/.*:://r ) ? undef : [ $code->value ];
}

# _perls_own_type($call) -> the type of a call of perl's own `can`, `isa` or
# `DOES`, where no class of the program has or may make one; undef otherwise.
sub _perls_own_type {
    my ($call) = @_;
    my $type = B::SoN::TypeLibrary::perls_method( $call->name ) // return undef;
    return $type unless SoN::FromOptree::ModSets::_user_subs()->{ $call->name } || SoN::FromOptree::ModSets::_user_subs()->{AUTOLOAD}
        || SoN::FromOptree::ModSets::_subs_elsewhere()->{ $call->name } || SoN::FromOptree::ModSets::may_be_made( $call->name );
    return undef;
}

# _return_type_in($sub, $want, \%graphs, \%seen) -> the type a sub's graph
# gives to a 'scalar' or 'list' caller: the union of each way to its Return
# that does not die (None: they all do); undef where one is not known.
sub _return_type_in {
    my ( $sub, $want, $graphs, $seen ) = @_;
    my $key = "$want $sub";
    return $RETURNS{$key} if exists $RETURNS{$key};
    return undef if $seen->{$key};    # (what it gives is what it gives itself)
    my @returns = $graphs->{$sub}->returns->@*;
    return undef unless @returns == 1 && $returns[0] isa SoN::IR::Node::Return;
    my $ret  = $returns[0];
    my @ways = ( [ $want eq 'scalar' ? $ret->scalar_value // $ret->value : $ret->value, $ret->control_in ] );
    my ( %been, @types );
    while ( my $way = shift @ways ) {
        my ( $value, $at ) = @$way;
        next if SoN::FromOptree::_ends_dead($at);
        # (one merge, of the paths and of what each gives; to a list, an eval that dies gives none)
        if ( !( $want eq 'list' && _may_be_many($value) ) && $value isa SoN::IR::Node::Phi && $at isa SoN::IR::Node::Region && $value->region && $value->region == $at
            && $value->v1_inputs->@* == $at->v1_inputs->@* && !$been{ Scalar::Util::refaddr($value) }++ )
        {
            push @ways, map { [ $value->v1_inputs->[$_], $at->v1_inputs->[$_] ] } keys $at->v1_inputs->@*;
            next;
        }
        push @types, _value_type_in( $value, $want, $graphs, { ( $seen // {} )->%*, $key => 1 } );
    }
    my $type = SoN::MOP::Type->named('None');
    # (to a list, one that is a list settles it)
    if ( $want eq 'list' && grep { $_ && $_->name eq 'List' } @types ) { $type = SoN::MOP::Type->named('List') }
    else { $type = $type && $_ ? $type->join($_) : undef for @types }
    return $RETURNS{$key} = $type;
}

# _value_type_in($value, $want, ...) -> the type of a sub's value as its caller has it.
sub _value_type_in {
    my ( $value, $want, $graphs, $seen ) = @_;
    return undef unless $value isa SoN::IR::Node;
    return _call_type_in( $value, $want, $graphs, $seen )
        if $value isa SoN::IR::Node::Call && ( $value->want // '' ) eq 'caller' && $value->dispatch_kind ne 'builtin';
    # (a list's scalar face: its last value, or a count)
    $value = $value->v1_inputs->[0] if $want eq 'scalar' && $value isa SoN::IR::Node::Coerce && ( $value->from_repr // '' ) eq 'List';
    return undef if $want eq 'list' && _may_be_many($value);
    my $empty = $value isa SoN::IR::Node::ArrayLiteral && !$value->v1_inputs->@*;
    my $type  = $value->stamp // return undef;
    return undef if $type->name eq 'Unknown';
    return $type unless $type->plain->name =~ /\A(?:List|Array|Hash|Void)\z/;
    return SoN::MOP::Type->named('List') if $want eq 'list';
    return $empty ? SoN::MOP::Type->named('Undef') : undef;
}

# _may_be_many($value) -> true for a value of a scalar's type that is none or
# several to a list: a match's captures, a builtin's list, what an eval that
# dies leaves; or a choice one of whose arms is.
sub _may_be_many {
    my ( $value, $seen ) = @_;
    return 0 if !( $value isa SoN::IR::Node ) || $seen->{ Scalar::Util::refaddr($value) }++;
    return 1 if $value isa SoN::IR::Node::RegexMatch || $value isa SoN::IR::Node::Match;
    return ( $value->want // '' ) ne 'scalar' && B::SoN::TypeLibrary::list_in_list( $value->name ) if $value isa SoN::IR::Node::Call && $value->dispatch_kind eq 'builtin';
    return 1 if $value isa SoN::IR::Node::Phi && $value->region && $value->region isa SoN::IR::Node::Region && defined $value->region->eval_entry;
    return 0 unless _is_merge_node($value) || $value isa SoN::IR::Node::TernaryExpr;
    return scalar grep { _may_be_many( $_, $seen ) } $value->v1_inputs->@*;
}

# _reachable_subs($call, \%graphs) -> [ the names of the graphs a method call
# can run, sorted ], or undef when they cannot all be known. A receiver whose
# type names its class reaches that class's method and any override below it;
# a class's name, that class's alone; any other, every sub of that name.
sub _reachable_subs {
    my ( $call, $graphs ) = @_;
    my $name  = $call->name;
    my $later = SoN::FromOptree::ModSets::made_later();
    my ( $in, $super, $bare ) = $name =~ /\A(.+?)::(SUPER::)?(\w+)\z/ ? ( $1, $2, $3 ) : ( undef, undef, $name );
    return undef if SoN::FromOptree::ModSets::may_be_made($bare);
    my %found;
    # (a class's method, by perl's own search; false when what it finds has no graph)
    my $find = sub ( @from ) {
        for my $class ( @from, 'UNIVERSAL' ) {
            no strict 'refs';
            next unless exists &{"${class}::$bare"};
            my $home = eval { my $gv = B::svref_2object( \&{"${class}::$bare"} )->GV; $gv->STASH->NAME . '::' . $gv->NAME };
            my ($key) = grep { defined && $graphs->{$_} } "${class}::$bare", $home;
            return defined $key ? $found{$key} = 1 : 0;
        }
        # (none: the call dies, if the class's parents stay as they are)
        no strict 'refs';
        return @from && SoN::ClassAux::is_class( \%{"$from[0]::"} ) && !exists &UNIVERSAL::AUTOLOAD && !grep { exists &{"${_}::AUTOLOAD"} } @from;
    };
    my $classes = _receiver_types($call);
    if ( defined $in || $classes ) {
        # (a package's parents may change as the program runs; a class's cannot)
        my @at = defined $in ? $in : @$classes;
        return undef if $later->{isa} && grep { no strict 'refs'; !SoN::ClassAux::is_class( \%{"${_}::"} ) } @at;
        for my $class (@at) {
            my @isa = mro::get_linear_isa($class)->@*;
            shift @isa if $super;
            return undef unless $find->(@isa);
        }
        return [ sort keys %found ];
    }
    return undef if SoN::FromOptree::ModSets::_subs_elsewhere()->{$bare} || B::SoN::TypeLibrary::is_handle_method($bare)
        || B::SoN::TypeLibrary::perls_method($bare);
    # (perl's own B, which only a program that names it has objects of)
    return undef if $later->{uses_b} && do { no strict 'refs'; grep { /::\z/ && exists &{"B::$_$bare"} } keys %B:: };
    my $subs = SoN::FromOptree::ModSets::_user_subs();
    return undef if $subs->{AUTOLOAD} || !$subs->{$bare};
    for my $cv ( $subs->{$bare}->@* ) {
        my $gv  = $cv->GV;
        my $key = $gv->STASH->NAME . '::' . $gv->NAME;
        return undef unless $graphs->{$key};
        $found{$key} = 1;
    }
    return [ sort keys %found ];
}


# _receiver_types($call) -> [ the classes a method call's receiver can be of ],
# or undef when nothing says.
sub _receiver_types {
    my ($call) = @_;
    # (a constructor's arguments by name leave no place for its class)
    return [ $call->class_name ] if $call->name eq 'new' && ( $call->param_names // [] )->@*;
    my $of = $call->v1_inputs->[0] // return undef;
    if ( $of isa SoN::IR::Node::Constant ) {
        my $class = ( $of->const_type // '' ) eq 'string' ? $of->value : undef;
        no strict 'refs';
        return defined $class && $class =~ /\A\w+(?:::\w+)*\z/ && %{"${class}::"} ? [$class] : undef;
    }
    my $had  = _receiver_classes($call);
    my $type = $of->stamp;
    my @of   = grep { $_->name ne 'Undef' } $type ? $type->members->@* : ();    # (undef has no methods: the call dies)
    return $had if !@of || grep { !$_->can('class') } @of;
    my %all = map { ( $_ => 1 ) } map { ( $_, mro::get_isarev($_)->@* ) } map { $_->class } @of;
    return [ grep { $all{$_} } $had ? @$had : sort keys %all ];
}

# _receiver_classes($call) -> [ the classes that have every method already
# called on this call's receiver, on every path to it ], or undef when no such
# call says. Those calls returned, so the receiver has the method.
sub _receiver_classes {
    my ($call) = @_;
    return $RECEIVER{ Scalar::Util::refaddr($call) } //= do {
        my $of = $call->v1_inputs->[0];
        my %with;    # a call on the same value => { the classes it could have been of }
        # (a place is read anew at each call, which may find another value there)
        for my $c ( $of->can('place') && $of->place ? () : $of->consumers->@* ) {
            next unless $c isa SoN::IR::Node::Call && $c->dispatch_kind eq 'method' && $c != $call
                && $c->v1_inputs->@* && $c->v1_inputs->[0] == $of;
            my $classes = _classes_with( $c->name ) // next;
            $with{ Scalar::Util::refaddr($c) } = $classes;
        }
        my ( $all, %seen );
        for ( my $at = $call->control_in; %with && $at && !$seen{ Scalar::Util::refaddr($at) }++; $at = _dominator($at) ) {
            my $has = $with{ Scalar::Util::refaddr($at) } // next;
            $all = $all ? { map { ( $_ => 1 ) } grep { $has->{$_} } keys %$all } : $has;
        }
        \( $all ? [ sort keys %$all ] : undef );
    }->$*;
}

# _dominator($control) -> the control node every path to $control passed last.
sub _dominator {
    my ($at) = @_;
    return $at->control_in unless $at isa SoN::IR::Node::Region || $at isa SoN::IR::Node::Loop || $at isa SoN::IR::Node::Proj;
    my @in = grep { defined } $at->v1_inputs->@*;
    # (a loop is entered by its first way in; a merge of one way is that way)
    return $in[0] if @in == 1 || !( $at isa SoN::IR::Node::Region );
    return $at->head // $at->eval_entry;
}

# _classes_with($name) -> { class => 1 } of the classes that have a method, or
# undef where a call of it that returned does not prove an object of one of
# them: perl lets only an object of the class run a `method`, but any class's
# name run a `sub`.
my %WITH;
sub _classes_with {
    my ($name) = @_;
    return $WITH{$name} if exists $WITH{$name};
    my $subs = SoN::FromOptree::ModSets::_user_subs();
    return $WITH{$name} = undef if $name =~ /::/ || !$subs->{$name} || $subs->{AUTOLOAD} || SoN::FromOptree::ModSets::may_be_made($name)
        || SoN::FromOptree::ModSets::_subs_elsewhere()->{$name} || B::SoN::TypeLibrary::is_handle_method($name)
        || grep { !( $_->CvFLAGS & B::CVf_IsMETHOD() ) } $subs->{$name}->@*;
    return $WITH{$name} = { map { ( $_ => 1 ) } map { ( $_, mro::get_isarev($_)->@* ) } map { $_->STASH->NAME } $subs->{$name}->@* };
}

# _stamp_literal_subscripts(\%graphs) -- give a subscript of a LITERAL aggregate
# the type of the elements it could select.
#
# WHAT WAS WRONG. An anonymous aggregate's elements are its own input nodes, and
# each already carries a stamp. `$a[1]` where `@a = (1,2,3)` is Int, determined
# entirely by data the producer is holding at the time it builds the Subscript.
# It went to the wire Unknown. Measured over chalk's 231 corpus cases, 27 of 233
# wire Unknowns were subscripts of an aggregate whose operands were both typed.
#
# THREE THINGS MAKE THE OBVIOUS VERSION UNSOUND, and each was reachable in the
# corpus. All three are why this reads more than just the element list:
#
# 1. THE AGGREGATE MUST NOT HAVE BEEN WRITTEN THROUGH. `my @a=(1,2,3); $a[0]="s";
#    say($a[0])` builds the read with the STORE as its memory input, not
#    MemStart. The literal no longer describes the array, and answering Int
#    there is a miscompile -- the value is Str. So this only speaks when memory
#    is still at MemStart (or absent): the aggregate is provably unwritten.
#
# 2. THE ELEMENT TYPES ARE JOINED, NOT INDEXED. Answering with element $i's
#    exact type is more precise and it is WRONG here for the same reason as (1),
#    only harder to see: a later store the walk has not linked would silently
#    invalidate a per-slot claim, while the join over all elements stays true
#    for whichever slot is read. join is exactly the safe-supertype
#    operation, so `(1,"x")` reads Str rather than sampling Int from slot 0.
#
# 3. A READ THAT IS NOT THERE YIELDS undef, NOT AN ELEMENT. `(1,2)[5]` is not
#    Int, and neither is `{a=>1}{z}`. This is ONE rule over both container
#    kinds, and having written it for array indices only was a miscompile:
#    hashes had no membership test at all, so `$h{z}` took the value join and
#    printed 0 where perl prints an empty line (chalk's behavioural gate,
#    references.md R10). A provably-absent read is stamped Undef -- a real
#    lattice member, and the true answer. A COMPUTED index or key cannot be
#    decided either way and stays Unknown.
#
# HASH VALUES ONLY. A hash literal interleaves keys and values in its inputs, so
# the values sit at ODD offsets. Joining the keys in too would make `{a=>1}`
# read Str and quietly mistype every integer-valued hash.
sub _stamp_literal_subscripts {
    my ($graphs) = @_;

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        next if _settled( '_stamp_literal_subscripts', $graph );
        for my $node ( _untyped( $graph, 'Subscript' ) ) {
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';

            my $type = _literal_element_type($node);
            next unless defined $type;

            _set_type( $graph, $node, $type );
        }
    }
    return;
}

# _literal_element_type($subscript) -- the type this subscript's read could
# yield, or undef when that is not decidable from the literal alone.
#
# MEMBERSHIP IS THE SAME QUESTION FOR BOTH CONTAINER KINDS, and missing that
# for hashes was a MISCOMPILE. The first version bounds-checked array indices
# and read a hash by joining its values with no membership test at all, so
# `my %h=(a=>1,b=>2); say($h{z})` stamped Int and printed 0 where perl prints
# an empty line (caught by chalk's behavioural gate, references.md R10).
#
# A MISSING KEY AND AN OUT-OF-RANGE INDEX ARE ONE FACT: the read yields undef,
# so no element type describes it. The value join was not wrong in R10 -- Int
# really is the join of 1 and 2 -- it simply did not apply, because the key was
# not there. Both are answered UNDEF rather than refused: undef is what the read
# yields, it is a real lattice member, and it is knowable statically here. That
# keeps a fact rather than discarding it, and join(Undef, Int) widens correctly
# to Scalar if the read later merges with a defined arm.
# _before_pinned_reads($mem) -> the memory before any reads pinned only
# because they may die (FromOptree's %PINNED_MAY_DIE): such a read is the
# version after it, and changes nothing.
sub _before_pinned_reads {
    my ($mem) = @_;
    $mem = $mem->v1_inputs->[-1]
        while $mem && $SoN::FromOptree::PINNED_MAY_DIE{ Scalar::Util::refaddr($mem) };
    return $mem;
}

sub _literal_element_type {
    my ($node) = @_;
    my $inputs = $node->v1_inputs // [];
    my ( $agg, $index, $mem ) = $inputs->@[ 0, 1, 2 ];
    return undef unless defined $agg && defined $index;
    $mem = _before_pinned_reads($mem);

    # Rule 1: an aggregate that has been stored through is no longer described
    # by its literal. Only an unwritten one (memory still at MemStart, or no
    # memory input at all) may be read this way.
    return undef if defined $mem && !$mem->isa('SoN::IR::Node::MemStart');

    return undef unless $index->isa('SoN::IR::Node::Constant');

    my $is_array = $agg->isa('SoN::IR::Node::ArrayLiteral');
    my $is_hash  = $agg->isa('SoN::IR::Node::HashLiteral');
    return undef unless $is_array || $is_hash;

    my @elems = ( $agg->v1_inputs // [] )->@*;

    # AN INPUT CAN STAND FOR MORE THAN ONE ELEMENT, and this code counts
    # INPUTS. A slice FLATTENS into its container, so `my @t = @_[-2,-1]` is
    # ArrayLiteral(Slice) -- one input holding two elements -- and reading the
    # input count as the element count answered from a 1-element array:
    #
    #     $t[1]  index 1 > $#elems(0)  ->  'Undef'   MISCOMPILE, perl gives 4
    #     $t[0]  element 0's stamp     ->  'List'    wrong in KIND: one slot
    #                                                of an array is a scalar
    #
    # THE ARITY IS THE UNDECIDABLE THING, not the type. A `List`-stamped input
    # stands for an unknown NUMBER of elements, so neither the bounds check nor
    # the element join has a basis -- refuse and let the floor answer Scalar,
    # which is true of any single slot. (Array and Hash are List's children and
    # flatten the same way; a plain literal's inputs are one element each and
    # are unaffected, which is what keeps `(1,2,3)[1]` narrowing to Int.)
    # Unknown is no more countable: a call stamped Unknown (`unpack`) may
    # return many elements.
    for my $e (@elems) {
        my $et = ( $e && $e->can('stamp') && $e->stamp ) ? $e->stamp->plain->name : '';
        return undef if $et eq 'List' || $et eq 'Array' || $et eq 'Hash' || $et eq 'Unknown';
    }

    my @values;

    if ($is_array) {
        my $i = $index->value;
        # Only a plain non-negative integer literal is decidable: a negative
        # index counts from the end, and a non-integer is not an index at all.
        return undef unless defined $i && $i =~ /^[0-9]+$/;
        # Rule 3: past the end yields undef, and that is knowable.
        return 'Undef' if $i > $#elems;
        @values = @elems;
    }
    else {
        # Hash: keys sit at EVEN offsets and values at odd ones.
        #
        # The key must be a literal AND present. A computed key cannot be
        # decided here at all -- not the absent case, so it refuses rather than
        # answering Undef.
        my $want = $index->value;
        return undef unless defined $want;

        my $found = 0;
        my $decidable = 1;
        for my $k ( 0 .. $#elems ) {
            next if $k % 2;
            my $key = $elems[$k];
            # A non-literal key means the key set is not known, so absence
            # cannot be concluded from not matching it.
            unless ( $key && $key->isa('SoN::IR::Node::Constant') ) {
                $decidable = 0;
                last;
            }
            my $kv = $key->value;
            $found = 1 if defined $kv && $kv eq $want;
        }
        return undef unless $decidable;
        return 'Undef' unless $found;

        @values = @elems[ grep { $_ % 2 } 0 .. $#elems ];
    }
    return undef unless @values;

    # Rule 2: join, do not sample.
    my $joined;
    for my $v (@values) {
        my $st = $v ? $v->stamp : undef;
        return undef unless $st;
        $joined = defined $joined ? $joined->join($st) : $st;
    }
    return $joined;
}


# _is_merge_node($node) -- does this node yield one of its inputs unchanged?
#
# The set is deliberately CLOSED and small. A node belongs here only if it
# selects among its operands rather than computing from them: adding one that
# computes (Add, Concat) would stamp a result with an operand's type and be
# wrong. TernaryExpr is absent because its first input is the CONDITION, not a
# candidate value -- joining that in would drag Boolean into every select.
sub _is_merge_node {
    my ($node) = @_;
    return 1 if $node->isa('SoN::IR::Node::Phi');
    return 1 if $node->isa('SoN::IR::Node::And');
    return 1 if $node->isa('SoN::IR::Node::Or');
    return 1 if $node->isa('SoN::IR::Node::DefinedOr');
    return 0;
}

# _stamp_merges(\%graphs) -- stamp every node that YIELDS ONE OF ITS ARMS with
# the join of those arms.
#
# ONE RULE, FOUR NODE KINDS. A Phi yields whichever arm's edge was taken. `&&`
# and `||` yield one operand or the other; so does `//`. None of them computes a
# new value, so in every case the result type is the join of the candidates --
# the same question, and join is the answer to all of it.
# Treating them separately would be four spellings of one rule.
#
# WHAT WAS WRONG. The join was already being applied at TWO construction sites
# -- _patch_loop_phi for a loop-carried slot, and the guarded-loop merge path --
# but nowhere else, so an ordinary if/else merge reached the wire Unknown even
# with both arms Int constants, and `$a // $b` over two Ints did too. Measured
# over chalk's 231 corpus cases: 19 Phis and 8 logical-ops whose inputs were ALL
# already stamped. This generalises what those two sites do rather than adding a
# new rule.
#
# THE LOGICAL OPS ARE WHY THIS RUNS TO FIXPOINT ACROSS KINDS, not just within
# Phi: a `//` feeding a merge leaves the Phi poisoned until the `//` itself is
# typed. Measured -- the corpus's `my $x = $a // 0; if (...) { $x = 1 }` case had
# a correctly-poisoned Phi whose real root was an Unknown DefinedOr.
#
# TO FIXPOINT, because a Phi may feed another Phi -- a merge inside a merge, an
# elsif chain, a merge whose arm is a loop-carried value. One pass stamps the
# innermost, the next stamps what reads it. Iterating until nothing changes is
# what carries a type up a nested chain; a single pass leaves the outer merges
# Unknown, which is the shape the corpus's nested-if cases have.
#
# AN UNKNOWN INPUT POISONS THE RESULT, and must: join(Int, Unknown) is Unknown.
# Taking the typed arm instead would assert a type the other path cannot
# support. That is the same rule _patch_loop_phi's _is_narrowed guard enforces,
# and it is why this only speaks when EVERY input is narrowed.
#
# The bound is a backstop, not a schedule: the lattice has finite height and a
# join only ever moves up it, so this converges in a couple of passes. A run
# that hits the bound means the lattice or an input mutated under it, and
# stopping is better than spinning.
sub _stamp_merges {
    my ($graphs) = @_;

    my $ROUNDS = 10;
    for my $round ( 1 .. $ROUNDS ) {
        my $changed = 0;
        for my $gname ( sort keys $graphs->%* ) {
            my $graph = $graphs->{$gname} or next;
            next if _settled( '_stamp_merges', $graph );
            for my $node ( _untyped($graph) ) {
                next unless _is_merge_node($node);
                next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';

                my @inputs = ( $node->v1_inputs // [] )->@*;
                next unless @inputs;

                my $joined;
                my $ok = 1;
                for my $in (@inputs) {
                    my $st = $in ? $in->stamp : undef;
                    # Every input must SAY something. An Unknown arm makes the
                    # join Unknown, so there is nothing to record and nothing
                    # gained by writing it back.
                    unless ( defined $st && $st->name ne 'Unknown' ) {
                        $ok = 0;
                        last;
                    }
                    $joined = defined $joined
                        ? $joined->join($st)
                        : $st;
                }
                next unless $ok && $joined && $joined->name ne 'Unknown';

                _set_type( $graph, $node, $joined );
                $changed++;
            }
        }
        last unless $changed;
    }
    return;
}


# _stamp_derived(\%graphs) -- stamps a node can compute from what it already
# holds: its own attributes, or the kind of its single operand.
#
# WHAT WAS WRONG. Three separate one-line answers the producer had in hand:
#
#   \@a          a reference to an array is an ArrayRef -- the operand node is
#                right there as the input, and its kind IS the answer
#   qr/foo/      the producer wrote const_type => 'regex' into this node's OWN
#                attributes and then stamped the node Unknown
#   $n * 2       arithmetic over two stamped operands is decidable
#   $a[0] = 42   an assignment yields the value it STORED, so it takes the RHS
#                type -- the reason `$x = $y = 5` works
#
# ONLY PROPAGATES. An untyped operand leaves the result untyped: arithmetic
# widens what it is given and invents nothing. `f() * 2` where f is untyped
# stays Unknown, and has a test saying so.
sub _stamp_derived {
    my ($graphs) = @_;

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        next if _settled( '_stamp_derived', $graph );
        for my $node ( _untyped($graph) ) {
            next unless $node->isa('SoN::IR::Value');
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';

            my $type = _derived_type($node);
            next unless defined $type;

            _set_type( $graph, $node, $type );
        }
    }
    return;
}

# _derived_type($node) -- the type this node can work out for itself (its name,
# or an assignment's value's very type), or undef.
sub _derived_type {
    my ($node) = @_;
    my $op     = $node->operation;
    my @inputs = ( $node->v1_inputs // [] )->@*;

    # A compiled regex says so in its own const_type.
    if ( $op eq 'Constant' ) {
        my $ct = $node->can('const_type') ? $node->const_type : undef;
        return 'Regex' if defined $ct && $ct eq 'regex';
        return undef;
    }

    # \OPERAND: the reference kind follows the operand's kind.
    if ( $op eq 'Ref' ) {
        my $inner = $inputs[0] or return undef;
        my $it = $inner->stamp ? $inner->stamp->plain->name : '';
        return 'ArrayRef'  if $it eq 'ArrayRef'  || $it eq 'Array';
        return 'HashRef'   if $it eq 'HashRef'   || $it eq 'Hash';
        return 'CodeRef'   if $it eq 'CodeRef'   || $it eq 'Code';
        # `\*STDOUT` is a GlobRef. Without this arm it fell to the ScalarRef
        # default below -- a reference to a filehandle described as a reference
        # to a plain scalar.
        return 'GlobRef'   if $it eq 'GlobRef'   || $it eq 'Glob';
        # A reference to a plain scalar is a ScalarRef; anything still Unknown
        # stays Unknown rather than being called a bare Ref, which would claim
        # more than is known about what it points at.
        return 'ScalarRef' if $it ne '' && $it ne 'Unknown';
        return undef;
    }

    # AN ASSIGNMENT YIELDS THE VALUE IT STORED, which is why `$x = $y = 5`
    # works -- SoN::IR::Value's own comment says so ("an assignment's result is
    # the stored value"). So the stamp is the RHS's, NOT the target's: storing a
    # Str into a slot that held an Int yields Str, and taking the lvalue's type
    # would be wrong in exactly that case.
    #
    # inputs are [lvalue, rvalue]. A single-input Assign is a declaration form
    # with no separate stored value, so there is nothing to take.
    if ( $op eq 'Assign' || $op eq 'CompoundAssign' ) {
        return undef unless @inputs == 2;
        my $rhs = $inputs[1] or return undef;
        my $st  = $rhs->stamp or return undef;
        return undef if $st->name eq 'Unknown';
        return $st;
    }

    # WHATEVER THE SIGNATURES SAY. TypeLibrary owns the whole rule -- a fixed
    # result outright, a join capped at what the operator can yield -- so this
    # only has to hand it the key and the operand types.
    #
    # ARITY-AGNOSTIC, because result_for is. This arm previously required
    # exactly two operands, which silently made every UNARY join entry DEAD:
    # `Negate` is in the join set and never reached this code, so it agreed
    # with FromOptree's %RESULT_STAMP on paper while being unable to execute.
    #
    # A BUILTIN CALL IS KEYED BY ITS NAME, not by the node ~180 optree ops
    # share. This is where a builtin whose operands were narrowed after the
    # walk gets the answer the walk could not give -- `abs $n` becomes Int once
    # $n does, the same way `-$n` does.
    my $key = $op;
    if ( $op eq 'Call' && ( $node->dispatch_kind // '' ) eq 'builtin' ) {
        my $name = $node->name // return undef;
        $key = [ 'Call', $name ];
    }

    # ONLY WHAT THE OPERANDS DECIDE. This pass fills Unknowns from operand
    # types; a FIXED result is not a fact about operands, and answering one
    # here would stamp inside the fixpoint what a later floor pass deliberately
    # stamps after it (see _floor_element_removals for what that broke).
    #
    # ASKED, NOT REIMPLEMENTED. `result_is_join` used to be public for exactly
    # this test -- a boolean about the CALLER'S algorithm, which its own header
    # calls the wrong shape. result_for already draws the line: an op with a
    # fixed result answers with NO operands, and one whose result is a join
    # cannot. So the question is asked in the vocabulary of answers.
    return 'Int' if $op =~ /\A(?:Add|Subtract|Multiply|Divide|Modulo)\z/ && $node->integer;    # (`use integer`)

    return undef if defined B::SoN::TypeLibrary::result_for($key);

    my @types = map { $_ && $_->stamp ? $_->stamp->plain->name : undef } @inputs;
    return B::SoN::TypeLibrary::result_for( $key, @types );
}


# The operator signatures live in B::SoN::TypeLibrary -- what each op requires
# of its operands, what it yields, and whether that result varies with the
# operands. This file previously carried a partial copy of the input half as
# `%OPERAND_REQUIRES`, and NodeFactory carries another of the fixed-result half
# as `%SELF_TYPED_OPS`. See that module's header for why the copy exists and
# what obliges it to track chalk's.

# _count_unknown_stamps(\%graphs) -- how many Value nodes are still untyped.
#
# The fixpoint's progress measure. Every pass only ever REPLACES an `Unknown`
# with a narrower type, so this count falls monotonically and reaching a
# steady state means no pass can make further progress.
sub _count_unknown_stamps {
    my ($graphs) = @_;
    my $n = 0;
    for my $gname ( keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        # (one that another graph holds too may have its type from there)
        $n += grep { $_->isa('SoN::IR::Value') && $_->stamp->name eq 'Unknown' } _untyped($graph);
    }
    return $n;
}

# The consumers that take a value as it is AND can tell an undef from the
# "" or 0 a typed reading makes of it: they test it, or hand it on to one
# that may. An Increment, a print, a concat read it as their reading does.
our %SEES_UNDEF = map { $_ => 1 } qw(
    Defined DefinedOr Call Return Phi ArrayLiteral HashLiteral Assign VarDecl);

# _infer_backward(\%graphs) -- type a value from what its USES require.
#
# WHAT WAS MISSING. Every other pass runs FORWARD: operands to result, refusing
# when an operand is Unknown. That leaves a value with NO forward seed untyped
# forever -- a sub parameter, a `:param` field. Nothing flows in, so nothing
# forward can decide it.
#
# But a use site CONSTRAINS its operands. `$x + 1` puts `$x` in numeric context,
# so `$x` is Num -- from the BODY ALONE, with no callsite. That is the
# information the producer was holding and never asked for.
#
# THE MEET IS THE OPERATION. A value carries what its declaration gives it (a
# scalar slot is `Scalar`) and its uses impose a requirement; the type is
# meet(declared, required). meet(Scalar, Num) = Num. This is the first caller of
# meet in the codebase -- forward passes join, this one meets.
#
# `Num` AND NOT `Int`, even though the corpus calls `add1(5)`. `add1(0.5)` is
# legal and nothing in the body excludes it, so Int would be unsound. Narrowing
# to Int needs the CALLSITE, which is a separate pass over a different edge.
#
# ONLY VALUES WITH NO FORWARD ANSWER. A node the forward passes already typed
# keeps that type -- this fills gaps, it does not overrule. And a value no
# constraining op consumes stays Unknown: the pass reads requirements, it does
# not invent them.
#
# ONE SWEEP: a requirement is read off the graph's edges and the ops' signatures,
# never off a stamp, so nothing typed since makes a new one.
sub _infer_backward {
    my ($graphs) = @_;

    for my $gname ( sort keys $graphs->%* ) {
        my $graph = $graphs->{$gname} or next;
        my @open = grep { $_->isa('SoN::IR::Value') && _is_backward_inferable($_) } _untyped($graph) or next;

        # Collect, per value node, the requirements its consumers impose.
        my %required;    # node id => type
        # ...and which values a consumer takes AS THEY ARE: `defined`, a
        # call's argument, a return, a store, a merge (%SEES_UNDEF) -- no
        # requirement at all. Typed by its other uses, such a read claimed a reading the
        # value need not have: `$v =~ /x/` made $v Str, and the undef a
        # caller passed reached `g($v)` as "", defined (chalk printed "-d"
        # for perl's "-u"). A Coerce is transparent, as below, and an
        # Assign's or VarDecl's target slot is not a use of the value.
        my %raw;         # node id => 1
        # ...for a PARAMETER: what a caller passed, which may be undef --
        # a Parameter, or a variable `my (...) = @_` or `shift` binds.
        my %param;       # symbol => 1
        my %raw_sym;     # symbol => 1: a place of it is taken as it is
        for my $node ( $graph->nodes('Assign')->@* ) {
            my @in = ( $node->v1_inputs // [] )->@*;
            my $src = $in[-1];
            my $from_args = Scalar::Util::blessed($src) && ( $src->operation eq 'ArgsSource'
                || $SoN::FromOptree::ARGS_COPY{ Scalar::Util::refaddr($src) }
                || ( $src->operation eq 'Call' && ( $src->name // '' ) eq 'shift'
                     && grep { Scalar::Util::blessed($_) && $_->operation eq 'ArgsSource' } ( $src->v1_inputs // [] )->@* ) );
            next unless $from_args;
            $param{ $_->symbol // '' } = 1
                for grep { Scalar::Util::blessed($_) && $_->operation eq 'LexicalAccess' } @in[ 0 .. $#in - 1 ];
        }
        for my $node ( $graph->nodes->@* ) {
            my $op_name = B::SoN::TypeLibrary::type_key($node);
            my @inputs  = ( $node->v1_inputs // [] )->@*;
            my $targets = $node->operation eq 'Assign'
                ? ( ( $node->can('targets') ? $node->targets : undef ) // 1 )
                : $node->operation eq 'VarDecl' ? 1 : 0;
            for my $i ( 0 .. $#inputs ) {
                my $want = B::SoN::TypeLibrary::operand_type( $op_name, $i );
                unless (defined $want) {
                    my $raw = $inputs[$i];
                    # (A PLACE handed on is the variable handed on: every read of
                    # it may be what the promotion pass hands the call instead)
                    $raw_sym{ $raw->symbol // '' } = 1
                        if Scalar::Util::blessed($raw) && $raw->operation eq 'LexicalAccess' && $raw->can('place') && $raw->place
                        && $SEES_UNDEF{ $node->operation } && $i >= $targets;
                    $raw{ $raw->id } = 1
                        if Scalar::Util::blessed($raw) && $raw->isa('SoN::IR::Value')
                        && $SEES_UNDEF{ $node->operation } && $i >= $targets
                        # (the copy `my (...) = @_` itself is not a use of the argument)
                        && !( $node->operation eq 'Assign' && $SoN::FromOptree::ARGS_COPY{ Scalar::Util::refaddr($raw) } );
                    next;
                }
                my $operand = $inputs[$i] or next;
                next unless $operand->isa('SoN::IR::Value');

                # A COERCE IS TRANSPARENT TO A REQUIREMENT. The producer
                # already inserts Coerce(X -> Str) for a string context, so
                # `$s . "!"` has the Concat consuming a Coerce, not $s --
                # and the requirement would stop at a node that is already
                # Str. Descend to the value UNDERNEATH: it is the one with
                # no forward seed, and the one the requirement is about.
                # Measured: without this, numeric contexts type their
                # parameter (Add takes its operand directly) and string
                # contexts do not.
                $operand = _thread_through_coerce($operand);
                next unless $operand && $operand->isa('SoN::IR::Value');

                my $w = SoN::MOP::Type->named($want);
                my $have = $required{ $operand->id };
                # Two uses of one value both constrain it: meet the
                # requirements, so the value must satisfy both.
                $required{ $operand->id }
                    = $have ? $have->meet($w) : $w;
            }
        }

        # WRITTEN ONCE, FROM Unknown, and that is the termination
        # argument rather than a missed narrowing. Every pass here shares
        # the guard, and the invariant it protects is stated at
        # _stamp_merges: "a join only ever moves up [the lattice]". A node
        # revised downward after being stamped would break the
        # monotonicity these fixpoints rely on to converge.
        #
        # IT DOES NOT LOSE THE MEET. Requirements are accumulated across
        # ALL uses first -- the loop above meets each new one into
        # %required -- so the single write is the FINAL answer, not the
        # first-seen. Measured, order does not matter:
        #
        #     length($x) + $x    Num
        #     $x + length($x)    Num
        #
        # meet(Str, Num) either way. A pass that re-narrowed on each use
        # would reach the same answer more slowly and lose the guarantee.
        for my $node (@open) {
            next unless ( $node->stamp ? $node->stamp->plain->name : '' ) eq 'Unknown';   # (a node two graphs hold)
            next if $node->operation eq 'LexicalAccess' && $raw_sym{ $node->symbol // '' } && $param{ $node->symbol // '' };
            next if $raw{ $node->id }
                && ( $node->operation eq 'Parameter'
                     || ( $node->operation eq 'LexicalAccess' && $param{ $node->symbol // '' } )
                     || $SoN::FromOptree::ARGS_COPY{ Scalar::Util::refaddr($node) } );
            # AN AGGREGATE'S DECLARATION IS ITS TYPE: nothing sits below
            # Array or Hash, so no requirement narrows it, and one that
            # contradicts it (a hash read as a string) is a coercion at
            # the use, not a fact about the container.
            my $declared = _declared_slot_type($node);
            if ( $declared && $declared->name =~ /\A(?:Array|Hash)\z/ ) {
                _set_type( $graph, $node, $declared->name );
                next;
            }
            my $want = $required{ $node->id } or next;
            next if $want->name eq 'Unknown';

            # The declared type of a scalar-slot read is `Scalar`; meeting it
            # with the requirement is what narrows. A node whose declaration
            # says nothing takes the requirement directly.
            my $result   = $declared
                ? $declared->meet($want)
                : $want;

            # None means the declaration and the use cannot both hold. That
            # is a COERCION SITE, not a type here -- leave it for the pass
            # that materialises coercions rather than stamping a bottom.
            next if $result->name eq 'None' || $result->name eq 'Unknown';

            _set_type( $graph, $node, $result->name );
        }
    }
    return;
}

# _is_backward_inferable($node) -- may a USE SITE decide this node's type?
#
# Only where the type is GENUINELY OPEN: a variable or field read, which is a
# slot whose contents nothing else in this graph describes. Everything else has
# an AUTHORITATIVE source elsewhere and must be left for the pass that consults
# it -- a Call's type is its callee's return type, a Subscript's is its
# container's element type, a Phi's is the join of its arms.
#
# THE SET IS CLOSED AND SMALL, and widening it caused a miscompile. Measured on
# chalk's gate (215 -> 199): with no restriction, `$p->left - $p->right` stamped
# both Call nodes Num from Subtract's requirement while the callee methods were
# still Unknown and method_return_types was EMPTY. The wire asserted a return
# type the callee did not have, disagreeing with the vtable ABI, and an i64 was
# reinterpreted as a double -- lli printed 1.48e-323 where perl printed 3.
#
# The rule that generalises: backward inference FILLS A HOLE. If another pass
# owns the answer, a use-site constraint is a weaker second opinion and must not
# preempt it -- the same reason this whole pass runs LAST in the sweep.
sub _is_backward_inferable {
    my ($node) = @_;
    my $op = $node->operation;
    return 1 if $op eq 'LexicalAccess';
    return 1 if $op eq 'FieldAccess';
    return 1 if $op eq 'Parameter';
    # (a copy of an argument for `my (...) = @_` is the parameter as the walk
    # leaves it -- the record's target is, once SoN::Promote rewrites it)
    return 1 if $op eq 'Subscript' && $SoN::FromOptree::ARGS_COPY{ Scalar::Util::refaddr($node) };
    return 0;
}

# _thread_through_coerce($node) -- the value a requirement is really about.
#
# A Coerce is a conversion the producer inserted, not a value with a type of its
# own to constrain. A requirement landing on one belongs to its input. Chases a
# chain (a Coerce over a Coerce) rather than one step, and bounded so a cycle
# cannot spin.
sub _thread_through_coerce {
    my ($node) = @_;
    my $hops = 0;
    while ( $node && $node->operation eq 'Coerce' && $hops++ < 8 ) {
        $node = ( $node->v1_inputs // [] )->[0];
    }
    return $node;
}

# _declared_slot_type($node) -- what the DECLARATION says this read can hold,
# independent of any use. A scalar slot holds a Scalar; that excludes Array,
# Hash, Code and Glob, so it is a real constraint and not a placeholder.
#
# THE DECLARATION IS THE PAD ENTRY, and its sigil is part of it: `my @a`
# holds an Array and `my %h` a Hash. Answering Scalar for every LexicalAccess let
# a use type the container -- `!@a` requires a List, meet(Scalar, List) is
# Scalar, and `\@a` became a ScalarRef; `my $n = %h` stamped the hash Str.
#
# Returns undef when the node kind carries no declaration to speak of, in which
# case the use-site requirement stands alone.
sub _declared_slot_type {
    my ($node) = @_;
    my $op = $node->operation;
    if ( $op eq 'LexicalAccess' ) {
        my $sigil = $node->sigil // '$';
        return SoN::MOP::Type->named( $sigil eq '@' ? 'Array' : $sigil eq '%' ? 'Hash' : 'Scalar' );
    }
    return SoN::MOP::Type->named('Scalar') if $op eq 'FieldAccess';
    return undef;
}

# _callee_return_type($call, \%classes) -- what is recorded of a sub called by
# name that has no graph here (it was refused, or is another module's), or undef.
sub _callee_return_type {
    my ( $call, $classes ) = @_;
    return undef unless ( $call->dispatch_kind // '' ) eq 'direct';
    my $name = $call->name // '';
    my ( $pkg, $bare ) = $name =~ /^(.*)::([^:]+)$/ ? ( $1, $2 ) : ( 'main', $name );
    my $rec = ( ( $classes->{$pkg} // {} )->{subs} // {} )->{$bare};
    return $rec->{return_type} if $rec && defined $rec->{return_type};

    # LAST, BECAUSE IT IS AN ASSERTION: a sub we never compiled, whose type the
    # type library declares (Test::More's `is`), or nothing does.
    return B::SoN::TypeLibrary::result_for( [ 'Call', $name ] );
}

# _emit_referenced_classes(\%graphs, \%classes) — walk the emitted graphs for
# method-dispatch Call nodes, collect their class_name, and _extract_class each
# referenced class not yet emitted. _extract_class adds the class's method
# graphs to %graphs, which may reference further classes, so re-scan to a
# fixpoint. The :isa parent of every emitted class is emitted too -- the
# backend requires a class's declared superclass to be present in the same
# graph (and an inherited method resolves through the parent's method graph).
# Emits ONLY referenced classes and their parent chains, never the whole stash.
sub _emit_referenced_classes {
    my ( $graphs, $classes ) = @_;

    no strict 'refs';

    my $filter = $_[2];
    my %scanned;   # graph keys already scanned for class refs
    while (1) {
        # Two roots feed the worklist: classes named by a method Call, and the
        # :isa parent of any class already emitted (the parent may itself carry
        # further parents / referenced classes -- the outer fixpoint closes it).
        my @refs = _referenced_class_names( $graphs, \%scanned );
        push @refs, grep { defined }
            map  { $classes->{$_}{parent} } keys $classes->%*;

        my $added = 0;
        for my $cname (@refs) {
            next if exists $classes->{$cname};

            my $stash = \%{"${cname}::"};
            next unless SoN::ClassAux::is_class($stash);
            $classes->{$cname} =
                _extract_class( $graphs, $cname, $stash );
            # A CLASS FROM ANOTHER FILE -- a parent the program `use`s -- is
            # described so a consumer can resolve methods through it, and
            # marked so an emitter loads it rather than re-declaring it.
            $classes->{$cname}{external} = 1
                if _stash_is_other_file( $cname, $stash );
            # _extract_class records the method-name -> graph-key map but does
            # not translate the method CVs (that is _walk_package's job, which
            # skipped this class because it is outside the package= filter).
            # Translate each referenced method graph now.
            _translate_class_methods( $graphs, $cname, $stash,
                $classes->{$cname}{methods} );
            # ...and its plain SUBS. This path is the ONLY thing that
            # translates CVs for an out-of-filter class (_walk_package skipped
            # it, so _record_sub never ran), and it used to reach them because
            # every non-:reader CV was recorded under {methods}. With a plain
            # sub now classified as a sub, iterating {methods} alone leaves it
            # translated NOWHERE -- measured: MyMod::helper vanished from the
            # graph set while main's Call node still named it. An unresolvable
            # callee, with no GAP and no warning.
            _translate_class_subs( $graphs, $classes, $cname, $stash );
            $added++;
        }
        last unless $added;   # fixpoint: no new class this round
    }
    return;
}

# _record_plain_parents(\%graphs, \%classes) -- A PLAIN PACKAGE THAT INHERITS
# (`use parent`, or `our @ISA = ("Base")` on the main line) is a class to a
# consumer: its methods resolve through its parent (pvm 056). One a method
# call names gets a record even with no subs of its own; one recorded for its
# subs gets its parent.
# _record_main_package(\%classes) -- MAIN IS A PACKAGE LIKE ANY OTHER
# (perigrin, 2026-11-15: "Create a Class/Package for main"): it always has a
# record, and the record names its SYMBOLS at CHECK -- each key the program
# put in %main:: (an `our`, a sub, an import: `use POSIX` makes floor), with
# the slots its glob fills (code, scalar, array, hash, io) and, for an
# imported sub, the package that defines it (code_from); a nested package
# `Foo::` as package. A key the toolchain made before the program compiled
# (%LOADED_KEYS: SIG, INC, STDOUT, ...) is symbols_unknown: plain perl may or
# may not have it, so its record claims neither. A consumer reads main's
# stash from this, as it reads any package's subs from its record.
# _emit_constructors($graphs, $classes) — each class's constructor, K::new,
# as a graph: SoN::MOP's construction protocol (T1's, the same as chalk's)
# over the class records, written as perl by SoN::MOP::ConstructGraph and
# translated as any sub is; and its field setup, K::__INITFIELDS, which new
# calls and a subclass's calls first (perl's initfields). The class record
# names both (constructor, init_fields).
sub _emit_constructors {
    my ( $graphs, $classes ) = @_;
    my $mop = SoN::MOP->new;
    for my $name ( sort keys %$classes ) {
        my $c = $classes->{$name};
        my $k = $mop->declare_class( $name, parent_name => $c->{parent}, is_class => $c->{is_class} ? 1 : 0,
            methods => scalar keys( ( $c->{methods} // {} )->%* ) );
        my @fs;
        $fs[ $_->{fieldix} ] = $_ for ( $c->{fields} // [] )->@*;
        @fs = grep { defined } @fs;
        for my $f (@fs) {
            my $sigil = substr $f->{name}, 0, 1;
            $k->declare_field( $f->{name}, sigil => $sigil, fieldix => $f->{fieldix},
                ( $f->{is_param} ? ( param_name => $f->{param_name} ) : () ),
                ( $f->{has_default} ? ( initializer => SoN::MOP::Phaser::FieldInit->new(
                    graph => $f->{default_ref}, context => $f->{default_context} ) ) : () ),
                default_unmodeled => $f->{default_unmodeled} ? 1 : 0 );
        }
        my @adj = ( $c->{adjusts} // [] )->@*;
        for my $g (@adj) { $k->declare_adjust( graph => $g ) }
    }
    for my $k ( $mop->classes ) {
        next unless $classes->{ $k->name }{is_class};
        my $key = $k->name . '::new';
        try {
            my $v = SoN::MOP::ConstructGraph->new( class => $k );
            for ( [ constructor => $key, $v->source ], [ init_fields => $k->name . '::__INITFIELDS', $v->init_source ] ) {
                my ( $as, $name, $src ) = @$_;
                # (named, not perl's `(eval N)`: that count is of every eval run so far, and it reached the wire)
                my $cv = eval qq{package SoN::Construct::Src; no strict; no warnings;\n#line 1 "$name"\n$src} or die $@;
                $graphs->{$name} = SoN::FromOptree->translate($cv);
                # (its `$self` is the object, stored once: ConstructGraph wrote it)
                my $object = SoN::FromOptree::_object_type( $k->name );
                $_->set_stamp($object) for grep { ( $_->symbol // '' ) eq 'self' } $graphs->{$name}->nodes('LexicalAccess')->@*;
                $classes->{ $k->name }{$as} = $name;
            }
        }
        catch ($e) {
            ( my $why = $e ) =~ s/\n.*//s;
            $START_UP //= "GAP: " . $k->name . "'s constructor is refused ($why) -- not yet lowered";
        }
    }
    return;
}

# The constructor's two steps of its own, translated to NewObject and
# FieldInit (SoN::FromOptree); never run.
sub SoN::Construct::new_object { die "SoN::Construct::new_object is a node, not a sub\n" }
sub SoN::Construct::field_init { die "SoN::Construct::field_init is a node, not a sub\n" }

sub _record_main_package {
    my ($classes) = @_;
    no strict 'refs';
    my $m = $classes->{main} //= _empty_class('main');
    # (serialized outside the compile: what the stash held is not known --
    # no symbols claimed, as _stash_has gives no fact then)
    return unless %SoN::Serialize::Sereal::STASH_KEYS;
    my ( %sym, @unknown );
    for my $k ( sort keys %SoN::Serialize::Sereal::STASH_KEYS ) {
        unless ( $SoN::Serialize::Sereal::STASH_KEYS{$k} ) {
            # (whether a key is flagged utf8 is up to who used it last; the wire is the same bytes each time)
            utf8::downgrade( my $name = $k, 1 );
            push @unknown, $name;
            next;
        }
        if ( $k =~ /::\z/ ) { $sym{$k} = { package => 1 }; next }
        my $gv = eval { svref_2object( \*{"main::$k"} ) };
        next unless $gv && $gv->isa('B::GV');
        my %slot;
        my $cv = $gv->CV;
        if ( $$cv && !$cv->isa('B::SPECIAL') ) {
            $slot{code} = 1;
            my $from = eval { $cv->GV->STASH->NAME } // '';
            $slot{code_from} = $from if length $from && $from ne 'main';
        }
        for ( [ scalar => 'SV' ], [ array => 'AV' ], [ hash => 'HV' ], [ io => 'IO' ] ) {
            my ( $name, $m ) = @$_;
            my $x = $gv->$m;
            $slot{$name} = 1 if $$x && !$x->isa('B::SPECIAL');
        }
        $sym{$k} = \%slot;
    }
    $m->{symbols} = \%sym;
    $m->{symbols_unknown} = \@unknown;
    return;
}

sub _record_plain_parents {
    my ( $graphs, $classes ) = @_;
    no strict 'refs';
    my %scanned;
    # Its parents too, transitively: a consumer resolves through each.
    my @work = _referenced_class_names( $graphs, \%scanned );
    while ( defined( my $cname = shift @work ) ) {
        next if exists $classes->{$cname} || SoN::ClassAux::is_class( \%{"${cname}::"} );
        my $parent = _plain_parent( $graphs, $cname ) // next;
        $classes->{$cname} = _empty_class($cname);
        $classes->{$cname}{parent} = $parent;
        push @work, $parent;
    }
    for my $cname ( keys $classes->%* ) {
        next if defined $classes->{$cname}{parent}
            || SoN::ClassAux::is_class( \%{"${cname}::"} );
        $classes->{$cname}{parent} = _plain_parent( $graphs, $cname );
    }
    return;
}

# _plain_parent(\%graphs, $pkg) -> the one package a plain package inherits
# from, or undef: its @ISA as compiled (`use parent`), else a constant
# one-element `our @ISA = ("Base")` the program writes on its main line.
# More than one parent, or one computed at run time, is not claimed.
sub _plain_parent {
    my ( $graphs, $pkg ) = @_;
    my $p = _plain_parent_named( $graphs, $pkg ) // return undef;
    # THE PROGRAM'S OWN PACKAGE ONLY: one from another file (Exporter) has
    # no declaration a consumer could resolve through.
    no strict 'refs';
    return _stash_is_other_file( $p, \%{"${p}::"} ) ? undef : $p;
}

sub _plain_parent_named {
    my ( $graphs, $pkg ) = @_;
    no strict 'refs';
    my @isa = @{"${pkg}::ISA"};
    return @isa == 1 ? $isa[0] : undef if @isa;
    my $prog = $graphs->{'main::__PROGRAM__'} or return undef;
    # The main line: the control chain walked back from the program's Return.
    my %main;
    for my $r ( ( eval { $prog->returns } // [] )->@* ) {
        for ( my $c = $r; $c; $c = eval { $c->control_in } ) {
            last if $main{ Scalar::Util::refaddr($c) }++;
        }
    }
    my @found;
    for my $node ( $prog->nodes('EntryWrite')->@* ) {
        my ( $entry, $value ) = ( $node->v1_inputs // [] )->@*;
        next unless $entry && $entry->operation eq 'EntryDef'
            && ( eval { $entry->sigil } // '' ) eq '@'
            && ( eval { $entry->symbol } // '' ) eq 'ISA'
            && ( eval { $entry->package } // '' ) eq $pkg;
        my @el = $value && $value->operation eq 'ArrayLiteral' ? ( $value->v1_inputs // [] )->@* : ();
        return undef unless @el == 1 && $el[0]->operation eq 'Constant'
            && defined( my $v = eval { $el[0]->value } );
        return undef unless $main{ Scalar::Util::refaddr($node) };
        # ON THE STRAIGHT MAIN LINE, BEFORE ANY METHOD CALL: perl sets @ISA
        # when the statement runs, so a call before it, or a write under a
        # branch or loop, depends on when -- not claimed.
        my %seen;
        for ( my $c = eval { $node->control_in }; $c; $c = eval { $c->control_in } ) {
            last if $seen{ Scalar::Util::refaddr($c) }++;
            my $op = $c->operation;
            return undef if $op =~ /\A(?:Proj|Region|If|Loop)\z/
                || ( $op eq 'Call' && ( eval { $c->dispatch_kind } // '' ) eq 'method' );
        }
        push @found, $v;
    }
    return @found == 1 ? $found[0] : undef;
}

# _translate_class_subs(\%graphs, \%classes, $pkg_name, $stash) -- translate and
# record the plain SUBS of a referenced (out-of-filter) class.
#
# The sibling of _translate_class_methods for the other half of the
# classification. _walk_package handles both for an IN-filter package; a class
# emitted only because it was referenced never passes through that loop, so
# without this its subs have no graph and no record.
#
# _record_sub's user-code guard is satisfied here by an existing class record
# (_extract_class has just populated it), which is what lets a sub from another
# FILE be recorded when that file's class is genuinely part of the program.
sub _translate_class_subs {
    my ( $graphs, $classes, $pkg_name, $stash ) = @_;

    no strict 'refs';

    my $methods = $classes->{$pkg_name}{methods} // {};

    for my $name ( sort keys %$stash ) {
        next if $name =~ /::$/;
        next if $name =~ /^[^a-zA-Z_]/;
        next if exists $methods->{$name};    # already handled as a method

        my $gv = eval { svref_2object( \*{"${pkg_name}::${name}"} ) };
        next unless defined $gv && $gv->isa('B::GV');
        my $cv = $gv->CV;
        next unless $$cv && !$cv->isa('B::SPECIAL');
        my $start = eval { $cv->START };
        next unless defined $start && $$start;

        # Skip imported subs -- their CV belongs to another package.
        my $cv_gv = eval { $cv->GV };
        next unless defined $cv_gv && $$cv_gv;
        my $cv_stash = eval { $cv_gv->STASH->NAME } // '';
        next unless $cv_stash eq $pkg_name || $cv_stash eq '';

        my $full_name = "${pkg_name}::${name}";
        next if exists $graphs->{$full_name};

        try {
            $graphs->{$full_name} =
                SoN::FromOptree->translate( $cv->object_2svref );
            _record_sub( $classes, $pkg_name, $name, $full_name, $cv,
                         $graphs->{$full_name} );
        }
        catch ($e) {
            _warn_skipped( $full_name, $e );
        }
    }
    return;
}

# _translate_once($cv) -> the graph of $cv, translated once in a pass (or its
# refusal, died again). A CLASS METHOD WAS WALKED TWICE: _extract_class
# translates it for its return type, before the stash walk or
# _translate_class_methods translates it for its graph (clause 3: a sub is
# walked once). The graph the first walk made is the one kept. Holds the
# code, so no other CV takes its address. (%TRANSLATED_ONCE: per pass,
# cleared in _discover_and_translate.)
sub _translate_once {
    my ($cv) = @_;
    my $t = $TRANSLATED_ONCE{$$cv} //= do {
        my $code = $cv->object_2svref;
        my $g = eval { SoN::FromOptree->translate($code) };
        [ $code, $g, $@ ];
    };
    die $t->[2] unless defined $t->[1];
    return $t->[1];
}

# _translate_class_methods(\%graphs, $pkg_name, $stash, $methods) — translate
# each of a referenced class's method CVs into $graphs, keyed by the same
# fully-qualified key _extract_class recorded in $methods. Mirrors the CV
# translation _walk_package performs for in-filter packages; a class emitted
# only because it is referenced never passes through that loop.
sub _translate_class_methods {
    my ( $graphs, $pkg_name, $stash, $methods ) = @_;

    no strict 'refs';

    for my $name ( sort keys $methods->%* ) {
        my $full_name = $methods->{$name};
        next if exists $graphs->{$full_name};

        my $gv = eval { svref_2object( \*{"${pkg_name}::${name}"} ) };
        next unless defined $gv && $gv->isa('B::GV');
        my $cv = $gv->CV;
        next unless $$cv;
        next if $cv->isa('B::SPECIAL');
        my $start = eval { $cv->START };
        next unless defined $start && $$start;

        try {
            $graphs->{$full_name} = _translate_once($cv);
        }
        catch ($e) {
            # A deliberate GAP refusal is the translator speaking; surface it
            # so the method silently missing is a loud honest refusal, not
            # discovery noise (same policy as _walk_package).
            #
            # A NON-GAP DIE IS NOT A REFUSAL -- it is a bug in us, and the
            # method vanishes from the wire either way. Filtering the warn on
            # /^GAP:/ reported the honest half and swallowed the dishonest
            # half, which is the wrong way round: an unexpected failure is the
            # one nobody is looking for. Both are reported; the message says
            # which kind it is.
            _warn_skipped( $full_name, $e );
        }
    }
    return;
}

# _referenced_class_names(\%graphs, \%scanned) — the class_name of every
# method-dispatch Call in graphs not yet scanned. Marks each scanned so a
# fixpoint loop does not re-walk it.
# _is_producer_graph($key) -- is this graph B::SoN's own code, or a module it
# dragged in, rather than the file under compilation?
#
# Keyed on the graph name's package prefix. These are the namespaces the
# producer itself occupies at CHECK time; a user file compiling into one of
# them is not a case worth supporting and would be indistinguishable anyway.
sub _is_producer_graph {
    my ($key) = @_;
    return $key =~ /^(?:B|SoN|Sereal::Encoder|Carp|Exporter|DynaLoader|Config
                       |Scalar::Util|List::Util|overload|overloading
                       |strict|warnings|utf8|bytes|feature|Test)\b/x ? 1 : 0;
}

sub _referenced_class_names {
    my ( $graphs, $scanned ) = @_;
    my %names;
    for my $key ( keys $graphs->%* ) {
        next if $scanned->{$key}++;

        # A PRODUCER-INTERNAL GRAPH REFERENCES NOTHING THE USER ASKED FOR.
        # %graphs holds every CV reachable at CHECK time, which includes
        # B::SoN's own subs and everything they loaded. Scanning those for
        # method calls pulls the producer's OWN classes onto the wire --
        # measured, `SoN::MOP::Type` leaked as soon as a stamping pass
        # constructed one, because `SoN::MOP::Type->new(...)` inside
        # B::SoN::_resolve_deferred_stamps is a method Call carrying that
        # class_name.
        #
        # The package FILTER is not the right guard here: this pass exists
        # precisely to emit a user class that sits OUTSIDE the filter when an
        # emitted graph references it (t/from-optree-referenced-class-mop.t
        # asserts exactly that under package=main). The question is not "is
        # this class in the filter" but "is this graph user code".
        next if _is_producer_graph($key);

        for my $node ( $graphs->{$key}->nodes('Call')->@* ) {
            next unless ( $node->dispatch_kind // '' ) eq 'method';
            my $cname = $node->class_name // next;
            $names{$cname} = 1;
        }
    }
    return keys %names;
}

# _walk_package(\%graphs, $pkg_name, \%stash) — recursively walk a stash,
# translating every CODE value found into a SoN::IR::Graph.
#
# $pkg_name is the canonical Perl package name (e.g. 'Baz', not 'main::Baz').
# Perl stashes always report their own NAME in canonical form, so we derive
# it from the stash itself rather than constructing it from the parent path.
sub _walk_package {
    my ( $graphs, $classes, $pkg_name, $stash, $filter ) = @_;

    no strict 'refs';

    # If filter is active and this package is not in the filter, skip CVs
    my $emit_cvs = _emit_package($filter, $pkg_name);

    # Record feature-class structure (declarative; methods land in $graphs).
    #
    # SCOPED THE SAME WAY THE SUB WALK IS. The producer declares its own
    # feature-classes (SoN::IR::Node and friends), and extracting one emits a
    # __DEFAULT_n graph per defaulted field -- 11 of them survived on a
    # four-line probe after the sub walk was gated, because they arrive here
    # rather than through that loop. A class is ours to emit when its own code
    # came from the file under compilation.
    # NOT "HAS A SUB FROM THIS FILE": an empty `class X :isa(Y) {}` has no
    # sub of its own and is still this file's to declare (chalk's
    # Chalk::IR::Value). Ours unless demonstrably another file's -- the
    # same positive-evidence test the referenced-class walk uses.
    if ( $emit_cvs && SoN::ClassAux::is_class($stash) ) {
        # A FOLLOWED MODULE'S CLASS is described, marked as the module's: the
        # emission loads it, a whole-program backend reads its methods.
        my $other = _stash_is_other_file( $pkg_name, $stash );
        if ( !$other || _stash_is_followed( $pkg_name, $stash ) ) {
            $classes->{$pkg_name} = _extract_class( $graphs, $pkg_name, $stash );
            $classes->{$pkg_name}{external} = 1 if $other;
        }
    }

    for my $name ( sort keys %$stash ) {
        # Skip sub-package slots (end with ::) and non-identifier names
        next if $name =~ /::$/;
        next if $name =~ /^[^a-zA-Z_]/;
        next unless $emit_cvs;

        # Obtain the GV for this slot via the canonical package name
        my $gv = eval { svref_2object( \*{"${pkg_name}::${name}"} ) };
        next unless defined $gv && $gv->isa('B::GV');

        my $cv = $gv->CV;
        next unless $$cv;                        # no CV attached to this GV
        next if $cv->isa('B::SPECIAL');

        # Skip imported subs — their CV's stash does not match this package
        my $cv_gv = eval { $cv->GV };
        next unless defined $cv_gv && $$cv_gv;

        my $cv_stash = eval { $cv_gv->STASH->NAME } // '';
        next unless $cv_stash eq $pkg_name || $cv_stash eq '';

        # Skip XS / autoloaded subs that have no optree (START is null)
        my $start = eval { $cv->START };
        next unless defined $start && $$start;

        # ONLY WHAT WE WERE ASKED TO COMPILE. perl has loaded the producer
        # into the same interpreter that is compiling the user's file, so
        # without this the package walk translates B::SoN's and SoN::IR's own
        # subs too -- measured on a four-line probe: 420 graphs / 3150 nodes, of
        # which 294 were ours. A consumer then cannot tell its graphs from the
        # user's, which is not merely untidy: it makes "does a user program
        # still carry Unknown stamps" unmeasurable, and that number scopes
        # chalk's T2 pass.
        #
        # SCOPED BY $0, NOT BY PACKAGE NAME. _cv_is_user_code asks which FILE
        # the CV came from. That keeps a user sub in a user-declared package
        # (`package Foo; sub helper {...}`), and it is what makes self-hosting
        # work: when Chalk compiles B::SoN, $0 IS B::SoN and these graphs are
        # then correctly INCLUDED. Excluding the producer by name would look
        # equivalent here and silently break that.
        next unless _cv_is_user_code($cv);

        my $full_name = "${pkg_name}::${name}";
        next if exists $graphs->{$full_name};

        try {
            my $graph = _translate_once($cv);
            $graphs->{$full_name} = $graph;
            # Record the sub's METADATA while the CV is still in hand. See
            # _record_sub: these are facts this walk knows and the emitted
            # graph either loses or spells inconsistently.
            _record_sub( $classes, $pkg_name, $name, $full_name, $cv,
                         $graphs->{$full_name} );
        }
        catch ($e) {
            # Skip subs that fail to translate (builtins, XS, compiler
            # internals, etc.) — not all optrees are representable in SoN yet.
            # A deliberate GAP refusal ("GAP: ...") is the translator speaking:
            # swallowing it turns a loud honest refusal into a sub silently
            # missing from the wire, so re-emit it. A NON-GAP exception is an
            # INTERNAL producer bug (e.g. a Node built with an undef input, an
            # undef-deref) -- swallowing THAT is worse: it masks a real defect as
            # a silent sub-drop, indistinguishable from an intentional skip. Warn
            # on it LOUDLY with a distinct prefix so it is not lost. Discovery
            # noise (a builtin/XS optree with no chance of lowering) also lands
            # here, so this is a warn, not a die.
            _warn_skipped( $full_name, $e );
        }
    }

    # Recurse into sub-packages, avoiding infinite loops back to main.
    # Use the sub-stash's own B::HV NAME (canonical short form, e.g. 'Baz')
    # for the recursive call so that cv_stash comparisons work correctly at
    # any nesting depth.
    for my $name ( sort keys %$stash ) {
        # A PACKAGE COMPONENT MAY BE EMPTY. perl's lexer accepts
        # `sub foo::::::bar {...}` and builds real stashes for it, whose
        # intermediate keys are literally `::`:
        #
        #     foo::  -> { '::' }   foo::::  -> { '::' }   foo::::::  -> { bar }
        #
        # base/lex.t tests that, and B::SoN leverages the same lexer, so
        # refusing to descend where perl created a package drops the sub with
        # no GAP and no warning. `[A-Za-z_]\w*::` required a non-empty
        # component and did exactly that.
        next unless $name =~ /^(\w*)::$/;
        my $sub_pkg_short = $1;
        next if $sub_pkg_short eq 'main';

        my $sub_stash      = \%{"${pkg_name}::${sub_pkg_short}::"};
        # B::HV->NAME returns the canonical package name (e.g. 'Baz' not
        # 'main::Baz'), matching what cv->GV->STASH->NAME returns.
        my $canonical_name = eval {
            B::svref_2object($sub_stash)->NAME
        } // "${pkg_name}::${sub_pkg_short}";

        _walk_package( $graphs, $classes, $canonical_name, $sub_stash, $filter );
    }
}

# _stash_is_user_code($stash) -- is this PACKAGE's code ours to emit?
#
# The package-level counterpart of _cv_is_user_code, and it asks the same
# question of the same authority: did any CV in this stash come from $0. A
# feature-class the producer declares (SoN::IR::Node, ...) answers no; the
# user's `class Counter` answers yes, and so does B::SoN itself when Chalk is
# compiling B::SoN -- which is what keeps self-hosting working.
#
# ANY rather than ALL: a class whose methods are all inherited still belongs to
# the file that declared it, and a stash with no CVs at all (fields only) is
# decided by its field-default CVs, which is what this is protecting.
sub _stash_is_user_code {
    my ($stash) = @_;
    no strict 'refs';
    for my $name ( keys %$stash ) {
        next if $name =~ /::$/ || $name =~ /^[^a-zA-Z_]/;
        my $gv = eval { $stash->{$name} };
        next unless defined $gv;
        my $b = eval { svref_2object( \$gv ) };
        next unless $b && $b->isa('B::GV');
        my $cv = eval { $b->CV };
        next unless $cv && $$cv && !$cv->isa('B::SPECIAL');
        # THE PROGRAM'S OWN FILE: a followed module's class is still another
        # file's to declare, its subs on the wire all the same.
        return 1 if _cv_is_program_code($cv);
    }
    return 0;
}

# _stash_is_other_file($name, $stash) -- is this package's code DEMONSTRABLY
# another file's? Not merely "not ours": an empty `class Empty {}` has no sub
# of its own to ask (its `new` is perl's), and declaring it is this file's job.
# So: a sub of its compiled from another file, and none from ours -- or, with
# no sub either way, its own .pm is one the program loaded.
sub _stash_is_other_file {
    my ( $name, $stash ) = @_;
    no strict 'refs';
    return 0 if _stash_is_user_code($stash);
    for my $k ( keys %$stash ) {
        next if $k =~ /::$/ || $k =~ /^[^a-zA-Z_]/;
        my $b = eval { svref_2object( \$stash->{$k} ) };
        next unless $b && $b->isa('B::GV');
        my $cv = eval { $b->CV };
        next unless $cv && $$cv && !$cv->isa('B::SPECIAL');
        my $file = eval { $cv->FILE };
        # (a file perl loaded, though a chdir since has made its path stale)
        return 1 if defined $file && length $file && $file ne _compilation_file()
                 && ( -f $file || grep { defined && $_ eq $file } values %INC );
    }
    ( my $pm = "$name.pm" ) =~ s{::}{/}g;
    return exists $INC{$pm} ? 1 : 0;
}

# _warn_skipped($name, $error) -- say a sub, the main program or a phase block
# was refused, the program's or a followed module's, called or not: the compile
# dies once all are named.
sub _warn_skipped {
    my ( $name, $e ) = @_;
    chomp( $REFUSED{$name} = $e );
    # (not a GAP: a bug in us, said to be one)
    warn 'B::SoN: ', ( $e =~ /\AGAP:/ ? "skipped $name" : "INTERNAL ERROR translating $name" ), ": $REFUSED{$name}\n";
}

# _stash_is_followed($name, $stash) -- did this package come from a followed
# module: a sub of its from one, or (an empty class) its own .pm followed?
sub _stash_is_followed {
    my ( $name, $stash ) = @_;
    return 1 if exists _followed_modules()->{$name};
    for my $k ( keys %$stash ) {
        next if $k =~ /::$/ || $k =~ /^[^a-zA-Z_]/;
        my $b = eval { svref_2object( \$stash->{$k} ) };
        next unless $b && $b->isa('B::GV');
        my $cv = eval { $b->CV };
        next unless $cv && $$cv && !$cv->isa('B::SPECIAL');
        return 1 if defined _cv_module($cv);
    }
    return 0;
}

# _cv_is_user_code($cv) -- was this sub compiled from the file under
# compilation, rather than from a module perl loaded along the way?
#
# `$0` is the script being compiled. A CV's ->FILE is where its body came from,
# so the two match for the user's own subs (in any package they declare) and
# differ for strict/warnings/Carp and friends. That is the honest
# boundary for "whose code is this": it does not care whether the package used
# `class`, only whether we are compiling it.
#
# A CV with no ->FILE (XS, a builtin) is not user code.
# The file we were ASKED to compile, taken from the program's first COP.
#
# NOT $0, and not the CV's own FILE. A `#line` directive rewrites the filename
# perl records from that point on, so a CV defined below one reports whatever
# the directive said. base/lex.t TESTS the directive -- `# line 42 "plink"` --
# and every sub after it was dropped, silently: no GAP, no warning, just absent
# from the wire. Four real subs went missing that way.
#
# The FIRST COP is emitted before any directive can take effect, so it carries
# the true compilation-unit name. Computed once; falls back to $0 when the
# program has no statements at all (a file of nothing but sub definitions).
my $COMPILATION_FILE;
sub _compilation_file {
    return $COMPILATION_FILE if defined $COMPILATION_FILE;
    my $op = eval { B::main_start() };
    my %seen;   # (op_next can cycle: see _required_files)
    while ( ref($op) && $$op && !$seen{ $$op }++ ) {
        if ( $op->isa('B::COP') ) {
            my $f = eval { $op->file };
            return $COMPILATION_FILE = $f if defined $f && length $f;
        }
        $op = eval { $op->next } or last;
    }
    return $COMPILATION_FILE = $0;
}

# Was this CV compiled from the file we were asked to compile?
#
# SCOPED BY FILE, NOT BY PACKAGE. The sub walk reads the SYMBOL TABLE, not the
# optree -- a sub's body is its own optree hanging off its CV, so nothing in the
# program's root reaches it. That means the producer's own dependencies are
# visible too (Carp alone brings 26).
#
# Excluding by package name would look equivalent and silently break
# self-hosting: when Chalk compiles B::SoN, those ARE the user's subs.
sub _cv_is_user_code {
    my ($cv) = @_;
    return 1 if _cv_is_program_code($cv);
    # A file a module the program loaded came from: its subs are compiled too.
    return defined _cv_module($cv) ? 1 : 0;
}

# _cv_module($cv) -> the followed module whose file this CV came from, or undef.
sub _cv_module {
    my ($cv) = @_;
    my $file = eval { $cv->FILE };
    return undef unless defined $file && length $file;
    state %followed_file;
    %followed_file = reverse %{ _followed_modules() } unless %followed_file;
    return $followed_file{$file};
}

# _is_a_modules_begin($cv) -> true for a BEGIN block written in a followed
# module's file. Its `use`s are none: the files they load are placed on their
# own. shortcut: nor is a block that also requires a file; upgrade when one is
# seen storing what the file reads.
sub _is_a_modules_begin {
    my ($cv) = @_;
    return defined _cv_module($cv) && !_required_files($cv) ? 1 : 0;
}

# Was this CV compiled from the program's own file (not a followed module)?
sub _cv_is_program_code {
    my ($cv) = @_;
    my $file = eval { $cv->FILE };
    return 0 unless defined $file && length $file;
    return 1 if $file eq _compilation_file();
    # A `#line` directive renamed this CV's file. Accept it when the program
    # itself declares that name -- the directive is IN the file we are
    # compiling, so what it names is still our code.
    return _line_directive_names($file) ? 1 : 0;
}

# The filenames the compilation unit's own COPs mention. A `#line` directive
# shows up here because the COPs after it carry the name it set, so a CV
# claiming that name was compiled from THIS file under that directive.
my %DIRECTIVE_FILES;
sub _line_directive_names {
    my ($file) = @_;
    unless (%DIRECTIVE_FILES) {
        my $op = eval { B::main_start() };
        my %seen;
        while ( ref($op) && $$op && !$seen{ $$op }++ ) {
            if ( $op->isa('B::COP') ) {
                my $f = eval { $op->file };
                $DIRECTIVE_FILES{$f} = 1 if defined $f && length $f;
            }
            $op = eval { $op->next } or last;
        }
        $DIRECTIVE_FILES{ _compilation_file() } = 1;
    }
    return $DIRECTIVE_FILES{$file};
}

# _empty_class($pkg_name) -- the default class record shape.
#
# ONE definition of the five keys. _extract_class overwrites parent/fields for a
# real feature-class; _record_sub vivifies this for a package that has subs but
# no class declaration (`main`). Two literal copies would have to stay in sync,
# and a sixth key would reach only one of them.
sub _empty_class {
    my ($pkg_name) = @_;
    return {
        name    => $pkg_name,
        parent  => undef,
        fields  => [],
        methods => {},
        adjusts => [],
    };
}

# _graph_return_type($graph) -> a repr name, or 'Unknown'
#
# The declared return type of a sub: the representation of its Return's value.
#
# `Unknown` is the honest answer when the value has no stamp -- a Return whose
# value is a recursive call has nothing to read at producer time. It is a real
# lattice point meaning "inference has not determined this", as opposed to an
# ABSENT field, which is not a type at all and makes every consumer guess.
#
# Multiple Returns join later; this reports the single-Return case and Unknown
# otherwise, leaving the join to the layer that can do it.
sub _graph_return_type {
    my ($graph) = @_;
    return 'Unknown' unless defined $graph;
    my @returns = eval { @{ $graph->returns } };
    return 'Unknown' unless @returns == 1;
    # value(), not an index. A Return carries the sub's value in inputs[0] and
    # a list return's SCALAR READING in inputs[1]; `inputs->[-1]` silently
    # became that second face the moment the slot existed, declaring every
    # list-returning sub Scalar. The accessor exists so no consumer has to
    # know which slot is which.
    my $value = eval { $returns[0]->value };
    return 'Unknown' unless defined $value && ref $value;
    # The PRODUCER vocabulary is a type (->stamp->name), not the chalk-side
    #  field. Reading the latter here silently returned undef
    # for every determined type and declared everything Unknown.
    my $stamp = eval { $value->stamp };
    my $type  = $stamp ? eval { $stamp->plain->name } : undef;
    return defined $type ? $type : 'Unknown';
}

# _record_sub($classes, $pkg_name, $name, $full_name, $cv) — record a sub's
# METADATA on the declarative class section.
#
# Every sub belongs to a class: a file-level `sub f` is a sub of class `main`.
# Chalk's MOP seeds an implicit `main` for exactly this reason ("all code
# belongs to a class"), so no special case is needed here or in the loader.
#
# WHY THIS IS RECORDED RATHER THAN DERIVED. The consumer needs to know whether a
# callee touches `@_` (to decide whether to materialise it) and what its arity
# is. Both are known HERE, while walking the CV. Neither survives into the graph
# usefully:
#
#   shift              EntryDef(_)              -- and collides with $_
#   $_[0]              Constant("_") + Subscript
#   my ($a,$b) = @_    NOTHING -- @_ is absent from the graph entirely
#   scalar @_          Constant("_") returned directly
#
# Three spellings for one array, one of them a bare string constant, and one
# shape where it vanishes. A graph scan over that cannot be written reliably,
# and a scan is what this record exists to retire.
# _cv_signature($cv) -> a signature record, always.
#
# EVERY SUB HAS A SIGNATURE. `sub f {}` is exactly `sub f(@_)` -- the implicit
# slurpy -- while `sub f() {}` is arity ZERO and perl ENFORCES it ("Too many
# arguments for subroutine 'main::empty' (got 1; expected 0)"). Those are the
# most permissive and most restrictive declarations respectively, so collapsing
# one into the other inverts the strictest form.
#
# The optree carries the whole thing; this reads it rather than inferring:
#
#   sub two($a,$b)   argcheck aux=[2,0,'']   argelem(0)[$a] argelem(1)[$b]
#   sub ary(@x)      argcheck aux=[0,0,'@']  argelem(0)[@x]
#   sub hsh(%h)      argcheck aux=[0,0,'%']  argelem(0)[%h]
#   sub opt($a,$b=9) argcheck aux=[2,1,'']   argelem + argdefelem
#   sub empty()      argcheck aux=[0,0,'']   (no argelem)
#   sub none         NO argcheck at all
#
# THE THIRD AUX ELEMENT IS LOAD-BEARING. `sub ary(@x)` is [0,0,'@'] -- zero
# mandatory, zero optional, slurpy array. A reader that consults only the first
# two reports it as taking NO arguments, which is the exact inversion of what it
# means.
#
# ABSENT IS THE EMPTY STRING, WHICH IS DEFINED. Measured: `sub two($a,$b)` and
# `sub empty()` both yield '' in that slot, while `sub ary(@x)` yields '@'. So
# `defined` is the wrong test -- it is true for every sub, slurpy or not. The
# discriminator is EMPTINESS: `length`.
#
# Per-parameter sigil comes from argelem's `private` field: 0 scalar, 2 array,
# 4 hash. Typing by sigil is the same rule that fixed EntryDef: `$_` and `@_`
# are different variables sharing one glob name.
# The line a CV's body starts on -- its first statement's COP -- or undef for
# a body with no statement. Only an ORDER is wanted from it: a class's
# methods and subs arrive in maps, and this is how an emitter recovers the
# sequence the source declared them in.
sub _cv_line {
    my ($cv) = @_;
    my $op = eval { $cv->START };
    for ( 1 .. 64 ) {
        last unless ref $op && $$op;
        return $op->line if $op->name eq 'nextstate' || $op->name eq 'dbstate';
        $op = $op->next;
    }
    return undef;
}

sub _cv_signature {
    my ($cv) = @_;

    # PERL 5.44 HAS NO argcheck: one multiparam op carries the signature
    # (SoN::FromOptree::_multiparam reads it). The record is the one argcheck
    # gave: the invocant left out, a placeholder (named `$` or unnamed) absent.
    if ( my $mp = SoN::FromOptree::_multiparam($cv) ) {
        return {
            kind      => 'declared',
            mandatory => $mp->{mandatory},
            optional  => $mp->{optional},
            ( length $mp->{slurpy} ? ( slurpy => $mp->{slurpy} ) : () ),
            params    => [
                map { { index => $_->{index}, name => $_->{name},
                        sigil => $_->{sigil} } }
                grep { length $_->{name} > 1 } $mp->{params}->@*
            ],
        };
    }

    my ( $argcheck, @argelem );
    my $root = eval { $cv->ROOT };
    if ( defined $root && ref $root && $$root ) {
        my @stack = ($root);
        while ( my $op = shift @stack ) {
            next unless ref $op && $$op;
            my $n = $op->name;
            $argcheck = $op if $n eq 'argcheck' && !defined $argcheck;
            push @argelem, $op if $n eq 'argelem';
            # A nested sub has its own signature; do not read it as ours.
            next if $n eq 'anoncode';
            if ( $op->can('first') && ref( $op->first ) && ${ $op->first } ) {
                my $kid = $op->first;
                while ( ref $kid && $$kid ) {
                    push @stack, $kid;
                    $kid = $kid->sibling;
                }
            }
        }
    }

    # NO argcheck => signature-less => implicitly (@_). One slurpy parameter.
    unless ( defined $argcheck ) {
        return {
            kind      => 'implicit',
            mandatory => 0,
            optional  => 0,
            slurpy    => '@',
            params    => [ { index => 0, name => '@_', sigil => '@' } ],
        };
    }

    my ( $mandatory, $optional, $slurpy ) = eval { $argcheck->aux_list($cv) };
    ( $mandatory, $optional, $slurpy ) = ( 0, 0, '' ) if $@;
    $slurpy = '' unless defined $slurpy;

    my %SIGIL = ( 0 => '$', 2 => '@', 4 => '%' );
    my @params;
    my $i = 0;
    for my $el (@argelem) {
        my $sigil = $SIGIL{ $el->private // 0 } // '$';
        # THE ARGUMENT'S OWN INDEX, from argelem's aux. A placeholder (`$`,
        # `$=`, `@`) has no argelem, so counting the named ones put `$phi` of
        # `($, $phi)` at 0 where its argument is at 1.
        my ($at) = eval { $el->aux_list($cv) };
        push @params, {
            index => defined $at ? 0 + $at : $i,
            name  => _pad_name_for( $cv, $el->targ ) // ( $sigil . "p$i" ),
            sigil => $sigil,
        };
        $i++;
    }

    return {
        kind      => 'declared',
        mandatory => 0 + $mandatory,
        optional  => 0 + $optional,
        ( length $slurpy ? ( slurpy => $slurpy ) : () ),
        params    => \@params,
    };
}

# The declared name of a pad slot, e.g. '$a'. Returns undef when the pad has no
# name for it -- a synthesized slot, or a perl that does not expose one.
sub _pad_name_for {
    my ( $cv, $targ ) = @_;
    return undef unless defined $targ && $targ;
    my $padlist = eval { $cv->PADLIST } or return undef;
    my @pads    = eval { $padlist->ARRAY } or return undef;
    my $names   = $pads[0] or return undef;
    my @n       = eval { $names->ARRAY } or return undef;
    return undef unless defined $n[$targ] && ref $n[$targ];
    my $nm = eval { $n[$targ]->PVX };
    return ( defined $nm && length $nm ) ? $nm : undef;
}

sub _record_sub {
    my ( $classes, $pkg_name, $name, $full_name, $cv, $graph ) = @_;

    # Do not auto-vivify a class record for any package that merely happens to
    # hold a translatable CV. Measured before this guard, an UNFILTERED run
    # produced 22 extra records (strict, warnings, utf8, Carp, Exporter,
    # B::SoN) because every loaded module has subs.
    #
    # WHAT IS AND IS NOT WRONG WITH THAT. Not much, on inspection: a MOP::Class
    # is a name plus empty lists, nothing downstream iterates all classes
    # expensively, and no downstream misbehaviour was ever demonstrated. And
    # under everything-is-a-class, `strict` genuinely IS a class -- recording it
    # is not a lie. The real objections are hygiene: the count is unbounded and
    # input-dependent (it is whatever the program transitively `use`d), and it
    # silently moved an observable output (95 -> 117) that no test watched.
    #
    # THE LINE IS SCOPE, NOT IDENTITY: what were we ASKED to compile, versus
    # what perl loaded along the way. A CV knows -- ->FILE is the file it was
    # compiled from, and $0 is the file under compilation.
    #
    # That distinction matters BECAUSE Chalk is metacircular. B::SoN showing up
    # in its own output is not the compiler leaking into its artifact; it is the
    # compiler being an ordinary program, which is exactly what self-hosting
    # requires. When Chalk compiles ITSELF, $0 is B::SoN and this guard then
    # correctly INCLUDES it. Do not "fix" this by excluding the compiler by
    # name -- that would break self-hosting, which is the whole point.
    return unless exists $classes->{$pkg_name}
        || _cv_is_user_code($cv);
    # A PACKAGE FIRST SEEN THROUGH A FOLLOWED MODULE'S SUB is that module's:
    # described here, loaded by the emission.
    $classes->{$pkg_name} //= { %{ _empty_class($pkg_name) },
        ( defined _cv_module($cv) ? ( external => 1 ) : () ) };

    # A METHOD is not a sub. _extract_class records methods separately; without
    # this guard a `method get` was dual-listed under BOTH keys (measured on a
    # feature-class: methods=[get,helper] subs=[get,helper]). The two differ in
    # dispatch and in whether they carry an implicit invocant, so conflating
    # them would hand the loader one callable under two contradictory
    # descriptions.
    return if exists( ( $classes->{$pkg_name}{methods} // {} )->{$name} );

    # A `:reader` accessor is SYNTHESIZED by the backend from the field's
    # attribute -- _extract_class tags the field is_reader and deliberately does
    # NOT emit the CV as a method, precisely so nothing shadows it. That CV is
    # still in the stash, so without this guard it lands here instead and the
    # accessor is declared twice: once synthesized from the field, once as a
    # MOP::Sub over the reader body. Measured on
    # `class Pt { field $x :param :reader; ... }` -- subs came back [util, x].
    for my $f ( ( $classes->{$pkg_name}{fields} // [] )->@* ) {
        next unless $f->{is_reader};
        # Field names carry their sigil ($x); the accessor drops it.
        return if substr( $f->{name} // '', 1 ) eq $name;
    }

    my $proto = CORE::prototype( $cv->object_2svref );
    $classes->{$pkg_name}{subs}{$name} = {
        name      => $name,
        graph     => $full_name,
        line      => _cv_line($cv),
        uses_args => ( _cv_uses_args($cv) ? 1 : 0 ),
        # THE DECLARED SIGNATURE, read from argcheck/argelem rather than
        # inferred. `params` is kept as the flat positional list for existing
        # consumers; `signature` carries what params alone cannot say -- whether
        # the sub was declared at all (`sub f {}` is implicitly `(@_)`) versus
        # declared empty (`sub f()` is arity ZERO, and perl enforces it).
        signature => _cv_signature($cv),
        params    => [ map { $_->{name} } _cv_signature($cv)->{params}->@* ],
        # DECLARED HERE, at IR construction, for the same reason uses_args is:
        # this walk built the Return and knows its value node. Re-deriving it
        # downstream by walking the graph is the recovery-by-scanning the
        # metadata channel exists to retire.
        #
        # `Unknown` when the value carries no stamp yet -- a recursive call has
        # nothing to read at this point. NOT omitted: an absent field is not a
        # type, and it forces every consumer to invent a meaning.
        return_type => _graph_return_type($graph),
        # THE PROTOTYPE, read from the live CV. Not in the signature: `($)` is
        # a parsing directive, not a parameter list, and perl reports it
        # through prototype() at runtime -- a program that asks got "" back
        # from an emission that declared none (corpus 063). Absent when the
        # sub has none, which prototype() also distinguishes.
        ( defined $proto ? ( prototype => $proto ) : () ),
        # AN :lvalue SUB can be assigned through (`slot() = 42`); declared
        # without the attribute, the emission does not compile. Corpus 199.
        ( ( $cv->CvFLAGS & B::CVf_LVALUE() ) ? ( lvalue => 1 ) : () ),
    };

    return;
}

# _cv_uses_args($cv) — does this sub body touch `@_`?
#
# Answered on the OPTREE, walking the whole body including nested blocks: `@_`
# is dynamically scoped to the innermost enclosing sub CALL, so a bare block or
# an `if` inside the sub sees the same one. Walk children as well as siblings,
# or a use inside a nested branch is missed -- the exact defect shape fixed in
# the arm scans earlier today.
#
# Not recursed into nested CVs: an inner `sub { ... }` has its OWN `@_`, so a
# use there says nothing about this one.
sub _cv_uses_args {
    my ($cv) = @_;
    my $root = eval { $cv->ROOT };
    return 0 unless defined $root && $$root;
    return _op_uses_args( $root, $cv );
}

sub _op_uses_args {
    my ( $op, $cv ) = @_;
    return 0 unless defined $op && $$op;

    my $name = $op->name;

    # A nested sub has its own @_; its uses are not ours.
    return 0 if $name eq 'anoncode';

    # THE NAME IS NOT ENOUGH: `$_` and `@_` are DIFFERENT variables that share
    # the glob name `_`, so matching on the name alone reports a sub using `$_`
    # as using `@_`. Measured: `sub f { $_ = "x"; /x/ }` was a false positive,
    # which would materialise an argument array for a sub that never asked for
    # one. The SIGIL is the discriminator and it lives on the OP KIND:
    #
    #   $_    gvsv[*_]                  scalar  -- NOT @_
    #   $_[0] aelemfast[*_]             array element
    #   @_    gv[*_] under rv2av        the array itself
    #
    # So `gvsv` is excluded outright, `aelemfast` is an array element access,
    # and a bare `gv` counts only when its parent dereferences it as an ARRAY
    # (checked by the rv2av arm below, which owns that test).
    # `$_[0]` is REDUNDANTLY covered: the rv2av arm below catches it too, and
    # the tests pass with this arm removed. It stays because the op IS emitted
    # (measured: `aelemfast[*_]` appears for `sub f { $_[0] + 1 }` even with the
    # peephole suppressed), and the two arms fail in opposite directions -- a
    # false NEGATIVE here means @_ is not materialised for a callee that reads
    # it, which is a silent wrong answer rather than a loud one.
    if ( $name eq 'aelemfast' ) {
        my $gv_name = _op_gv_name( $op, $cv ) // '';
        return 1 if $gv_name eq '_';
    }
    # `@_` proper: rv2av over the `_` glob -- covers `scalar @_`,
    # `my (...) = @_`, `$#_`, `foreach (@_)` and a plain `@_` in a list.
    if ( $name eq 'rv2av' && ( $op->flags & B::OPf_KIDS() ) ) {
        my $kid = $op->first;
        if ( defined $kid && $$kid && $kid->name eq 'gv' ) {
            my $gv_name = _op_gv_name( $kid, $cv ) // '';
            return 1 if $gv_name eq '_';
        }
    }
    # A bare `shift`/`pop` with no operand defaults to @_ inside a sub.
    if ( ( $name eq 'shift' || $name eq 'pop' )
        && !( $op->flags & B::OPf_KIDS() ) )
    {
        return 1;
    }
    # `goto &f` passes the CALLER'S @_ through to the target -- an implicit use
    # that names `_` nowhere in the optree (the body is goto/srefgen/rv2cv/gv),
    # so every name-based test above misses it. A false NEGATIVE is the
    # dangerous direction: @_ would not be materialised for a sub that hands it
    # onward. The `&f` form (entersub with no arg list) shares this property and
    # is NOT yet detected -- filed rather than guessed at, since distinguishing
    # it from an ordinary call needs the arg-list shape, not just the op name.
    return 1 if $name eq 'goto';

    if ( $op->flags & B::OPf_KIDS() ) {
        for ( my $kid = $op->first; $kid && $$kid; $kid = $kid->sibling ) {
            return 1 if _op_uses_args( $kid, $cv );
        }
    }
    return 0;
}

# Resolve the GV short name of a gv/gvsv/aelemfast op.
#
# Unthreaded perls store the GV on the op (B::SVOP->sv); threaded perls store it
# in the pad (B::PADOP->padix, or an SVOP whose sv is a B::SPECIAL and whose
# ->targ is the index). The same two-branch shape as
# SoN::FromOptree::_gv_op_slot, which is file-scoped inside a class block there
# and so cannot be shared without exporting it. B core is NOT an option:
# B::PADOP->gv reads PL_curpad, which is unset during static analysis, so it
# returns a null B::SPECIAL.
#
# Deliberately does NOT swallow errors. An eval here would turn a producer bug
# into undef -> uses_args=false -> @_ silently not materialised for a callee
# that reads it. The one caller runs inside _walk_package's try/catch, which
# reports a non-GAP exception LOUDLY as an internal error.
sub _op_gv_name {
    my ( $op, $cv ) = @_;

    my $slot;
    if ( $op->can('sv') ) {
        my $sv = $op->sv;
        $slot = $sv if defined $sv && ref $sv && $$sv;
    }
    if ( !$slot ) {
        my $ix = $op->can('padix') ? $op->padix : $op->targ;
        if ($ix) {
            my $padl = $cv->PADLIST;
            if ( defined $padl && $$padl ) {
                my $s = $padl->ARRAYelt(1)->ARRAYelt($ix);
                $slot = $s if defined $s && ref $s && $$s;
            }
        }
    }
    return undef unless $slot && $slot->isa('B::GV');
    return $slot->NAME;
}

# _extract_class($graphs, $pkg_name, $stash) — build the declarative class
# structure for a feature-class package: name, parent (:isa), fields (name,
# fieldix, param, plus default value + type from initfields_cv), method-name →
# graph-ref map, and ADJUST blocks as graph-refs.
sub _extract_class {
    my ( $graphs, $pkg_name, $stash ) = @_;

    no strict 'refs';

    my %class = (
        name    => $pkg_name,
        # A `class`, not just a package: the classes section also records
        # plain packages (their subs), with the same keys, and an empty class
        # is otherwise indistinguishable from a package with no subs. The
        # deparser needs it to emit `class NAME { ... }`.
        is_class => 1,
        parent  => SoN::ClassAux::superclass_name($stash),
        fields  => _extract_fields( $pkg_name, $stash ),
        methods => {},
        adjusts => [],
    );


    # A `:reader` field synthesizes an accessor CV named after the field (sans
    # sigil). That CV is NOT flagged CVf_METHOD and its body reads the field via
    # a pad slot whose padname is NOT is_field-tagged, so it cannot lower as a
    # method graph — the backend instead synthesizes it from the field's :reader
    # attribute. Map each field's short name so a matching non-method CV is
    # recognized as its reader and tagged (is_reader) rather than emitted as a
    # user-method graph that would shadow the synthesized accessor.
    my %field_by_short =
        map { ( substr( $_->{name}, 1 ) => $_ ) } $class{fields}->@*;

    # Map each method name to its per-method graph ref (the fully-qualified key
    # under which _walk_package translated it into $graphs).
    for my $name ( sort keys %$stash ) {
        next if $name =~ /::$/;
        next if $name =~ /^[^a-zA-Z_]/;
        my $gv = eval { svref_2object( \*{"${pkg_name}::${name}"} ) };
        next unless defined $gv && $gv->isa('B::GV');
        # (A METHOD-CACHE ENTRY -- an inherited method perl looked up and
        # cached in this stash, GvCVGEN set -- is its declaring class's)
        next if $gv->CVGEN;
        my $cv = $gv->CV;
        next unless $$cv && !$cv->isa('B::SPECIAL');
        my $start = eval { $cv->START };
        next unless defined $start && $$start;    # skip the synthesized `new` XSUB

        # A :reader accessor: a non-CVf_METHOD CV whose name matches a declared
        # field. Tag the field :reader (the backend synthesizes the accessor)
        # and do NOT emit its body as a shadowing user-method graph.
        # TWO DIFFERENT FLAGS, and B::CVf_METHOD is the misleading one.
        # Measured on 5.42 (cv.h: CVf_METHOD is a back-compat alias for
        # CVf_NOWARN_AMBIGUOUS, the legacy `:method` ATTRIBUTE; CVf_IsMETHOD is
        # "a real method of a real class"):
        #
        #                        CvFLAGS   &0x1  &0x100000
        #   method get           0x101001    1       1
        #   sub helper           0x001000    0       0
        #   sub attr :method     0x001001    1       0     <- attribute only
        #   :reader accessor     0x101000    0       1
        #
        # NOT interchangeable: `sub attr :method` has no implicit invocant but
        # sets 0x1, and a :reader accessor sets 0x100000 yet must not be treated
        # as a user method. Each test keeps the flag that answers ITS question.
        my $has_method_attr = $cv->CvFLAGS & 0x1;        # legacy :method attr
        my $is_method       = $cv->CvFLAGS & 0x100000;   # CVf_IsMETHOD
        if ( !$has_method_attr && ( my $f = $field_by_short{$name} ) ) {
            $f->{is_reader} = 1;

            # AND RECORD IT AS A METHOD. A `:reader` IS a callable method of
            # this class, and leaving it out of {methods} made it findable
            # nowhere: chalk had to add a MOP::Field->is_reader accessor purely
            # to recover a return type this record should have carried.
            #
            # Safe only NOW THAT THE BODY IS RIGHT. While the reader's graph
            # read a LexicalAccess, listing it here would have handed consumers a
            # plausible method whose body lowers to the wrong thing -- worse
            # than the absence, because a missing record is visible and a wrong
            # body is not. _readers_read_fields makes the body a FieldAccess,
            # which is what unblocks this half.
            #
            # It stays OUT of {subs}: _record_sub's is_reader guard still holds,
            # and a reader dual-listed under both keys would be one callable
            # under two contradictory descriptions.
            $class{methods}{$name} = "${pkg_name}::${name}";
            next;
        }

        # A `method` carries an implicit invocant; a plain `sub` inside a
        # class block does not. They become DIFFERENT metaobjects downstream
        # (MOP::Method vs MOP::Sub), so the wire must tell them apart.
        # _record_sub fills in {subs} during the CV walk.
        if ($is_method) {
            # THE METHOD VALUE STAYS A GRAPH-NAME STRING. Consumers in BOTH
            # repos use it directly as a key into the top-level {methods} graph
            # map -- `$data->{methods}{ $methods->{val} }` producer-side,
            # `$graphs->{ $methods->{$mname} }` in the chalk loader. Making it a
            # hashref broke three producer tests and would have broken the
            # loader in lockstep, for no gain at this slice.
            #
            # The signature rides in a SIBLING map keyed by the same method
            # name, which is additive: an old consumer ignores it.
            $class{methods}{$name} = "${pkg_name}::${name}";

            # WHERE IT IS DECLARED, so an emitter can keep the source's order:
            # {methods} is a map, and sorting it by name reordered chalk's
            # Optimizer::Pass against the golden its codegen test compares.
            $class{method_lines}{$name} = _cv_line($cv);

            # The invocant is NOT a parameter. Perl emits methstart() for it and
            # argcheck counts only the DECLARED params, so the first user
            # parameter is argelem(0) -- no reserved index is needed in either
            # direction (TurboFan reserves negative slots because JS's receiver
            # sits outside `arguments`; that fact does not transfer).
            $class{method_signatures}{$name} = {
                _cv_signature($cv)->%*,
                invocant => 1,
            };

            # The RETURN TYPE rides in its own sibling map, for the same reason
            # and by the same pattern as the signature above: the method value
            # must stay a bare graph-name string, so anything else a consumer
            # needs about a method is keyed by name alongside it.
            #
            # DECLARED HERE for the same reason as the sub path's `return_type`
            # (see _record_sub): this walk built the Return and knows its value
            # node. Without it, a consumer's only recourse is to re-derive the
            # type by walking the method graph -- and for methods that was not
            # merely redundant, it was the ONLY source. Measured before this
            # landed: return_type absent for 9 of 9 class methods, while chalk's
            # loader carried a whole fixpoint (_stamp_method_call_reprs) to
            # reconstruct it.
            #
            # `Unknown` is SENT, never omitted, matching the sub path: an absent
            # field is not a type, and it forces every consumer to invent a
            # meaning.
            #
            # The graph is translated from THIS CV rather than looked up in
            # $graphs: at this point the method's graph is not in there yet.
            # _extract_class records the name -> graph-key map, and the CVs are
            # translated afterwards by _walk_package or _translate_class_methods
            # (see the comment at :201). Looking it up here yielded `Unknown`
            # for every method -- measured, before this was corrected.
            #
            # Reuses an already-translated graph when one exists, so a method
            # walked by _walk_package first is not translated twice.
            # Unlike the two sites above, a failure here DEGRADES rather than
            # deletes: _graph_return_type(undef) yields 'Unknown', so the
            # method still reaches the wire, just untyped. That is a legitimate
            # answer -- but an unexpected die is still a bug worth hearing
            # about, and `eval {}` said nothing. A GAP is expected here (the
            # method genuinely does not translate) and stays quiet, since the
            # walk that owns that method reports it.
            my $g = $graphs->{"${pkg_name}::${name}"};
            unless ($g) {
                try { $g = _translate_once($cv) }
                catch ($e) {
                    warn "B::SoN: INTERNAL ERROR deriving return type for "
                       . "${pkg_name}::${name} (it will read Unknown): $e"
                        unless $e =~ /^GAP:/;
                }
            }
            $class{method_return_types}{$name} = _graph_return_type($g);
        }
    }

    # Field defaults: walk initfields_cv, pair each field (by declaration order)
    # with its default value, and stamp the field type from the default. Each
    # default is emitted as a one-node Constant graph referenced from the field.
    _wire_field_defaults( $graphs, $pkg_name, $stash, $class{fields} );

    # ADJUST blocks: translate each ADJUST CV to a graph and reference it.
    # adjust_cvs is the FLATTENED chain (incl. inherited); emit OWN-only here so
    # the consumer does not double-apply a parent's ADJUST. We approximate
    # own-only by emitting only the blocks beyond the parent's count.
    my @adj_cvs = SoN::ClassAux::adjust_cvs($stash);
    my $parent  = SoN::ClassAux::superclass_name($stash);
    my $inherited = 0;
    if ( defined $parent ) {
        no strict 'refs';
        # COUNTED, NOT `scalar`: adjust_cvs returns a list, and in scalar
        # context it gave the parent's last block -- a code reference whose
        # address emptied the range below and dropped every block of the
        # child's own, silently.
        $inherited = () = SoN::ClassAux::adjust_cvs( \%{"${parent}::"} );
    }
    my $aix = 0;
    for my $i ( $inherited .. $#adj_cvs ) {
        # adjust_cvs returns coderefs; translate takes a coderef directly.
        #
        # A DROPPED ADJUST IS A MISCOMPILE, NOT A GAP. The block does not reach
        # $class{adjusts}, so the consumer constructs the object WITHOUT
        # running it -- a silently wrong object rather than an honest refusal.
        # A bare `eval {}; next unless $g` said nothing about why, which is how
        # a stale workaround elsewhere (argelem declining to stamp `Array` for
        # a die the lattice stopped throwing) stayed invisible.
        #
        # Same policy as the method walk above: a GAP is the translator
        # speaking; anything else is a bug in us and must not be mistaken for
        # a refusal. Both are reported -- neither is silent.
        my $g;
        try {
            $g = SoN::FromOptree->translate( $adj_cvs[$i] );
        }
        catch ($e) {
            warn "B::SoN: ${pkg_name} ADJUST block $i dropped -- the object "
               . "will be constructed WITHOUT it: $e";
            # (...SO THE PROGRAM IS REFUSED, on the wire, by name: a warning
            # left chalk to build the object without it, silently -- `` for
            # perl's `bigsmall`, found by llvm-adjust-runs-its-branches.t)
            ( my $why = $e ) =~ s/\n.*//s;
            $START_UP //= "GAP: ${pkg_name}'s ADJUST block $i is refused ($why), so no object of it is built as perl builds it -- not yet lowered";
        }
        next unless $g;
        my $key = "${pkg_name}::__ADJUST_${aix}";
        $graphs->{$key} = $g;
        push $class{adjusts}->@*, $key;
        $aix++;
    }

    return \%class;
}

# _wire_field_defaults($graphs, $pkg_name, $stash, $fields) — extract each
# field's default value from the initfields_cv and attach has_default,
# default_ref (a one-node Constant graph), and a type inferred from the default.
sub _wire_field_defaults {
    my ( $graphs, $pkg_name, $stash, $fields ) = @_;

    my $init = SoN::ClassAux::initfields_cv($stash);
    return unless defined $init;
    my $cv = svref_2object($init);

    # Each field produces one initfield op, in declaration (fieldix) order.
    my @defaults;   # fieldix => default const op (or undef)
    my @unmodeled;  # fieldix => 1 when a default exists that is not modeled
    my @expr;       # fieldix => the op computing an unmodeled default
    # The same first index _extract_fields numbers from.
    my ($idx) = sort { $a <=> $b } map { $_->{fieldix} } @$fields;
    $idx //= 0;
    _walk_initfields( $cv->ROOT, sub ($default_op, $has_default, $expr) {
        if ( $has_default && !defined $default_op ) {
            $unmodeled[$idx] = 1;
            $expr[$idx] = $expr;
        }
        $defaults[$idx++] = $default_op;
    });

    my $factory = SoN::IR::NodeFactory->new;
    for my $f (@$fields) {
        my $fix = $f->{fieldix};
        my $dop = $defaults[$fix];
        # A COMPUTED DEFAULT -- `field $t = time` -- is a graph of its own,
        # run at each construction. One that reaches outside it (an earlier
        # field, a file lexical) is said so, for a consumer to refuse, rather
        # than dropped.
        if ( !defined $dop && $unmodeled[$fix] ) {
            my $g = eval { SoN::FromOptree->translate_field_default( $cv, $expr[$fix] ) };
            unless ($g) {
                $f->{default_unmodeled} = 1;
                next;
            }
            my $key = "${pkg_name}::__DEFAULT_${fix}";
            $graphs->{$key}   = $g;
            $f->{has_default} = 1;
            $f->{default_ref} = $key;
            # (perl runs it in the field's context: a list for an @ or % field)
            $f->{default_context} = substr( $f->{name}, 0, 1 ) eq '$' ? 'scalar' : 'list';
            # Typed by what `:param` admits, as a constant default is below:
            # the graph's value is no promise about a caller's argument.
            # AN AGGREGATE FIELD IS ITS SIGIL: `field %items = (...)` returns a
            # list from its graph, but the field is a Hash (pvm 153).
            my %agg = ( '%' => 'Hash', '@' => 'Array' );
            $f->{type} = $f->{is_param} ? 'Scalar'
                       : $agg{ substr( $f->{name} // '', 0, 1 ) } // _graph_return_type($g);
            next;
        }
        next unless defined $dop;

        my $start = $factory->make_cfg('Start');
        my ($value_node, $field_type);

        # An aggregate default (`field $items = [1,2,3]` / `{a=>1}`) is an
        # anonlist/anonhash of const children: build an ArrayRef/HashRef of
        # Constants, so the field types ArrayRef/HashRef and a read of it lowers
        # (zhi 019f61ad). A scalar default is a single Constant.
        if ( $dop->name eq 'anonlist' || $dop->name eq 'anonhash' ) {
            my @elems;
            my $k = $dop->first;
            while ( $$k ) {
                if ( $k->name eq 'const' ) {
                    my ( $v, $st, $ct ) = _const_op_value( $cv, $k );
                    push @elems, $factory->make('Constant',
                        value => $v, stamp => $st, const_type => $ct )
                        if defined $st;
                }
                $k = $k->sibling;
            }
            # THE OP NAME AND THE TYPE ARE TWO THINGS. This line used to be
            # `$field_type = $agg_op`, which worked only because the constructor
            # was NAMED for the type it produced -- the exact conflation the
            # ArrayRef -> ArrayLiteral rename exists to break. `[1,2,3]` is
            # built by an ArrayLiteral and IS an ArrayRef; the node is not its
            # own type.
            my $is_list = $dop->name eq 'anonlist';
            my $agg_op  = $is_list ? 'ArrayLiteral' : 'HashLiteral';
            $field_type = $is_list ? 'ArrayRef'     : 'HashRef';
            # STAMPED, or it renders as a list: `field $r = (1, 2)` holds 2.
            $value_node = $factory->make( $agg_op, inputs => \@elems,
                stamp => SoN::MOP::Type->named($field_type) );
        }
        # AN AGGREGATE FIELD'S LIST -- `field %m = (a => 1)` -- is a list of
        # constants under a null. Unrecognised, it was dropped and the field
        # started empty.
        elsif ( $dop->name eq 'null' ) {
            my @elems;
            for ( my $k = $dop->first; $$k; $k = $k->sibling ) {
                next if $k->name eq 'pushmark';
                my ( $v, $st, $ct ) = _const_op_value( $cv, $k );
                push @elems, $factory->make('Constant',
                    value => $v, stamp => $st, const_type => $ct );
            }
            my $is_hash = substr( $f->{name}, 0, 1 ) eq '%';
            $field_type = $is_hash ? 'Hash' : 'Array';
            $value_node = $factory->make(
                ( $is_hash ? 'HashLiteral' : 'ArrayLiteral' ), inputs => \@elems,
                stamp => SoN::MOP::Type->named($field_type) );
        }
        # `= undef`: the undef Constant.
        elsif ( $dop->name eq 'undef' ) {
            $field_type = 'Undef';
            $value_node = $factory->make('Constant', value => undef,
                const_type => 'undef',
                stamp => SoN::MOP::Type->named('Undef') );
        }
        # `= {}` / `= []`: one fused emptyavhv, the hash form flagged.
        elsif ( $dop->name eq 'emptyavhv' ) {
            my $is_hash = $dop->private & 0x20;   # OPpEMPTYAVHV_IS_HV
            $field_type = $is_hash ? 'HashRef' : 'ArrayRef';
            $value_node = $factory->make(
                ( $is_hash ? 'HashLiteral' : 'ArrayLiteral' ), inputs => [],
                stamp => SoN::MOP::Type->named($field_type) );
        }
        else {
            my ( $value, $stamp, $const_type ) = _const_op_value( $cv, $dop );
            # A CONSTANT IT CANNOT READ is a default it cannot carry -- said
            # so, as for a computed one, rather than dropped.
            unless ( defined $stamp ) {
                $f->{default_unmodeled} = 1;
                next;
            }
            $field_type = $stamp->plain->name;
            $value_node = $factory->make('Constant',
                value => $value, stamp => $stamp, const_type => $const_type );
        }

        # Produce-time control: control is carried on control_in, never
        # flattened into inputs -- SoN::IR::Node::Return's contract is
        # inputs=[value], control_in=predecessor.
        my $ret = $factory->make_cfg('Return', inputs => [ $value_node ] );
        $ret->set_control_in($start);
        # (the memory it ends at is the graph's first: wire v2 names it)
        $ret->set_mem_in( $factory->make('MemStart') );

        my $key = "${pkg_name}::__DEFAULT_${fix}";
        $graphs->{$key} = SoN::IR::Graph->new( start => $start, returns => [$ret] );
        $f->{has_default} = 1;
        $f->{default_ref} = $key;
        # (perl runs it in the field's context: a list for an @ or % field)
        $f->{default_context} = substr( $f->{name}, 0, 1 ) eq '$' ? 'scalar' : 'list';
        # A DEFAULT TYPES A FIELD ONLY WHEN NOTHING OUTSIDE CAN WRITE IT.
        #
        # `field $v :param = 0` recorded Int from the default. That is a true
        # fact about the INITIALISER and a false one about the FIELD: `:param`
        # lets a caller pass anything, and perl agrees --
        #
        #   Box->new(v => "hello")  ->  hello
        #   Box->new(v => [1,2])    ->  an ARRAY ref
        #
        # So the recorded type is the JOIN of the default with what `:param`
        # admits. Nothing constrains the argument, so that is `Scalar` -- which
        # is not nothing: it excludes Array, Hash, Code and Glob.
        #
        # The same shape as `my $x = 0; sub f() { $x }` -- Int at the
        # assignment, but f's return is the join over every WRITER. A field
        # WITHOUT `:param` has no outside writer: its default stands unless a
        # method stores to it (_widen_stored_fields).
        #
        # A method body may still narrow this: `$v / 2` meets Scalar with the
        # Num that `/` requires and gets Num, which is how a use site recovers
        # precision the declaration cannot promise.
        if ( $f->{is_param} && defined $field_type ) {
            $field_type = SoN::MOP::Type->named($field_type)->join(SoN::MOP::Type->named('Scalar'))->name;
        }
        $f->{type}        = $field_type;
    }
    return;
}

# _walk_initfields($op, $cb) — for each initfield in the initfields optree (in
# order), invoke $cb with the op holding its default value, or undef when the
# field has no constant default. A :param field is
# `initfield -> ... -> helemexistsor(param-lookup, DEFAULT)`; a plain-default
# field is `initfield -> CONST`; a bare field has no usable default.
sub _walk_initfields {
    my ( $op, $cb ) = @_;
    return unless $$op;
    if ( $op->name eq 'initfield' ) {
        $cb->( _initfield_default($op), _initfield_has_default($op),
               _initfield_default_expr($op) );
        return;
    }
    if ( $op->can('first') ) {
        my $k = $op->first;
        while ($$k) { _walk_initfields( $k, $cb ); $k = $k->sibling; }
    }
    return;
}

# _initfield_has_default($initfield_op) -- true when the field HAS a default,
# modeled or not. A REQUIRED :param's initfield has a child too -- the
# helemexistsor lookup, whose else-arm is the `die` for a missing argument --
# and that is no default at all.
sub _initfield_has_default {
    my ($op) = @_;
    my $child = $op->can('first') ? $op->first : undef;
    return 0 unless $child && $$child;
    $child = $child->first while $child->name eq 'null' && $child->can('first') && ${ $child->first }
                              && $child->first->name ne 'pushmark';
    if ( $child->name eq 'helemexistsor' ) {
        my $last;
        for ( my $k = $child->first; $$k; $k = $k->sibling ) { $last = $k }
        return ( $last && $last->name ne 'die' ) ? 1 : 0;
    }
    return 1;
}

# _is_default_value_op($op) -- an op a field default can be built from:
# a constant, an `undef`, an empty `[]`/`{}`, or `[...]`/`{...}` of constants.
sub _is_default_value_op {
    my ($o) = @_;
    return $o && $$o && $o->name =~ /\A(?:const|undef|emptyavhv|anonlist|anonhash)\z/;
}

# _initfield_default_expr($initfield_op) -- the op computing the field's
# default, constant or not: a :param's else-arm, or initfield's own child.
# Only meaningful when _initfield_has_default says there is one.
sub _initfield_default_expr {
    my ($op) = @_;
    my $child = $op->can('first') ? $op->first : undef;
    return undef unless $child && $$child;    # a bare field
    $child = $child->first while $child->name eq 'null' && $child->can('first') && ${ $child->first }
                              && $child->first->name ne 'pushmark';
    return $child unless $child->name eq 'helemexistsor';
    my $last;
    for ( my $k = $child->first; $$k; $k = $k->sibling ) { $last = $k }
    return $last;
}

# _initfield_default($initfield_op) — the op node holding the field's default
# value, or undef. Descends through the wrapping null/helemexistsor.
sub _initfield_default {
    my ($op) = @_;
    # initfield's child is the value expression (possibly wrapped in null).
    my $child = $op->can('first') ? $op->first : undef;
    return undef unless $child && $$child;
    # NOT INTO A LIST: a null over a pushmark is an aggregate field's list.
    $child = $child->first while $child->name eq 'null' && $child->can('first') && ${ $child->first }
                              && $child->first->name ne 'pushmark';

    if ( $child->name eq 'helemexistsor' ) {
        # :param field: the OR-else (last child) is the default.
        my $last;
        my $k = $child->first;
        while ($$k) { $last = $k; $k = $k->sibling; }
        return _is_default_value_op($last) ? $last : undef;
    }
    # A scalar default is a `const`; an aggregate default (`field $x = [1,2,3]`
    # / `{a=>1}`) is an `anonlist`/`anonhash` (built as a ref).
    return $child if _is_default_value_op($child);
    # An aggregate field's list: a null over pushmark and consts only.
    if ( $child->name eq 'null' && $child->can('first') ) {
        for ( my $k = $child->first; $$k; $k = $k->sibling ) {
            return undef unless $k->name eq 'pushmark' || $k->name eq 'const';
        }
        return $child;
    }
    return undef;
}

# _const_op_value($cv, $const_op) — (value, stamp, const_type) for a const op,
# resolving a shared B::SPECIAL through the pad (as the FromOptree const handler
# does). Only simple scalar defaults (Int/Num/Str) are recovered.
sub _const_op_value {
    my ( $cv, $op ) = @_;
    my $sv   = $op->sv;
    my $targ = $op->targ;
    if ( ( !$$sv || $sv->isa('B::SPECIAL') ) && $targ ) {
        my $padl = $cv->PADLIST;
        $sv = $padl->ARRAYelt(1)->ARRAYelt($targ) if $$padl;
    }
    # PERL'S SHARED SVs, as FromOptree's constant reader maps them: `= true`
    # and `= false` fold to &PL_sv_yes / &PL_sv_no, a B::SPECIAL whose index
    # names which. Unanswered, a `:param = false` default was dropped and the
    # field became required.
    if ( $sv && $sv->isa('B::SPECIAL') ) {
        my $idx = $$sv;
        return ( undef, SoN::MOP::Type->named('Undef'), 'undef' ) if $idx == 1;
        return ( 1,  SoN::MOP::Type->named('Boolean'), 'boolean' ) if $idx == 2;
        return ( '', SoN::MOP::Type->named('Boolean'), 'boolean' ) if $idx == 3;
    }
    return ( undef, undef, undef ) unless $sv && $$sv && !$sv->isa('B::SPECIAL');

    if ( $sv->isa('B::IV') && !$sv->isa('B::PVIV') ) {
        return ( $sv->int_value, SoN::MOP::Type->named('Int'), 'integer' );
    }
    if ( $sv->isa('B::NV') && !$sv->isa('B::PVNV') ) {
        return ( $sv->NV, SoN::MOP::Type->named('Num'), 'number' );
    }
    if ( $sv->FLAGS & B::SVf_IOK() ) {
        return ( $sv->int_value, SoN::MOP::Type->named('Int'), 'integer' );
    }
    if ( $sv->FLAGS & B::SVf_NOK() ) {
        return ( $sv->NV, SoN::MOP::Type->named('Num'), 'number' );
    }
    if ( $sv->can('PV') ) {
        return ( $sv->PV, SoN::MOP::Type->named('Str'), 'string' );
    }
    return ( undef, undef, undef );
}

# _extract_fields($pkg_name, $stash) — collect ALL of the class's declared
# fields. The authoritative full list comes from the initfields_cv optree, which
# has one `initfield` op per declared field in fieldix order (so it sees fields
# no user method references — a :reader-only field, an ADJUST-only field). The
# initfield op yields the fieldix, :param flag, and param name; the field's
# variable NAME (e.g. `$double`) is not on the op, so it is recovered from a
# FIELD padname in any method or ADJUST CV that references the field, falling
# back to `$` + param_name (or a placeholder) when nothing references it.
sub _extract_fields {
    my ( $pkg_name, $stash ) = @_;

    no strict 'refs';

    # fieldix -> variable name, from the class's OWN field padnames
    # (SoN::ClassAux::class_field_names walks HvAUX(stash)->xhv_class_fields).
    # This is authoritative and independent of whether any method/ADJUST body
    # references the field -- the old code scavenged field padnames from
    # referencing CVs and fell back to `$` + param_name when nothing referenced
    # the field, which yielded the wrong name for a custom `:param(NAME)` where
    # NAME != the variable name (e.g. `$left :param(alpha)` -> `$alpha`, breaking
    # reader detection). The class field list has the real `$left` (zhi 019f4625).
    my %varname;
    my @field_pairs = SoN::ClassAux::class_field_names($stash);
    while ( my ( $name, $fieldix ) = splice @field_pairs, 0, 2 ) {
        $varname{$fieldix} //= $name;
    }

    # The declarative field list, in fieldix order, from the initfields optree.
    my @fields;
    my $init = SoN::ClassAux::initfields_cv($stash);
    if ( defined $init ) {
        my $init_cv = svref_2object($init);
        # FROM THE CLASS'S FIRST INDEX, NOT 0. perl numbers fields across the
        # parent chain, so a subclass's first field follows its parent's --
        # counted from 0 it found no name (`$field0`) and the wrong index,
        # and every access to it refused.
        my $ix      = _first_fieldix(\%varname);
        _walk_initfield_ops( $init_cv->ROOT, sub ($op) {
            my ( $is_param, $param_name ) = _initfield_param( $init_cv, $op );
            my $name = $varname{$ix}
                // ( defined $param_name ? "\$$param_name" : "\$field$ix" );
            push @fields, {
                name       => $name,
                fieldix    => $ix,
                is_param   => ( $is_param ? 1 : 0 ),
                param_name => $param_name,
            };
            $ix++;
        });
    }

    return \@fields;
}

# _first_fieldix(\%varname) -- the index of the class's own first field: the
# lowest one its field list names, or 0 for a class with none.
sub _first_fieldix {
    my ($varname) = @_;
    my ($min) = sort { $a <=> $b } keys %$varname;
    return $min // 0;
}

# _walk_initfield_ops($op, $cb) — invoke $cb once per `initfield` op, in optree
# (declaration / fieldix) order. Mirrors _walk_initfields but hands the initfield
# op itself to the callback (that one walks to the default value).
sub _walk_initfield_ops {
    my ( $op, $cb ) = @_;
    return unless $$op;
    if ( $op->name eq 'initfield' ) {
        $cb->($op);
        return;
    }
    if ( $op->can('first') ) {
        my $k = $op->first;
        while ($$k) { _walk_initfield_ops( $k, $cb ); $k = $k->sibling; }
    }
    return;
}

# _initfield_param($cv, $initfield_op) — (is_param, param_name) for a field. A
# :param field's value expression is `helemexistsor(%(params){NAME}, DEFAULT)`;
# the NAME const (the sibling of the params padhv) is the constructor param name.
# A non-:param field has no helemexistsor, so is_param is false.
sub _initfield_param {
    my ( $cv, $op ) = @_;
    my $child = $op->can('first') ? $op->first : undef;
    return ( 0, undef ) unless $child && $$child;
    $child = $child->first
        while $child->name eq 'null' && $child->can('first') && ${ $child->first };
    return ( 0, undef ) unless $child->name eq 'helemexistsor';

    # helemexistsor's first child is the params hash-elem lookup:
    # null? -> (padhv %(params), const PARAMNAME). Descend to the padhv, then
    # its sibling const is the param name.
    my $hx = $child->first;
    $hx = $hx->first
        while $hx->name eq 'null' && $hx->can('first') && ${ $hx->first };
    my $key = $hx->sibling;
    return ( 1, undef ) unless $key && $$key && $key->name eq 'const';

    my $sv   = $key->sv;
    my $targ = $key->targ;
    if ( ( !$$sv || $sv->isa('B::SPECIAL') ) && $targ ) {
        my $padl = $cv->PADLIST;
        $sv = $padl->ARRAYelt(1)->ARRAYelt($targ) if $$padl;
    }
    my $pname = ( $sv && $$sv && $sv->can('PV') ) ? $sv->PV : undef;
    return ( 1, $pname );
}

SoN::XS::overlay(__PACKAGE__);

1;
