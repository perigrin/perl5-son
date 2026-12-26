# ABOUTME: An array flattened into a foreach's, map's or grep's list beside a later item that may move its elements
# ABOUTME: is its element scalars where it stands. What a callee does to its own arrays moves none of them.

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

round_trips(<<'EOP', q{a named array and a call});
sub two { 1 } sub mk { (7,8) } my @a=(1,2); my %s; for my $n (@a, mk()) { $s{$n}++ } print join(",", sort keys %s), "\n";
EOP
round_trips(<<'EOP', q{an array in a hash a callee grows, copied});
my %g=(n=>[1,2]); sub ctl { my ($g)=@_; push $g->{n}->@*, 9; (5) } my @o; for my $n ($g{n}->@*, ctl(\%g)) { push @o, $n } print "@o\n";
EOP
round_trips(<<'EOP', q{a map});
my $g={n=>[1,2]}; sub grow2 { push $g->{n}->@*, 9; 5 } my @r = map { $_ * 2 } $g->{n}->@*, grow2(); print "@r\n";
EOP
round_trips(<<'EOP', q{a grep});
my $g={n=>[1,2]}; sub grow3 { push $g->{n}->@*, 9; 5 } my @r = grep { $_ > 1 } $g->{n}->@*, grow3(); print "@r\n";
EOP
round_trips(<<'EOP', q{a block that shifts});
my $g={n=>[1,2,3]}; my @r = map { shift $g->{n}->@*; $_ * 2 } $g->{n}->@*, 7; print "@r|", scalar($g->{n}->@*), "\n";
EOP
round_trips(<<'EOP', q{in a loop});
my $g={n=>[1,2]}; sub grow7 { push $g->{n}->@*, 9; 5 } for my $k (1,2) { my @r = grep { $_ > 1 } $g->{n}->@*, grow7(); print "@r\n" }
EOP
round_trips(<<'EOP', q{through a reference});
my $x=[1,2]; sub gx { push @$x, 9; 5 } my @r = map { $_ * 2 } @$x, gx(); print "@r\n";
EOP
round_trips(<<'EOP', q{through a parameter});
sub f { my ($x)=@_; my @r = map { $_ * 2 } @$x, h($x); "@r" } sub h { push $_[0]->@*, 9; 5 } print f([1,2]), "\n";
EOP
round_trips(<<'EOP', q{a merged reference});
sub f3 { my ($x,$c)=@_; my @r = grep { $_ > 1 } ($c ? $x : [4])->@*, h3($x); "@r" } sub h3 { push $_[0]->@*, 9; 5 } print f3([1,2],1), f3([1,2],0), "\n";
EOP
round_trips(<<'EOP', q{the array twice, walked by a foreach});
sub f5 { my ($x)=@_; my $n = 0; $n += $_ for grep { $_ != 2 } $x->@*, $x->@*, h5($x); $n } sub h5 { push $_[0]->@*, 9; 5 } print f5([1,2]), "\n";
EOP
round_trips(<<'EOP', q{a callee that shifts its own array});
sub show { "@_" } sub q2 { my @q = (4,5); my $n = shift @q; push @q, 9; $n + @q } my $g = {n=>[1,2]}; print show($g->{n}->@*, q2()), "\n";
EOP
round_trips(<<'EOP', q{mapped});
my $g = {n=>[1,2]}; sub q3 { my @q = (4,5); my $n = shift @q; $n } my @r = map { $_ * 2 } $g->{n}->@*, q3(); print "@r\n";
EOP
round_trips(<<'EOP', q{a recursion});
sub rec { my ($n, @q) = @_; return "@q" if $n == 0; shift @q; return show2(@q, rec($n - 1, @q)) } sub show2 { "(@_)" } print rec(2, 1, 2, 3), "\n";
EOP

done_testing;
