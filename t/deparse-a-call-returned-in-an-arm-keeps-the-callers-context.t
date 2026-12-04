# ABOUTME: A function exit merging a returned call's list with a scalar from another path
# ABOUTME: refuses: which one the caller gets depends on its context, decided at run time.

use v5.42.0;
use Test2::V0;
use JSON::PP;
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub run_perl ($src) {
    my $f = "$dir/r." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $out = qx(/usr/bin/timeout 10 $^X $f 2>/dev/null); unlink $f; return $out;
}

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,json,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { JSON::PP->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src);
    my $err  = producer_stderr();
    is $err, '', "$name: the producer says nothing";
    if (!$data) { fail "$name: translates"; return }
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) {
        my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s;
        fail "$name: renders"; diag $g; return;
    }
    my $got = run_perl($out);
    is $got, $want, $name
        or diag "--- emitted ---\n$out--- got ---\n$got--- want ---\n$want";
}


# The emission must also be QUIET: a second `my @e` in one scope is a "masks
# earlier declaration" warning, and the masked variable is the defect.
sub emits_quietly ($src, $name) {
    my $d = SoN::Deparse->new;
    my $out = $d->render(graph_of($src) // {}) // return fail "$name: renders";
    my $f = "$dir/q." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $out; close $fh;
    my $err = qx(/usr/bin/timeout 10 $^X $f 2>&1 >/dev/null); unlink $f;
    is $err, '', "$name: the emission warns nothing";
}


sub render_gap ($src) {
    my $d = SoN::Deparse->new;
    my $out = $d->render(graph_of($src) // {});
    return defined $out ? '' : ($d->gap // '');
}

# `if ($x) { return g() } return 7`: g runs in the caller's context, but the
# exit's variable was a scalar, so the arm bound g's list and assigned its
# COUNT -- a list caller got (3), not (1, 2, 3). Silent on base. chalk's
# EagerPinning::_expand_node returns _expand_if's items so.
#
# REFUSED UNTIL THE ARM RETURNED THE CALL ITSELF. The join leads straight to
# the function's exit, so `return g();` in the arm is the path's whole rest,
# and g runs in whatever context the caller gave -- list, scalar or void.
round_trips(<<'P', 'a returned call beside a returned scalar');
sub g { if (wantarray) { return (1, 2, 3) } if (defined wantarray) { return "s" } print "v"; return }
sub f { my ($x) = @_; if ($x) { return g(); } return 7; }
my @a = f(1); my @b = f(0); my $s = f(1);
print scalar(@a), scalar(@b), $s, "\n";
P
round_trips(<<'P', 'the statement-modifier spelling');
sub g { return (1, 2, 3) }
sub f { my ($x) = @_; return g() if $x; return 7; }
my @a = f(1); my $s = f(1); my $t = f(0);
print scalar(@a), $s, $t, "\n";
P
# BESIDE A LIST TOO: the exit's scalar reading of the call's path took the
# list's count, where perl's scalar call of g gives its last value -- 3
# against 6. It matched only while g's list was (1, 2, 3).
round_trips(<<'P', 'a returned call beside a returned list, in both contexts');
sub g { return (4, 5, 6) }
sub f { my ($x) = @_; if ($x) { return g(); } return (7, 8); }
my @a = f(1); my $s = f(1); my @b = f(0); my $t = f(0);
print scalar(@a), $s, scalar(@b), $t, "\n";
P
# A METHOD CALL RETURNED IN AN ARM is bound to the exit's scalar too: no
# `want` on the Call says it runs in the caller's context, and a list caller
# got its last value alone. chalk's EagerPinning::_expand_node.
# REFUSED NOW (audit 7, V4): the merge of a call no one can resolve here
# with another exit's value is one value on the wire, and chalk printed 167
# for perl's 367. The deparser's round trip was right; the wire was not.
{
    graph_of(<<'P');
package O {
    sub new { bless {}, shift }
    sub items { return (4, 5, 6) }
    sub f { my ($o, $x) = @_; if ($x) { return $o->items } return 7 }
}
my @a = O->new->f(1); my $s = O->new->f(1); my $t = O->new->f(0);
print scalar(@a), $s, $t, "\n";
P
    like producer_stderr(), qr/GAP: a sub whose exits merge a call of an unknown callee/,
        'a returned method call beside a returned scalar: refused by name';
}
# A call whose context the program states is a value like any other.
round_trips(<<'P', 'a scalar method call returned beside a scalar');
package O { sub new { bless {}, shift } sub n { return 4 } }
sub f { my ($o, $x) = @_; if ($x) { my $v = $o->n; return $v } return 7 }
print f(O->new, 1), f(O->new, 0), "\n";
P

# The call the only exit: the caller's context reaches the call.
round_trips(<<'P', 'a returned call alone');
sub g { return (1, 2, 3) }
sub f { return g() }
my @a = f(1); my $s = f(1);
print scalar(@a), $s, "\n";
P

# A METHOD CALL RETURNED AS THE LAST STATEMENT was bound to a scalar first --
# `my $eff3 = $self->walk_all(...); return $eff3` -- because the callee's
# return was not stamped a list. It runs in the caller's context, which a
# temporary cannot carry: a list caller got a count. chalk's
# Context::leaves, whose callers then called ->extract on `3`.
round_trips(<<'P', 'a method call returned last, its list unstamped');
use v5.42; use experimental 'class';
class C {
    field $kids :param = [];
    method children { $kids }
    method walk_all ($cb) {
        my @results; my @stack = ($self);
        while (@stack) { my $node = pop @stack; push @results, $cb->($node); push @stack, $node->children()->@*; }
        return @results;
    }
    method leaves { return $self->walk_all(sub ($n) { return $n }) }
}
my $c = C->new(kids => [C->new, C->new]);
my @l = $c->leaves; my $n = $c->leaves;
print scalar(@l), " $n\n";
P

done_testing;
