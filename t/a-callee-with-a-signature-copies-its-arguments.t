# ABOUTME: A callee that takes its arguments by a signature alone copies them at entry: a sort comparator may
# ABOUTME: hand it $a or $b, and a call `$h{k} //= V`, by value. One that reads @_ holds an alias: refused.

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

round_trips(<<'EOP', q{comparators calling readers and methods});
use v5.42; use experimental 'class'; class N { field $id :param :reader; field $n :param; method num () { $n } } my @m = (N->new(id => 'c', n => 1), N->new(id => 'a', n => 3), N->new(id => 'b', n => 2)); print join(",", map { $_->id } sort { $a->id cmp $b->id } @m), " ", join(",", map { $_->num } sort { $a->num <=> $b->num } @m), "\n";
EOP
round_trips(<<'EOP', q{a comparator calling a sub with a signature});
use v5.42; sub key ($x) { $x = lc $x; $x } my @a = qw(B a C); my @s = sort { key($a) cmp key($b) } @a; print "@s @a\n";
EOP
round_trips(<<'EOP', q{a memo element handed to a method});
use v5.42; use experimental 'class'; class T { field $t; method first () { $t->[0] } method set_t ($x) { $t = $x; $x = 'w'; $self } } my %sub; my @o = (T->new, T->new, T->new); my $made = 0; for my $i (0..2) { my $k = $i % 2 ? 'x' : 'y'; my $o = $o[$i]; $o->set_t($sub{$k} //= [$made++]) } print join(",", map { $_->first } @o), " $made ", join(",", map { "$_=$sub{$_}[0]" } sort keys %sub), "\n";
EOP
round_trips(<<'EOP', q{a memo argument of a recursion});
use v5.42; sub walk ($n, $seen = undef) { return 0 if $n < 0 || ($seen //= {})->{$n}++; return 1 + walk($n - 1, $seen //= {}) + walk($n - 1, $seen //= {}) } print walk(4), "\n";
EOP
round_trips(<<'EOP', q{memo elements handed on in turn});
use v5.42; sub one ($x) { $x .= "!"; $x } my %h; print one($h{a} //= 4), one($h{a} //= 7), one($h{b} ||= 6), " $h{a}$h{b}\n";
EOP
graph_of(<<'EOP');
sub key { $_[0] = lc $_[0]; $_[0] } my @a = qw(B a C); my @s = sort { key($a) cmp key($b) } @a; print "@s\n";
EOP
like producer_stderr(), qr/GAP: a sort comparator that may write \$a or \$b/, q{a comparator whose callee writes its argument};
graph_of(<<'EOP');
sub bump { $_[0]++; $_[0] } my %h; my $r = bump($h{a} //= 4); print "$r $h{a}\n";
EOP
like producer_stderr(), qr/GAP: `\/\//, q{` whose result is itself modified=a callee that writes its argument};
graph_of(<<'EOP');
use v5.42; sub two ($x, $y) { "$x$y" } my %h; print two($h{a} //= 4, $h{a} = 5), " $h{a}\n";
EOP
like producer_stderr(), qr/GAP: `\/\//, q{` into an element whose value is read across another write=a later argument stores the element};

done_testing;
