# ABOUTME: A ternary whose arm is a list of several items may match, read a class field's element, or
# ABOUTME: store: each item is a value read where the arm reads it. A capture then re-matched refuses.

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

round_trips(<<'EOP', q{an element stored, then read twice});
my @l=(1); for my $c (1,0) { my ($p,$q) = $c ? do { $l[0] = $l[0] + 5; ($l[0], $l[0]) } : (1,2); print "$p $q @l\n" }

EOP
round_trips(<<'EOP', q{the capture of the condition});
my %h=('a::b'=>1,c=>2,'d::e'=>3); my %p = map { /\A(.*)::[^:]+\z/ ? ( $1 => 1 ) : () } keys %h; print join(",", sort keys %p), "\n";

EOP
round_trips(<<'EOP', q{a match before a store to its subject});
my $s="k=v"; my $c=shift//1; my @x = $c ? (scalar($s =~ /k/), 2) : (3); $s="q"; print "@x|$s\n";

EOP
round_trips(<<'EOP', q{an element passed to a call});
sub v { $_[0] * 2 } my @a=(1,2,3); for my $n (2,3) { my @b=@a[0..$n-1]; my ($l,$h) = @b > 2 ? (v($b[2]), 1) : (v(0), 0); print "$l $h\n" }

EOP
round_trips(<<'EOP', q{an element a callee writes});
sub inc { $_[0]++; $_[0] } my @a=(1,2,3); for my $c (1,0) { my ($l,$h) = $c ? (inc($a[2]), $a[2]) : (inc($a[0]), 0); print "$l $h @a\n" }

EOP
round_trips(<<'EOP', q{a list handed to a map});
my %sub=(x=>1,y=>1); sub f { my %o=@_; my %w = map { ( $_ => 1 ) } $o{roots} ? $o{roots}->@* : ( keys %sub, 'new' ); join ",", sort keys %w } print f(), " ", f(roots=>[1,2]), "\n";

EOP
round_trips(<<'EOP', q{a class field's items});
use v5.42; use experimental 'class'; class R { field @e = (['a',1],[undef,2],['b',3]); method m { my %by = map { defined $_->[0] ? ( $_->[0] => $_ ) : () } @e; @e = (); return join ",", map { "$_$by{$_}[1]" } sort keys %by } } print R->new->m, "\n";

EOP
round_trips(<<'EOP', q{a store as an item});
my @a = (0); for my $c (1,0) { my @r = ($c ? (($a[0]=1), 2) : 3); print "@r @a\n" }

EOP
graph_of(<<'EOP');
my $s="k=v"; my @x = $s =~ /=/ ? ($s =~ /\A(\w)/ ? $1 : 'n', $s =~ /v/ ? 1 : 0) : (0); $s = "zz"; print "@x\n";

EOP
like producer_stderr(), qr/GAP: a capture handed on in a multi-element ternary arm/, q{a capture, then another match: refused};

done_testing;
