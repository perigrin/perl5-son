# ABOUTME: `f($h{a})` where f does `local $h{a}`: its $_[0] stays the scalar saved, an AliasList of it, whether f is seen
# ABOUTME: or a code value.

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

round_trips(<<'EOP', q{a hash element, of the same and of other keys});
my %h = (a => 1, b => 2); sub f { local $h{a} = 5; $_[0] .= "x"; my $r = \$_[0]; return "$h{a} $$r" } print f($h{a}), " $h{a}\n"; print f($h{b}), " $h{b}\n"; print f($h{z}), " ", $h{z} // "u", "\n";
EOP

round_trips(<<'EOP', q{an array element});
my @a = (1, 2); sub f { local $a[0] = 5; my $s = "$a[0] $_[0]"; $_[0] = 7; "$s $a[0]" } print f($a[0]), " @a\n"; print f($a[1]), " @a\n";
EOP

round_trips(<<'EOP', q{through a reference});
my $r = { a => 1 }; sub f { local $r->{a}; $r->{a} = "in"; return $_[0] . $r->{a} } print f($r->{a}), " $r->{a}\n";
EOP

round_trips(<<'EOP', q{another hash's});
use v5.42; sub g ($r) { local $r->{k} = 9; $r->{k} } sub all ($x, @y) { return $x ? g($x) : "n" } sub f { my %g = (a => { k => 1 }, b => { k => 2 }); my $o = ""; for my $k (sort keys %g) { $o .= all($g{$k}) . $g{$k}{k} } my $w = \%g; $o . join ",", sort keys %$w } print f(), "\n";
EOP

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
my %h = (a => 1); sub g { 7 } my %f = (go => sub { local $h{a} = 5; return "$_[0]$h{a}" }); my $f = $f{go}; print $f->($h{a}), " $h{a}\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a code value's: built};

# (what the deparser spells of it is not perl's yet)
graph_of(<<'EOP');
my %h = (a => 1); my %f = (go => sub { local $h{a} = 5; return "$_[0]$h{a}" }); my $f = $f{go}; print $f->($h{a}, $f->(3)), " $h{a}\n";
EOP
unlike producer_stderr(), qr{GAP:}, q{a code value's, a call after it: built};

done_testing;
