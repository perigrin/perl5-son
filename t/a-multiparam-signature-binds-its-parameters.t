# ABOUTME: perl 5.44 compiles a signature to multiparam + paramtest/paramstore; each
# ABOUTME: parameter binds as argcheck/argelem's did, and named parameters are refused by name.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub write_src ($src) {
    my $f = "$dir/s." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return $f;
}
sub run_perl ($src) {
    my $f = write_src($src);
    my $out = qx(/usr/bin/timeout 10 $^X $f 2>&1); unlink $f; return $out;
}
sub produce ($src) {
    my $f = write_src($src);
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f;
    open my $fh, '<', "$dir/err" or die $!;
    my $err = do { local $/; <$fh> } =~ s/^\S+ syntax OK\n//mr;
    return ( scalar( eval { Sereal::Decoder->new->decode($j) } ), $err);
}
sub round_trips ($src, $name) {
    my ($data, $err) = produce($src);
    is $err, '', "$name: the producer says nothing";
    my $d = SoN::Deparse->new;
    my $out = $data ? $d->render($data) : undef;
    defined $out or return fail "$name: renders" . ($d->gap ? ": " . $d->gap : '');
    is run_perl($out), run_perl($src), $name or diag $out;
}

# THE INVOCANT IS IN multiparam on 5.44 (`multiparam(2..3 $self,$v,$u)`, then
# methstart/SELF_IN_PAD); argcheck counted only the declared parameters. The
# record is the declared ones, numbered from 0, as before.
my ($data) = produce(<<'SRC');
use v5.42; use experimental 'class';
class P { field $q = 4; method m ($v, $u = $q, @rest) { "$v $u @rest" } }
print P->new->m(1), "\n";
SRC
is $data->{classes}{P}{method_signatures}{m}, {
    kind => 'declared', mandatory => 2, optional => 1, slurpy => '@',
    invocant => 1,
    params => [ { index => 0, name => '$v', sigil => '$' },
                { index => 1, name => '$u', sigil => '$' },
                { index => 2, name => '@rest', sigil => '@' } ],
}, 'a method signature leaves the invocant out and numbers from 0';

round_trips(<<'SRC', 'a method default reads a field');
use v5.42; use experimental 'class';
class P { field $q = 4; method m ($v, $u = $q) { "$v $u" } }
print P->new->m(1), "|", P->new->m(1, 2), "\n";
SRC

# A PLACEHOLDER WITH A DEFAULT gets an unnamed pad slot on 5.44, and its
# default still runs when the argument is absent.
round_trips(<<'SRC', 'a placeholder default runs');
use v5.42;
my $n = 0;
sub g { $n++; 1 }
sub h ($a, $ = g()) { $a }
print h(1), h(2, 3), " $n\n";
SRC

round_trips(<<'SRC', 'a default reads the parameter before it');
use v5.42;
sub f ($a, $b = $a * 2, $c //= $b + 1) { "$a $b $c" }
print f(1), "|", f(1, 5), "|", f(1, 5, undef), "|", f(1, 5, 0), "\n";
SRC

# NAMED PARAMETERS (5.44, experimental) ride in multiparam's aux, which B's
# aux_list does not return: refused by name, never bound as nothing.
my (undef, $err) = produce(<<'SRC');
use v5.44; no warnings;
sub n ($p, :$alpha, :$beta = 3) { "$p $alpha $beta" }
print n(1, alpha => 2), "\n";
SRC
like $err, qr/GAP: a named signature parameter/, 'a named parameter is refused by name'
    if $] >= 5.044;

done_testing;
