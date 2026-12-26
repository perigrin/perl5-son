# ABOUTME: (my $t = $s) =~ tr/// transliterates $t, also where $s lives in memory (an
# ABOUTME: earlier tr on it, \$s): $s is left alone and $t is the new string (audit 9, S2).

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

round_trips(<<'P', 'after a counting tr on the source');
my $s = $ENV{CHALK_NO_SUCH} // "hello"; my $c = ($s =~ tr/l//); (my $t = $s) =~ tr/a-z/A-Z/; print "$c $s $t\n";
P
round_trips(<<'P', 'its count, after a counting tr');
my $s = $ENV{CHALK_NO_SUCH} // "hello"; my $c = ($s =~ tr/l//); my $n = ((my $t = $s) =~ tr/a-z/A-Z/); print "$n $s $t\n";
P
round_trips(<<'P', 'a source whose reference was taken');
my $s = $ENV{CHALK_NO_SUCH} // "hello"; my $r = \$s; (my $t = $s) =~ tr/a-z/A-Z/; print "$s $t $$r\n";
P
round_trips(<<'P', 'a source a tr wrote');
my $s = $ENV{CHALK_NO_SUCH} // "hello"; $s =~ tr/l/L/; (my $t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";
P
round_trips(<<'P', 'a declared copy assigned in the parentheses');
my $s = $ENV{CHALK_NO_SUCH} // "hello"; my $c = ($s =~ tr/l//); my $t; ($t = $s) =~ tr/a-z/A-Z/; print "$s $t\n";
P
round_trips(<<'P', 'a copy whose reference is taken too');
my $s = $ENV{CHALK_NO_SUCH} // "hello"; my $c = ($s =~ tr/l//); (my $t = $s) =~ tr/a-z/A-Z/; my $q = \$t; print "$s $t $$q\n";
P

done_testing;
