# ABOUTME: An in-place op (op=, ++/--, 4-arg and lvalue substr) on ($x = $y) or (my $x = $y)
# ABOUTME: writes $x, also where $y lives in memory (\$y, a counting tr, our $Y) (audit 10, T1).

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
round_trips(<<'P', 'kb156');
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; my $x; ($x = $y) += 5; print "$x $y\n";
P
round_trips(<<'P', 'kb173');
my $s = $ENV{CHALK_NO_SUCH} // 'Az'; my $r = \$s; (my $t = $s)++; print "$s $t\n";
P
round_trips(<<'P', 'kb222');
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; (my $x = $y) += 5; print "$x $y\n";
P
round_trips(<<'P', 'kb223');
my $y = $ENV{CHALK_NO_SUCH} // 6; my $r = \$y; my ($p, $q, $s, $t) = (0) x 4; ($p = $y) -= 1; ($q = $y) *= 2; ($s = $y) **= 2; ($t = $y) <<= 1; print "$p $q $s $t $y\n";
P
round_trips(<<'P', 'kb225');
my $y = $ENV{CHALK_NO_SUCH} // 5; my $r = \$y; my $x; ++($x = $y); print "$x $y\n";
P
round_trips(<<'P', 'kb226');
my $y = $ENV{CHALK_NO_SUCH} // 5; my $r = \$y; my $x; my $o = ($x = $y)--; print "$o $x $y\n";
P
round_trips(<<'P', 'kb229');
our $Y = $ENV{CHALK_NO_SUCH} // 'Az'; (my $t = $Y)++; print "$t $Y\n";
P
round_trips(<<'P', 'kb234');
my $s = $ENV{CHALK_NO_SUCH} // 'hello'; my $r = \$s; substr(my $t = $s, 0, 1, 'J'); print "$s $t\n";
P
round_trips(<<'P', 'kb235');
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; my @o; for (1 .. 2) { (my $x = $y) += $_; push @o, $x } print "@o $y\n";
P
round_trips(<<'P', 'kb244');
my $s = $ENV{CHALK_NO_SUCH} // 'hello'; my $c = ($s =~ tr/l//); substr(my $t = $s, 1, 1) = 'E'; print "$s $t\n";
P
round_trips(<<'P', 'a copy whose reference is taken too, op=');
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; my $x; my $q = \$x; ($x = $y) += 5; print "$x $y $$q\n";
P
round_trips(<<'P', 'a copy whose reference is taken too, ++');
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; my $x; my $q = \$x; ($x = $y)++; print "$x $y $$q\n";
P
round_trips(<<'P', 'a copy whose reference is taken too, 4-arg substr');
my $s = $ENV{CHALK_NO_SUCH} // 'hello'; my $r = \$s; my $t; my $q = \$t; substr($t = $s, 0, 1, 'J'); print "$s $t $$q\n";
P

round_trips(<<'P', 'a copy of a package scalar, incremented after the assignment');
our $Y = $ENV{CHALK_NO_SUCH} // 'Az'; my $t = $Y; $t++; print "$t $Y\n";
P
round_trips(<<'P', 'a mutating substr of an op= target');
my $s = $ENV{CHALK_NO_SUCH} // 'hello'; my $r = \$s; my $t; substr($t .= $s, 0, 1, 'J'); print "$s $t\n";
P

sub refuses ($src, $name, $gap) {
    my $data = graph_of($src);
    like producer_stderr(), qr/GAP: \Q$gap\E/, "$name: refused by name";
}
refuses(<<'P', 'an increment of an assignment into a package scalar', 'an increment of an assignment into rv2sv');
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; our $X; ($X = $y)++; print "$X $y\n";
P
refuses(<<'P', 'an increment of an assignment into an element', 'an increment of an assignment into aelem');
my $y = $ENV{CHALK_NO_SUCH} // 2; my $r = \$y; my @a; ($a[0] = $y)++; print "$a[0] $y\n";
P
refuses(<<'P', 'a four-argument substr of an assignment into a package scalar', 'a mutating substr of an assignment into rv2sv');
my $s = $ENV{CHALK_NO_SUCH} // 'hello'; my $r = \$s; our $T; substr($T = $s, 0, 1, 'J'); print "$s $T\n";
P

done_testing;
