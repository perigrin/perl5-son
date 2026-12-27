# ABOUTME: `@_` is an ArgsSource node, not a StashAccess entry definition.
# ABOUTME: The two are different jobs: an argument list vs a name defined outside.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $PERL = $^X;
my $dir  = tempdir(CLEANUP => 1);

sub wire_for ($src, $name) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "use 5.42.0;\nno warnings 'uninitialized';\n$src\n";
    close $fh;
    my $json = qx{$PERL -Ilib -MO=SoN,sereal,package=main $file 2>$dir/$name.err};
    die "no JSON emitted for $name" unless length $json;
    return Sereal::Decoder->new->decode($json);
}

sub nodes_of ($wire, $graph) {
    return @{ ($wire->{methods}{$graph} // {})->{nodes} // [] };
}

sub ops_of ($wire, $graph) {
    return map { $_->{op} // '' } nodes_of($wire, $graph);
}

# `@_` is the ARGUMENT LIST: created by the caller, scoped to the innermost
# enclosing sub call. `EntryDef`'s remaining job is the ENTRY DEFINITION --
# naming a value defined OUTSIDE this unit, with no value of its own.
#
# Those are different jobs. Riding both on one node is what let `$_` and `@_`
# hash-cons into a single node; the sigil closed that hazard, but the conflation
# is still there and it blocks renaming EntryDef to EntryDef (it would not
# mean one thing).
subtest '@_ is an ArgsSource, not a EntryDef' => sub {
    my $wire = wire_for('sub f { my $n = shift; $n + 1 } print f(41), "\n";', 'shift');
    my @ops = ops_of($wire, 'main::f');

    ok scalar(grep { $_ eq 'ArgsSource' } @ops),
        '@_ is an ArgsSource node' or diag "ops: @ops";
    ok !scalar(grep { $_ eq 'EntryDef' } @ops),
        'and NOT a EntryDef' or diag "ops: @ops";
};

# `$_[0]` reaches the same array, so it must reach the same node kind.
subtest '$_[N] reads the same ArgsSource' => sub {
    my $wire = wire_for('sub f { $_[0] + 1 } print f(41), "\n";', 'positional');
    my @ops  = ops_of($wire, 'main::f');
    ok scalar(grep { $_ eq 'ArgsSource' } @ops),
        '$_[0] reads an ArgsSource' or diag "ops: @ops";
};

# THE BILATERAL PARTNER, and the reason this is not just a rename: a scalar
# `$_` must NOT become an ArgsSource. It is a different variable.
subtest '$_ does not become an ArgsSource' => sub {
    my $wire = wire_for('sub f { /x/ ? 1 : 0 } $_ = "x"; print f(), "\n";', 'underscore');
    my @ops  = ops_of($wire, 'main::f');
    ok !scalar(grep { $_ eq 'ArgsSource' } @ops),
        '$_ is not an ArgsSource' or diag "ops: @ops";
};

# `&f` HANDS ON THE CALLER'S @_: an edge from it, as `f(@_)` has. (shares_args
# says the array itself, not a new one of its aliases.) `&f()` passes nothing.
subtest '&f takes @_ as its input' => sub {
    my $wire = wire_for('sub f { "@_" } sub g { &f } sub h { &f() } sub i { my $c = shift; &$c } print g(1), h(1), i(\&f, 2), "\n";', 'amper');
    my $ins = sub ($graph) {
        my %op = map { ( $_->{id} => $_->{op} ) } nodes_of( $wire, $graph );
        my ($call) = grep { $_->{op} eq 'Call' && $_->{fields}{dispatch_kind} ne 'builtin' } nodes_of( $wire, $graph );
        return join( ' ', map { $op{$_} } $call->{inputs}->@* ) . ( $call->{fields}{shares_args} ? ' shared' : '' );
    };
    is $ins->('main::g'), 'ArgsSource shared', '&f';
    is $ins->('main::h'), '', '&f()';
    is $ins->('main::i'), 'Call ArgsSource shared', '&$c: the code value, then @_';
};

# And the OTHER remaining role stays put: a package variable read before any
# write in this unit is an entry definition, and still a EntryDef until
# step 4 renames it.
subtest 'an entry definition is still a EntryDef' => sub {
    my $wire = wire_for('our $g; print $g // "u", "\n";', 'entrydef');
    my @ops  = ops_of($wire, 'main::__PROGRAM__');
    ok scalar(grep { $_ eq 'EntryDef' } @ops),
        'an unwritten package read is an EntryDef' or diag "ops: @ops";
    ok !scalar(grep { $_ eq 'ArgsSource' } @ops),
        'and not an ArgsSource';
};

done_testing;
