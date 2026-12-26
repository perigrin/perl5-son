# ABOUTME: A read used in one arm or one pass, after a store there, keeps the value it read: the
# ABOUTME: emission takes it at the top of the arm, not again after the store.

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

round_trips(q{my %h; for my $w (qw(a b)) { my $n = keys %h; $h{$w} = 1; print "$n\n" }},
    'a count of keys in a loop, before a store');
round_trips(q{my @a = (0, 5); my $c = shift // 1; my $x; if ($c) { my $i = $a[0]; $a[$i] = 1; $x = $a[$i] } else { $x = 8 } print "$x @a\n";},
    'an index read in an arm that stores to it');
round_trips(q{my @a = (1, 2, 3); my $c = shift // 1; my $y = $a[1]; $a[1] = 9; if ($c) { $a[1] = $y + 1; print "$y @a\n" }},
    'a read with a store between it and the arm');
round_trips(q{my @a = (1, 2, 3); my $c = shift // 1; $a[2] = 4 if $c; my $y = $a[2]; $a[2] = 9; if ($c) { $a[1] = $y + 1; print "$y @a\n" }},
    'a read at a join, a store between it and the arm');
round_trips(q{my %h; for my $w (qw(a b c)) { my $k = join ",", sort keys %h; if ($w ne 'b') { $h{$w} = 1; print "$k;" } else { print "[$k]" } } print "\n";},
    'the keys themselves');
round_trips(q{my @a = (1, 2); for my $c (0, 1) { my $n = @a; if ($c) { push @a, 9; push @a, 8; print "$n " . @a . "\n" } else { print "none $n\n" } }},
    'a count in one arm of a pass');
round_trips(q{my %h = (k => 1, b => 2); my $n = keys %h; $h{z} = 1; print "$n\n";},
    'a scalar count of keys, two of them');
round_trips(q{my @a = (1, 2, 3); my $s = 0; for (@a) { $_ *= 2; $s += $_ } print "$s @a\n";},
    'a foreach alias still sees its own store');

done_testing;
