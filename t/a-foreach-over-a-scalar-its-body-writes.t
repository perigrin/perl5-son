# ABOUTME: A foreach item that is a scalar variable is the variable: a store in the body shows through the iterator,
# ABOUTME: and one through the iterator shows in the variable. A parameter stored under a loop or an if is the parameter.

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

round_trips(<<'EOP', q{a store in the body});
my $x=5; for my $y ($x) { $x=1; print "$y\n" }
EOP
round_trips(<<'EOP', q{an increment});
my $x=1; my $t=""; for my $y ($x) { $t.=$y; $x++; $t.=$y } print "$t\n";
EOP
round_trips(<<'EOP', q{one of two variables});
my ($p,$q)=(1,2); for my $y ($p) { $q=$y; $p=5; $q.=$y } print "$q\n";
EOP
round_trips(<<'EOP', q{a package scalar and a call});
our $x=5; sub s1 { $x=1 } for my $y ($x) { s1(); print "$y\n" }
EOP
round_trips(<<'EOP', q{through a reference});
my $x=5; my $r=\$x; for my $y ($x) { $$r=1; print "$y\n" }
EOP
round_trips(<<'EOP', q{the topic});
my $x=5; for ($x) { $x=7; print "$_\n" }
EOP
round_trips(<<'EOP', q{the topic multiplied});
my ($x, $y) = (1, 2); for ($x, $y) { $_ *= 10 } print "$x $y\n";
EOP
round_trips(<<'EOP', q{an array between the variables});
my ($x, $y) = (1, 2); my @a = (3, 4); for my $v ($x, @a, $y) { $v =~ s/$/!/ } print "$x $y @a\n";
EOP
round_trips(<<'EOP', q{a package scalar stored by name});
our $g = 1; my $t = ''; for my $v ($g, 2) { $t .= $v; $g = 7; $t .= $v } print "$t\n";
EOP
round_trips(<<'EOP', q{a sub that stores it});
my $x = 1; my $t = ''; sub inc { $x++ } for my $v ($x) { $t .= $v; inc(); $t .= $v } print "$t\n";
EOP
round_trips(<<'EOP', q{a store under an if});
my $x = 1; my $t = ''; for my $v ($x) { if ($t eq '') { $t .= $v; $x = 5 } $t .= $v } print "$t\n";
EOP
round_trips(<<'EOP', q{a parameter});
use v5.42; sub g ($o, @a) { for my $y ($o, @a) { $o = 1; print $y } print "$o\n" } g(5, 6);
EOP
round_trips(<<'EOP', q{a captured variable});
my $x = 5; my $c = sub { $x = 3 }; for my $y ($x, 7) { $c->(); print $y } print "$x\n";
EOP
round_trips(<<'EOP', q{a sub that stores the variable, under the topic});
my $x = 5; sub setx { $x++ } for ($x, 7) { setx(); print $_ } print "$x\n";
EOP
round_trips(<<'EOP', q{a method called on each});
use v5.42; use experimental 'class'; class B1 { field @l; method emit (%a) { push @l, $a{inputs}->[0]; scalar @l } method l { "@l" } } sub impl ($b, $o, @args) { for ($o, @args) { $b->emit(op => 'A', inputs => [$_]) } $b->l } print impl(B1->new, 1, 2, 3), "\n";
EOP
round_trips(<<'EOP', q{a substitution of the topic});
my $x = 5; for ($x) { s/5/6/; print $_ } print "$x\n";
EOP
round_trips(<<'EOP', q{both variables stored});
my ($x, $y) = (1, 2); for my $v ($x, $y) { $y = 8; $x = 7; print $v } print "$x$y\n";
EOP
round_trips(<<'EOP', q{a localized topic among the items});
my $x = 5; { local $_ = 3; for my $y ($x, $_) { $_ = 4; print $y } } print "$x\n";
EOP
round_trips(<<'EOP', q{a parameter stored in a loop});
use v5.42; sub g ($o) { my $r = \$o; for my $i (1, 2) { $o = $i } print "$o $$r\n" } g(5);
EOP
round_trips(<<'EOP', q{an inner my of its name});
use v5.42; sub g ($o) { my $r = \$o; for my $i (1, 2) { my $o = $i; my $q = \$o; $$q++; print $o } print "$o $$r\n" } g(5);
EOP
round_trips(<<'EOP', q{a parameter stored under an if});
use v5.42; sub g ($o, $c) { my $r = \$o; if ($c) { $o = 7 } print "$o $$r\n" } g(5, 1); g(5, 0);
EOP
round_trips(<<'EOP', q{an inner my under an if});
use v5.42; sub g ($o, $c) { my $r = \$o; if ($c) { my $o = 7; my $q = \$o; $$q++; print $o } print "$o $$r\n" } g(5, 1); g(5, 0);
EOP

done_testing;
