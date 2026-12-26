# ABOUTME: A loop inside a loop whose body localizes puts the old value back at the end of each inner pass,
# ABOUTME: on a next and a last too. A bare block that localizes inside a loop is still refused by name.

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

round_trips(<<'EOP', q{a key that was not there});
my %h; for my $o (1, 2) { for my $k (qw(a b)) { local $h{z} = $k; print "$h{z}$o;" } print exists $h{z} ? "y" : "n" } print "\n";
EOP
round_trips(<<'EOP', q{a next});
my %h = (z => 0); for my $o (1, 2) { $h{z} += $o; for my $k (qw(a b)) { local $h{z} = $k; next if $k eq 'a'; print "$h{z}$o;" } print $h{z} } print "\n";
EOP
round_trips(<<'EOP', q{a last, inside a while});
my %h = (z => 0); my $i = 0; while ($i < 2) { $i++; for my $k (1, 2) { local $h{z} = $k; last if $k == 2; print $h{z} } print $h{z}, ";" } print "\n";
EOP
round_trips(<<'EOP', q{a package scalar});
our $g = 1; for my $o (1, 2) { for my $k (qw(a b)) { local $g = $k; print "$g$o;" } $g += $o; print $g } print "\n";
EOP
round_trips(<<'EOP', q{added to after the inner loop});
our $g = 1; my $s = 0; for my $i (1, 2) { for my $j (1, 2) { local $g = $j; $s += $g } $g += $i; $s += $g } print "$s $g\n";
EOP
round_trips(<<'EOP', q{read by a sub});
our $g = 1; my $s = 0; sub rd { $g } for my $i (1, 2) { for my $j (1, 2) { local $g = $j * 10; $s += rd() } $g += $i; $s += rd() } print "$s $g\n";
EOP
round_trips(<<'EOP', q{a package array});
our @g = (1); my $s = ''; for my $i (1, 2) { for my $j (1, 2) { local @g = ($j, $j); $s .= "@g|" } push @g, $i; $s .= "@g;" } print "$s\n";
EOP
round_trips(<<'EOP', q{stored before the local});
our $g = 5; for my $i (1, 2) { for my $j (1, 2) { $g++; local $g = $j; $g += 10; print "$g," } print "$g;" } print "\n";
EOP
round_trips(<<'EOP', q{from its own old value, with a last});
our $g = 5; for my $i (1, 2) { for my $j (1, 2) { local $g = $g + $j; last if $g > 6; print "$g," } $g += $i; print "$g;" } print "\n";
EOP
graph_of(<<'EOP');
my %h = (z => 0); for my $o (1, 2) { $h{z} += $o; { local $h{z} = 'k'; print "$h{z}$o;" } print $h{z} } print "\n";
EOP
like producer_stderr(), qr/GAP: a `local` inside a block or loop nested in a loop body/, q{a bare block that localizes};

done_testing;
