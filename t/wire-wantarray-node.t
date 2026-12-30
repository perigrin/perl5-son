# ABOUTME: wantarray is a node the CALLSITE resolves, not a refusal.
# ABOUTME: The callsite already carries its context on the Call's `want` field.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::Wire ();

my $PERL = $^X;
my $dir  = tempdir(CLEANUP => 1);

sub wire ($src, $name) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "use 5.42.0;\n$src\n";
    close $fh;
    my $out = qx{$PERL -Ilib -MO=SoN,sereal,package=main $file 2>$dir/$name.err};
    open my $eh, '<', "$dir/$name.err" or die;
    my $err = do { local $/; <$eh> } // '';
    my $w = (length $out && $out =~ /\A=\xF3rl/) ? eval { SoN::Wire::by_name(Sereal::Decoder->new->decode($out)) } : undef;
    return ($w, $err);
}

sub nodes_of ($w, $meth) {
    return [ map { { $_->%*, ($_->{fields} // {})->%* } }
             ($w->{methods}{$meth}{nodes} // [])->@* ];
}

# WANTARRAY IS NOT A RUNTIME PROPERTY THE PRODUCER CANNOT SEE. It reports the
# CALLSITE's context, and the callsite already carries that: entersub's
# OPf_WANT reaches the wire as the Call node's `want` field, distinct per call.
#
#     my @l = f()   entersub lKS   want='list'
#     my $s = f()   entersub sKS   want='scalar'
#     f()           entersub vKS   want='void'
#
# The producer refused it on the grounds that "a perl sub is compiled once and
# cannot see its caller" -- true of perl's INTERPRETER, and not binding on a
# GRAPH. The same file already builds BOTH READINGS for a multi-value return
# and lets the callsite's `want` pick (_list_return_value). wantarray is that
# mechanism one node earlier.
#
# MEASURED on 5.42.0, all three contexts:
#
#     list    "1"     is_bool TRUE
#     scalar  ""      is_bool TRUE
#     void    undef
#
# so the type is join(Boolean, Undef) = Scalar. NOT Boolean alone: the void
# reading is genuinely undef, and claiming Boolean would lower an i1 for a
# value that is undef at runtime -- the trade this producer refuses.
subtest 'wantarray builds a node instead of refusing' => sub {
    my ($w, $err) = wire('sub f { wantarray } my @l = f(); print scalar(@l);', 'wa_node');
    unlike $err, qr/GAP/, 'wantarray no longer refuses';
    unlike $err, qr/INTERNAL/, 'and does not crash';
    ok $w, 'a graph was emitted' or return;
    my $n = nodes_of($w, 'main::f');
    ok scalar(grep { $_->{op} eq 'Wantarray' } $n->@*),
        'the callee body contains a Wantarray node';
};

# THE TYPE IS THE JOIN OVER ALL THREE CONTEXTS. Scalar, because void yields
# undef. A Boolean stamp here would be a claim perl does not support.
subtest 'wantarray is stamped Scalar, not Boolean' => sub {
    my ($w, $err) = wire('sub f { wantarray } my @l = f(); print scalar(@l);', 'wa_stamp');
    ok $w, 'a graph was emitted' or return;
    my ($wa) = grep { $_->{op} eq 'Wantarray' } nodes_of($w, 'main::f')->@*;
    ok defined $wa, 'the node exists' or return;
    isnt $wa->{stamp}, 'Boolean', 'not Boolean -- the void reading is undef';
    is $wa->{stamp}, 'Scalar', 'join(Boolean, Undef) is Scalar';
};

# THE CALLSITE STILL CARRIES ITS CONTEXT, which is what makes the node
# resolvable at all. Asserted so the node cannot be added while the edge that
# gives it meaning is dropped.
subtest 'each callsite records its own context' => sub {
    my ($w, $err) = wire(
        'sub f { wantarray } my @l = f(); my $s = f(); print scalar(@l), ($s//"u");', 'wa_calls');
    ok $w, 'a graph was emitted' or return;
    my @calls = grep { $_->{op} eq 'Call' && ($_->{name} // '') eq 'main::f' }
                nodes_of($w, 'main::__PROGRAM__')->@*;
    is scalar(@calls), 2, 'the two callsites are DISTINCT nodes, not hash-consed'
        or return;
    my %want = map { ($_->{want} // 'none') => 1 } @calls;
    ok $want{list},   'one callsite says list';
    ok $want{scalar}, 'the other says scalar';
};

# THE REAL IDIOM, and the one perl's own t/op/ uses: a ternary on wantarray
# returning a list or a scalar. Both arms must survive.
# THE REAL IDIOM: a ternary on wantarray returning a list or a scalar. Both
# arms survive, the list arm as its whole list; the round trip is asserted in
# t/deparse-a-ternary-with-a-multi-element-list-arm.t.
subtest 'the ternary idiom lowers with its list arm' => sub {
    my ($w, $err) = wire(
        'sub f { wantarray ? (1,2) : "s" } my @l = f(); print scalar(@l);', 'wa_ternary');
    unlike $err, qr/GAP:|INTERNAL/, 'no refusal and no crash';
    ok $w && $w->{methods}{'main::f'}, 'and the callee reaches the wire';
};

# A SINGLE-VALUE wantarray ternary is the part that fully works today.
subtest 'a single-value wantarray ternary translates end to end' => sub {
    my ($w, $err) = wire(
        'sub f { wantarray ? "L" : "S" } my @l = f(); print scalar(@l);', 'wa_single');
    unlike $err, qr/GAP:|INTERNAL/, 'it lowers';
    ok $w && $w->{methods}{'main::f'}, 'and the callee reaches the wire';
};

# A MULTI-ELEMENT TERNARY ARM IN A SUB BODY WAS A SILENT DROP, and the
# wantarray idiom is what surfaced it. The guard required the ternary op to be
# marked list-context -- but a sub's return context belongs to its CALLER, so
# the op carries no want at all:
#
#     my @l = $c ? (1,2) : ("s")     cond_expr lK/1
#     sub g { $c ? (1,2) : ("s") }   cond_expr K/1
#
# perl gives 2 elements both ways. The arm's value is everything it pushed
# above the base -- the ARM DELTA -- whatever the op's declared context, so
# both forms lower the same way. That they give perl's answers is asserted
# by the round trips in t/deparse-a-ternary-with-a-multi-element-list-arm.t.
subtest 'a multi-element ternary arm lowers in a sub body as at top level' => sub {
    my (undef, $e1) = wire('my $c=1; my @l = $c ? (1,2) : ("s"); print scalar(@l);', 'mt_top');
    unlike $e1, qr/GAP:|INTERNAL/, 'the top-level form lowers';
    my (undef, $e2) = wire('sub g { my $c=shift; $c ? (1,2) : ("s") } my @l=g(1); print scalar(@l);', 'mt_sub');
    unlike $e2, qr/GAP:|INTERNAL/, 'and so does the sub-body form';
};

# A SINGLE-VALUE TERNARY IS UNAFFECTED -- the delta guard must not refuse the
# ordinary select this path exists to lower.
subtest 'a single-value ternary still translates' => sub {
    my (undef, $err) = wire('my $c=1; my $x = $c ? "y" : "n"; print $x;', 'single_ternary');
    unlike $err, qr/GAP:|INTERNAL/, 'one value per arm still lowers';
};

# IN A BLOCK EVAL IT ASKS OF THE EVAL, and is known here (perl 5.44: each call
# of f below is in list context, and gives '', 1, undef and the caller's).
subtest 'wantarray in an eval is the eval\'s context' => sub {
    my %is = (
        'my $w = eval { wantarray }; $w'                => q{''},
        'my @w = eval { wantarray }; $w[0]'             => q{1},
        'my $w = 7; eval { $w = wantarray; 1 }; $w'     => 'undef',
        'my @w = eval { my $v = eval { wantarray }; $v }; $w[0]' => q{''},
    );
    for my $body (sort keys %is) {
        my ($w, $err) = wire("sub f { $body } my \@l = f(); print scalar(\@l);", 'wa_eval');
        ok $w, "a graph was emitted for $body" or next;
        my $n = nodes_of($w, 'main::f');
        ok !( grep { $_->{op} eq 'Wantarray' } $n->@* ), '... which asks nothing of the caller';
        my $type = $is{$body} eq 'undef' ? 'undef' : 'boolean';
        ok scalar( grep { $_->{op} eq 'Constant' && $_->{const_type} eq $type && ( defined $_->{value} ? $_->{value} || q{''} : 'undef' ) eq $is{$body} } $n->@* ),
            "... and holds $is{$body}";
    }
    my ($w) = wire('sub f { eval { wantarray } } my @l = f(); print scalar(@l);', 'wa_eval_last');
    ok scalar( grep { $_->{op} eq 'Wantarray' } nodes_of($w, 'main::f')->@* ), 'an eval that is the last statement has its sub\'s';
};

done_testing;
