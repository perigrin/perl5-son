# ABOUTME: A foreach over a slice makes each element it names, whether its body stores one or not; an array beside
# ABOUTME: other items, or what a sub returned beside them, is walked as the scalars perl pushed.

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
    unlike $err, qr{GAP:}, "$name: built";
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

round_trips(<<'EOP', q{a hash slice only read});
my %h = (a => 1); for (@h{qw(a z)}) { my $q = $_ } print join(",", sort keys %h), "\n";
EOP

round_trips(<<'EOP', q{an array slice past its end});
my @a = (1); for (@a[0, 3]) { my $q = $_ } print scalar(@a), "\n";
EOP

round_trips(<<'EOP', q{an array beside another item, stored by name});
my %x = (k => 1); my @a = (7, 8); for my $e (values(%x), @a) { $a[1] = 5; print $e // "u", "\n" }
EOP

round_trips(<<'EOP', q{what a sub returned beside another item, whose references are kept});
use v5.42; sub root { \$_[0] } sub f { (1, 2, 3) } my @r; for my $s (f(), 4) { my $b = root($s); push @r, $$b * 2 } print "@r\n";
EOP

round_trips(<<'EOP', q{the same slice walked in both arms of an if});
my @r; for my $c (1, 0) { my %h = (a => 1); if ($c) { push @r, $_ // "u" for @h{qw(a z)} } else { push @r, "e", $_ // "u" for @h{qw(a z)} } push @r, scalar keys %h } print "@r\n";
EOP

round_trips(<<'EOP', q{a hash slice stored through while a call stores the hash});
my %h = (a => 1, b => 2); sub w { $h{b} = 5 } for my $x (@h{qw(a b)}) { w(); $x .= "f" } print "$h{a} $h{b}\n";
EOP

done_testing;
