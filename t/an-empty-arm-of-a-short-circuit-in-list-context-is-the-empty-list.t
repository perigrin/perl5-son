# ABOUTME: An arm of //, || or && that is the empty list, in list context, gives no
# ABOUTME: element -- not one undef (audit 9, S1).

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

round_trips(<<'P', 'a // () in an anonymous array');
my $r = [$ENV{CHALK_NO_SUCH} // ()]; print scalar(@$r), "\n";
P
round_trips(<<'P', 'a // () among list items');
my $x = $ENV{CHALK_NO_SUCH}; my @a = ($x // ()); my @b = (1, $x // (), 2); print scalar(@a), scalar(@b), "\n";
P
round_trips(<<'P', 'a defined // () keeps its value');
my $x = $ENV{CHALK_NO_SUCH} // 4; my @b = (1, $x // (), 2); print "@b\n";
P
round_trips(<<'P', '|| () and && ()');
my $x = $ENV{CHALK_NO_SUCH} // 0; my @a = ($x || ()); my @b = ($x && ()); print scalar(@a), scalar(@b), "\n";
my $y = $ENV{CHALK_NO_SUCH} // 3; my @c = ($y || ()); my @d = ($y && ()); print "@c|", scalar(@d), "\n";
P
round_trips(<<'P', 'a // () in a join, as chalk\'s BitAnd writes it');
sub key { my $flavor = shift; return join('|', 'BitAnd', ( $flavor // () ), 'in') }
print key(undef), " ", key('num'), "\n";
P
round_trips(<<'P', 'a returned // () in the caller\'s context');
sub f { return $_[0] // () } my @r = f(undef); my @s = f(5); my $t = f(undef); print scalar(@r), scalar(@s), defined $t ? 1 : 0, "\n";
P

done_testing;
