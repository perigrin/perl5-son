# ABOUTME: an s///g whose whole replacement is a capture (`s/\\(.)/$1/g`) reads each match's own; a comparison in a
# ABOUTME: s///ge replacement is no effect; and `substr(...) =~ s///r` stores nothing, whatever the substr is of.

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

round_trips(<<'EOP', q{a `my` subject});
use v5.42; sub f ($s) { $s =~ s/\\(['\\])/$1/g; $s } print f("a\\'b\\\\c"), "\n";
EOP

round_trips(<<'EOP', q{a copy of a capture as the subject});
use v5.42; sub f ($t) { my $i; if ($t =~ /'((?:[^'\\]|\\.)*)'/) { ($i = $1) =~ s/\\(['\\])/$1/g; $i = "<$i>" } $i } print f("x 'a\\'b\\\\c' y"), "\n";
EOP

round_trips(<<'EOP', q{an `eq` in an s///ge});
use v5.42; sub f ($n) { my $id = $n; $id =~ s/([^A-Za-z0-9])/ $1 eq '_' ? '__' : sprintf( '_%02X', ord $1 ) /ge; "\@g_$id" } print f('$a::b_c'), " ", f('$a_b::c'), " ", f("abc"), "\n";
EOP

round_trips(<<'EOP', q{s///gr of a substr through a reference});
use v5.42; sub f ($r, $i) { my $c = substr($$r, $i, pos($$r) - $i) =~ s/\A\s+|\s+\z//gr; "[$c]" } my $s = "ab   cd  ;x"; pos($s) = 9; print f(\$s, 2), $s, "\n";
EOP

round_trips(<<'EOP', q{s///r of a substr, of a variable and an element});
use v5.42; my $s = "hello world"; my $t = substr($s, 6) =~ s/o/0/r; print "$t $s\n"; my @a = ("foo bar"); my $u = substr($a[0], 0, 3) =~ s/o/0/gr; print "$u @a\n";
EOP

round_trips(<<'EOP', q{its count, and $_});
use v5.42; my $s = "abc"; my $n = $s =~ s/([ac])/$1/g; $s =~ s/b/$&/g; print "$n $s\n"; $_ = "x.y.z"; s/(\.)/$1/g; print "$_\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; my $s = "a1b22"; (my $t = $s) =~ s/(\d)/$1/g; $s =~ s/(\d)(\d)?/$2/g; { no warnings; print "$s $t\n"; }
EOP
unlike producer_stderr(), qr{GAP:}, q{a group that did not match: built};

done_testing;
