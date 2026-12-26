# ABOUTME: A ternary arm that localizes an element (`$c ? do { local $h{k} = 1; f() } : f()`) yields its value,
# ABOUTME: and puts the element back where the arm ends; so does one that is the last statement of a sub.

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

round_trips(<<'EOP', q{each way});
my %h = (w => 5); sub f { "f$h{w}" } my $c = 1; my $v = $c ? do { local $h{w} = 1; f() } : f(); print "$v $h{w}\n"; $c = 0; $v = $c ? do { local $h{w} = 1; f() } : f(); print "$v $h{w}\n";
EOP
round_trips(<<'EOP', q{returned, a key that was not there and one that was});
sub f1 { "f$_[0]{w}" . (exists $_[0]{z} ? "z" : "") } sub g { my ($b, $c) = @_; return $c ? do { local $b->{fn}{z} = 1; f1($b->{fn}) } : $c eq '' ? do { local $b->{fn}{w} = 2; f1($b->{fn}) } : f1($b->{fn}) } my $b = { fn => { w => 5 } }; print g($b, 1), g($b, ''), g($b, 0), f1($b->{fn}), "\n";
EOP
round_trips(<<'EOP', q{an array's element, in a map});
my @a = (1, 2); sub f3 { "f@a" } sub g3 { my ($c) = @_; my $s = join "|", map { $c ? do { local $a[0] = $_; f3() } : f3() } 7, 8; $s } print g3(1), g3(0), "@a\n";
EOP
round_trips(<<'EOP', q{a list arm});
my %h = (w => 5); sub f4 { $h{w} } sub g4 { my ($c) = @_; my @l = (1, $c ? do { local $h{w} = 1; (f4(), f4()) } : f4(), $h{w}); "@l" } print g4(1), ";", g4(0), "\n";
EOP
round_trips(<<'EOP', q{the element itself is the value});
my %h = (w => 5); sub g5 { my ($c) = @_; my $x = $c ? do { local $h{w} = 1; $h{w} } : $h{w}; "$x$h{w}" } print g5(1), ";", g5(0), "\n";
EOP
round_trips(<<'EOP', q{nested});
my %h = (w => 5); sub f6 { $h{w} } sub g6 { my ($c, $d) = @_; $c ? do { local $h{w} = 1; $d ? do { local $h{w} = 2; f6() } : f6() } : 0 } print g6(1, 1), g6(1, 0), g6(0, 1), $h{w}, "\n";
EOP
round_trips(<<'EOP', q{an if that ends a sub});
my %h = (w => 5); sub f9 { $h{w}++; $h{w} } sub g9 { my ($c) = @_; if ($c) { local $h{w} = 1; f9() } } my @l = (g9(1), g9(0)); print scalar(@l), "$l[0]$h{w}\n";
EOP
round_trips(<<'EOP', q{the keys while it is there});
my %h = (w => 5); sub g10 { my ($c) = @_; my $x = $c ? do { local $h{n} = 1; join ",", sort keys %h } : 0; $x . join ",", sort keys %h } print g10(1), ";", g10(0), "\n";
EOP

done_testing;
