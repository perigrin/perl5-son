# ABOUTME: The value of `$h{k} //= V` tested by an if, an unless, a ?: or a short-circuit is read before the arm runs:
# ABOUTME: the arm may write the element. One read beside a later write is still refused by name.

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

round_trips(<<'EOP', q{an if whose arm calls});
my %h; sub out { print "out @_;"; $h{a} = 0 } sub k { my ($n) = @_; out("x") if $h{a} //= $n; print "k$h{a};" } k(0); k(1); $h{a} = undef; k(3); print "\n";
EOP
round_trips(<<'EOP', q{the test of a ?:});
my %h; my $c = 0; sub m1 { $h{a}++; "m$h{a}" } my $s = ($h{a} //= 1) ? m1() : "no"; print "$s $h{a}\n"; my $t = ($h{b} ||= 0) ? m1() : "no$h{b}"; print "$t\n";
EOP
round_trips(<<'EOP', q{a short-circuit handing it on});
my %h; sub st { $h{a} = 9; "s" } my $v = ($h{a} //= 0) || st(); print "$v $h{a}\n"; my $w = ($h{b} //= 4) && st(); print "$w $h{b}\n";
EOP
round_trips(<<'EOP', q{in a loop});
my %h; my @o; for my $i (0 .. 3) { push @o, $i if $h{ $i % 2 } //= $i; $h{ $i % 2 }++ if $i == 1 } print "@o $h{0} $h{1}\n";
EOP
round_trips(<<'EOP', q{an unless});
my %h; sub st4 { $h{a} = 0 } unless ($h{a} //= 0) { st4(); print "u$h{a}" } print "\n";
EOP
graph_of(<<'EOP');
my %h; sub st2 { $h{a} = 9; 1 } my $v = (($h{a} //= 1) || 5) + st2(); print "$v\n";
EOP
like producer_stderr(), qr/GAP: `\/\//, q{` into an element whose value is read across another write=handed on past a short-circuit, beside a write};

done_testing;
