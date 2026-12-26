# ABOUTME: `?:` with a `next` or `last` in an arm, its value taken: the other arm's value, on the way that stays. An if in
# ABOUTME: a `while (1)` whose arm ends in a next joins inside the loop, not at the other arm's start on the next pass.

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

round_trips(<<'EOP', q{a `// next` in an arm});
use v5.42; sub d ($a, $k) { return undef if $k == 3; int($a / $k) } for my $k (1 .. 5) { my $t = $k > 4 ? 0 : (d(10, $k) // next) + 1; print "$k:$t\n" } print "end\n";
EOP

round_trips(<<'EOP', q{one nested in a call's argument});
use v5.42; sub d ($a, $k) { return undef if $k == 3; int($a / $k) } sub f (@k) { my $m; for my $k (@k) { my $t = $k > 4 ? 0 : d(d(20, $k) // next, 2) // next; $m = $t if !defined $m || $t < $m; print "$k:$t\n" } return $m } print f(1, 2, 3, 4), " ", f(3) // "none", " ", f(1, 5), "\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; sub f ($s) { my $r = ''; my $first = 1; while (1) { my $arrow = $s =~ /\G->(?=[\[{])/gc; last unless $s =~ /\G([\[{])/gc; my $open = $1; my $style = $open eq '[' ? 'array' : 'hash'; $r .= ($style eq 'array' ? '@' : '%') . "x" if $first && !$arrow; $first = 0; $s =~ /\G\w+[\]}]/gc; $r .= $style } return $r } print f("[1]{a}"), "|", f("->[1]"), "|", f("x"), "\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a value set before a guarded last: built};

round_trips(<<'EOP', q{the arm is the next});
use v5.42; for my $i (1 .. 4) { my $x = $i == 2 ? next : $i * 2; print "$x\n" } print "end\n";
EOP

round_trips(<<'EOP', q{the arm is a last});
use v5.42; for my $i (1 .. 4) { my $x = $i == 3 ? last : $i * 2; print "$x\n" } print "end\n";
EOP

round_trips(<<'EOP', q{an op= of it});
use v5.42; sub g ($i) { $i } my $s = 0; for my $i (1 .. 4) { $s += $i < 3 ? g($i) : $i == 3 ? next : 100; print "$s\n" } print "end $s\n";
EOP

round_trips(<<'EOP', q{pushed});
use v5.42; my @r; for my $i (1 .. 4) { push @r, $i == 2 ? next : ($i, 7); } print "@r\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; sub f ($s) { my @r; my $i = 0; my @c = split //, $s; while (1) { my $c = $c[$i] // die "end\n"; last if $c eq ']'; my $lo; if ($c eq '\\') { $i++; my $e = $c[$i] // die "bare\n"; if ($e =~ /\A[dws]\z/) { push @r, "S$e"; $i++; next } die "no $e\n" if $e =~ /\A[DW]\z/; $lo = ord $e } else { $lo = ord $c; $i++ } push @r, $lo } return "@r" } print f('a\\db]'), "\n"; print eval { f('a\\D]') } // $@; print eval { f('ab') } // $@;
EOP
unlike producer_stderr(), qr{GAP:}, q{an elsif ending in a next, in while (1): built};

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
use v5.42; sub f ($s) { my @r; my $i = 0; my @c = split //, $s; while (1) { my $c = $c[$i] // die "end\n"; last if $c eq ']'; my $lo = ord $c; $i++; if (($c[$i] // '') eq '-' && ($c[$i + 1] // ']') ne ']') { $i++; my $h = $c[$i]; my $hi; if ($h eq '\\') { $i++; die "short\n" if ($c[$i] // '') =~ /\A[dw]\z/; $hi = ord $c[$i]; $i++ } else { $hi = ord $h; $i++ } die "range\n" if $lo > $hi; push @r, "$lo-$hi"; next } push @r, $lo } return "@r" } print f('a-cx]'), "\n", f('a-\\z]'), "\n"; print eval { f('c-a]') } // $@; print eval { f('a-\\d]') } // $@;
EOP
unlike producer_stderr(), qr{GAP:}, q{a nested if ending in a die, in while (1): built};

done_testing;
