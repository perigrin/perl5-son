# ABOUTME: A read through an element makes the element when it is not there (autovivification),
# ABOUTME: as perl does: `my $x = $h{a}{b}` leaves $h{a} a hash (audit 2026-11-22, W9).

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


round_trips(q{my %h; my $x = $h{a}{b}; print scalar(keys %h), "\n";}, 'a hash element read through');
round_trips(q{my @a; my $x = $a[1]{k}; print scalar(@a), "\n";}, 'an array element read through');
round_trips(q{my %h; print "y\n" if $h{a}{b}; print scalar(keys %h), "\n";}, 'read as a condition');
round_trips(q{sub cfg { my $c = shift; return $c->{opt}{verbose} ? 1 : 0 } my %c; cfg(\%c); print join(",", keys %c), "\n";}, 'through a reference, in a sub');
# (the array is no longer the items it was written with: a later copy of it took those)
round_trips(q{my @a = (1); my $v = $a[2]{k}; my @c = (@a, 'z'); print scalar(@c), "\n";}, 'an array copied after it');
round_trips(q{my @a = (1); my $v = $a[2][0]; my ($p, $q, $r) = (@a, 'z'); print defined $q ? 1 : 0, ref $r, "\n";}, 'an array assigned to a list after it');
round_trips(q{my @a = (1); my @x = @{ $a[2] }{'k', 'j'}; print scalar(my @c = (@a, 'z')), "\n";}, 'a slice through one');
round_trips(q{my @a = (1); for my $x ( $a[2]{k} ) { } print scalar(my @c = (@a, 'z')), "\n";}, 'a foreach over one');
round_trips(q{my %h; my $v = $h{a}{b}{c}; print join(",", sort keys %h), ":", join(",", keys %{$h{a}}), "\n";}, 'three levels');
round_trips(q{my %h = (a => {b => 1}); my $x = $h{a}{b}; print "$x ", scalar(keys %h), "\n";}, 'one that is there');

# (tied, lock and pos fetch theirs as an lvalue)
round_trips(q{my @a = (1); my $t = tied $a[1]; print scalar(my @c = (@a, 'z')), "\n";}, 'tied of one');
round_trips(q{my @a = (1); lock $a[1]; print scalar(my @c = (@a, 'z')), "\n";}, 'lock of one');
round_trips(q{my %h; my $p = pos $h{x}; print scalar(keys %h), "\n";}, 'pos of one');

done_testing;
