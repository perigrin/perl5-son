# ABOUTME: `eval` of code made at run time may read or write every variable in its scope: they live in
# ABOUTME: memory, by name, in the graphs of the program and of the sub it is in, and nothing is refused.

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

# ($_[0] and a sub's value: code the producer cannot know)
my $C = 'sub code { $_[0] } ';
round_trips('my $n = $ENV{X} // 2; my $r = eval "$n + 1"; print "$r\n";', 'pvm corpus 291');
round_trips($C . 'my $n = 1; eval code(q{$n = 5}); print "$n\n";', 'it writes a file variable');
round_trips($C . 'my $n = 1; $n = 2; my $r = eval code(q{$n + 1}); $n = 9; print "$r $n\n";', 'it reads one, as last stored');
round_trips($C . 'my @a = (1, 2); my %h = (a => 1); eval code(q{push @a, 3; $h{b} = 2}); print scalar(@a), " ", join(",", sort keys %h), "\n";', 'an array and a hash');
round_trips('my $x = 1; sub f { eval $_[0] } f(q{$x = 5}); print "$x\n";', 'in a sub, a file variable the sub does not name');
round_trips('sub f { my ($c) = @_; my $i = 1; my @l = (1); eval $c; return "$i @l" } print f(q{$i = 7; push @l, 8}), "\n";', 'in a sub, the sub\'s own');
round_trips('sub f { my ($c, $n) = @_; my $s = 0; for my $i (1 .. $n) { eval $c; $s += $i } return $s } print f(q{$s += 10}, 3), "\n";', 'in a loop, what the loop carries');
round_trips('sub f { my ($c, $n) = @_; if ($n) { eval $c } return $n } print f(q{$n = 4}, 1), f(q{$n = 4}, 0), "\n";', 'in an arm');
round_trips('my $k = 1; my $f = sub { my ($c) = @_; my $r = eval $c; "$r $k" }; print $f->(q{$k = 3; $k + 1}), " $k\n";', 'in a closure, what it captures');
round_trips($C . 'my $n = 1; { my $n = 2; $n++ } eval code(q{$n = 5}); print "$n\n";', 'the first of two of one name');
round_trips($C . 'for my $i (1, 2) { print $i } for my $i (3, 4) { print $i } eval code(q{print "e\n"});', 'two loops of one name, neither in its scope');
# WHICH OF TWO the wire does not say yet: refused by name, never the other one.
for ( [ 'the inner of two', $C . 'my $n = 1; { my $n = 2; eval code(q{$n = 5}); print "$n;" } print "$n\n";' ],
      [ 'in a sub, two of the file\'s', 'my $n = 1; { my $n = 2; sub f { eval $_[0] } f(q{$n = 5}); print "$n;" } print "$n\n";' ] ) {
    graph_of( $_->[1] );
    like producer_stderr(), qr/GAP: a string eval of code made at run time, where \$n is one of two variables of that name/, "$_->[0]: refused";
}
round_trips($C . 'my $n = 3; my $r = eval code(q{die "no\n"}); print defined $r ? 1 : 0, $@, $n, "\n";', 'it dies');

done_testing;
