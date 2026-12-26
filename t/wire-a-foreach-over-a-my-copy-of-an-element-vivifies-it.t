# ABOUTME: A foreach over `$ns->@*`, $ns a `my` copy of an element, makes $ns a new array
# ABOUTME: when it is undef there, as perl does (OPpDEREF_AV under OPf_MOD): `$ns = $ns // []`.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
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
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return fail "$name: translates";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) { my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s; fail "$name: renders"; diag $g; return }
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}


# FOUND SELF-HOSTING (chalk's WireCheck::_may_reach: `my $ns = $m->{nodes} // return 1`,
# then a foreach over `ref $ns eq 'HASH' ? values $ns->%* : $ns->@*`).
round_trips(q{sub walk { my ($m) = @_; my $ns = $m->{nodes}; my $c = ""; for my $n ($ns->@*) { $c .= $n } return $c } print walk({ nodes => ["a", "b"] }), "\n";}, 'an array there');
round_trips(q{sub walk { my ($m) = @_; my $ns = $m->{nodes}; my $c = 0; for my $n ($ns->@*) { $c++ } return $c . ref($ns) . exists $m->{nodes} } print walk({}), "\n";}, 'undef there: $ns a new array');
round_trips(q{sub walk { my ($m) = @_; my $ns = $m->{nodes} // return 9; my $c = 0; for my $n (ref $ns eq "HASH" ? values $ns->%* : $ns->@*) { $c++ } return $c } print walk({ nodes => { a => 1 } }), walk({ nodes => [1, 2] }), walk({}), "\n";}, 'in an arm of a ?:');

done_testing;
