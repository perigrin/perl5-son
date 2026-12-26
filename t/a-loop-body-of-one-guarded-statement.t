# ABOUTME: A loop body that is one guarded statement (`for (...) { return 1 if C }`), whose nextstate
# ABOUTME: perl drops, is a guard and not the loop test; a compound loop condition still is the test.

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

round_trips(<<'EOP', q{a compound condition with an effect});
sub f { my ($c,$m)=@_; my %b; my $n=0; for (; $c && !$b{$c}++; $c = $m->{$c}) { $n++ } $n } print f(1,{1=>2,2=>3,3=>1}), f(1,{1=>2}), f(0,{}), "\n";

EOP
round_trips(<<'EOP', q{a guarded return});
sub f { my ($p,$k)=@_; for (my $q=$p; $q; $q=$q->{o}) { return 1 if $q->{m}{$k} } return 0 } print f({m=>{a=>1},o=>{m=>{b=>1}}},"b"), f({m=>{}},"b"), f(undef,"b"), "\n";

EOP
round_trips(<<'EOP', q{a guarded call under a compound condition});
sub o { die "@_\n" } sub f { my ($x,$z)=@_; for (my $y=$x; $y && $y != $z; $y=$y->{o}) { o("jump") if $y->{r} } "ok" } my $e={}; my $d={o=>$e}; my $g={o=>$d,r=>1}; print f($d,$e), "|", (eval { f($g,$e) } // $@), "|", f($e,$e), "\n";

EOP
round_trips(<<'EOP', q{a guarded return in an elsif});
sub f { my @c = split //, shift; my ($k,$d)=(0,1); while ($k < @c) { my $c=$c[$k]; if ($c eq '{') { $d++ } elsif ($c eq '}' && !--$d) { return $k+2 } $k++ } return -1 } print join(" ", f("a{b}c}d"), f("}"), f("{{")), "\n";

EOP
round_trips(<<'EOP', q{a guarded step in a loop in an arm});
sub f { my @c = split //, shift; my $k=0; my $n=0; while ($k < @c) { my $q=$c[$k]; if ($q eq '"') { for ($k++; $k < @c && $c[$k] ne $q; $k++) { $k++ if $c[$k] eq '\\' } $n++ } $k++ } "$k$n" } print join(" ", f('a"b\\"c"d'), f('""'), f('x')), "\n";

EOP
round_trips(<<'EOP', q{a push in the condition});
my @l; my $i=0; while ($i++ < 5 && push @l, $i) { last if $i == 3 } print "@l $i\n";

EOP
round_trips(<<'EOP', q{a compound while});
my ($i,$j,$n)=(0,0,0); while ($i<3 && $j<5) { $n++; $i++; $j+=3 } print "$i $j $n\n";

EOP
round_trips(<<'EOP', q{a compound postfix while});
my ($i,$j)=(0,0); $i++, $j+=3 while $i<3 && $j<5; print "$i $j\n";

EOP
round_trips(<<'EOP', q{foreach guards});
my $n=0; for my $x (1..5) { $n += $x if $x & 1 } $_ > 2 and $n++ for 1..4; print "$n\n";

EOP
round_trips(<<'EOP', q{a last alone});
my $i=0; my $n=0; while (1) { last if $i++ > 4; } while ($i--) { $n+=$i if $i % 2 } print "$i $n\n";

EOP
round_trips(<<'EOP', q{an or guard with a continue});
my @s; my $i=0; while ($i < 4) { $i & 1 or push @s, $i; } continue { $i++ } print "@s\n";

EOP
round_trips(<<'EOP', q{next in an unless});
my $s=''; for (my $i=0; $i<6; $i++) { unless ($i % 2) { next if $i == 2; $s .= $i } } print "$s\n";

EOP
round_trips(<<'EOP', q{last in an if});
my $s=''; for (my $i=0; $i<6; $i++) { if ($i > 1) { last if $i == 4; $s .= $i } } print "$s\n";

EOP

done_testing;
