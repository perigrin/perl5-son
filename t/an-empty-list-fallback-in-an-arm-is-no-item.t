# ABOUTME: An empty-list fallback inside an if, a ?: or a short-circuit arm -- `( $x // () )`, `( $x || () )`,
# ABOUTME: `( $x && () )` -- is no item at all, as it is outside one.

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

round_trips(<<'EOP', q{in an argument list});
sub t { my ($b, $c) = @_; if ($b->{t}) { return join ",", 1, ( $b->{v} // () ); } "n" } print t({t=>1}), t({t=>1,v=>2}), t({}), "\n";
EOP
round_trips(<<'EOP', q{in a my list});
sub t { my ($b) = @_; if ($b->{t}) { my @x = (1, ( $b->{v} // () )); print "@x;" } } t({t=>1}); t({t=>1,v=>2}); t({}); print "\n";
EOP
round_trips(<<'EOP', q{in an anonymous array, all three});
sub t { my ($b) = @_; my $r = $b->{n} ? [ 1, ( $b->{v} || () ), ( $b->{w} && () ), 5 ] : [0]; print "@$r;" } t({n=>1}); t({n=>1,v=>2,w=>1}); t({}); t({n=>1,w=>0}); print "\n";
EOP
round_trips(<<'EOP', q{in a grep inside a grep});
sub t { my ($c, @l) = @_; $c ||= grep { $_->{o} eq 'R' && grep { ref($_) && ( $_->{s} // '' ) eq '$' } ( $_->{i}->@*, $_->{l} // () ) } @l; $c } print t(0, {o=>'R',i=>[{s=>'$'}]}), t(0, {o=>'R',i=>[],l=>{s=>'$'}}), t(0, {o=>'R',i=>[{}]}), t(3), "\n";
EOP

done_testing;
