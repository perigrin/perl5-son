# ABOUTME: A value copied out of @_ (`my ($n) = @_`), an element or a count is the value it had there:
# ABOUTME: spelled again after a call or a loop that stores it, it is read before them instead.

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

my $G = 'our $G = 5; sub g { $G++; 1 }';
round_trips("$G sub f { my (\$n) = \@_; g(); return \$n } print f(\$G), qq{\\n};", 'after a call that stores it');
round_trips("$G sub f { my (\$s, \$n) = \@_; my \$r = 0; for my \$i (1, 2) { \$r += g() } return qq{\$n\$r} } print f(1, \$G), qq{\\n};", 'after a loop of such calls');
round_trips("$G sub f { my (\$s, \$n) = \@_; my \$r = ''; for my \$i (1, 2) { \$r .= g(\$s); \$r .= qq{\$n,} } return qq{\$n\$r} } print f(1, \$G), qq{\\n};", 'in the loop, after one handed another argument');
round_trips("$G sub f { my \$n = \$_[0]; g(); \$n } print f(\$G), qq{\\n};", 'copied by its index');
round_trips("$G sub f { my \$s = shift; my (\$n) = \@_; g(); \$n } print f(1, \$G), qq{\\n};", 'after a shift');
round_trips("$G sub f { my (\$n) = \@_; g(\$n); g(\$n); \$n } print f(\$G), qq{\\n};", 'handed to the call itself');
round_trips("$G sub f { my (\$n) = \@_; while (\$G < 9) { g() } \$n } print f(\$G), qq{\\n};", 'after a while');
round_trips('our @G = (1, 2); sub f { my ($n) = @_; $G[0] = 9; return $n } print f($G[0]), qq{\n};', 'an element of the caller\'s array');
round_trips('sub f { my ($n) = @_; $_[0] = 7; $n } my $v = 3; print f($v), $v, qq{\n};', 'stored through @_ itself');
round_trips('sub g { $_[0] = 9 } sub f { g($_[1]); print "$_[1]\n" } my $z = 5; f(1, $z); print "$z\n";', 'an alias handed on is still the alias');
# (pvm corpus 225)
round_trips(<<'P', 'a recursive walk, its node a memo key before the loop and after it');
package N { sub new { my ($c, @in) = @_; bless { in => [@in] }, $c } sub inputs { $_[0]{in} } }
package C { sub new { bless { memo => {} }, shift }
sub f { my ($self, $node) = @_; my $r = 0; $self->{memo}{"$node"} = 0;
  INPUT: for my $input ($node->inputs()->@*) { my @flat = (ref($input) eq 'ARRAY') ? $input->@* : ($input);
    for my $el (@flat) { next unless defined $el && ref $el; if ($self->f($el)) { $r = 1; last INPUT } } }
  return $self->{memo}{"$node"} = $r || 1 } }
print C->new->f(N->new(1, [2, 3])), C->new->f(N->new(1, [2, N->new])), "\n";
P

# THE SAME FOR AN ELEMENT OR A COUNT, its store in a loop after the read
round_trips('our @a = (1, 2); sub f { my $y = $a[0]; for my $i (1, 2) { $a[0] += $i } return $y } print f(), "\n";', 'an element a foreach stores');
round_trips('our @a = (1, 2); sub f { $a[1] = 3; my $y = $a[0]; for my $i (1, 2) { $a[0] += $i } return $y } print f(), "\n";', 'one read after another store');
round_trips('our @a = (1, 2); sub g { $a[0]++ } sub f { my $y = $a[0]; for my $i (1, 2) { g() } return $y } print f(), "\n";', 'one a call in a loop stores');
round_trips('our @a = (1, 2); sub f { my $n = @a; for my $i (1, 2) { push @a, $i } return $n } print f(), "\n";', 'a count a loop pushes past');
round_trips('our %h = (a => 1); sub g { $h{a}++ } sub f { my $y = $h{a}; while ($h{a} < 5) { g() } return $y } print f(), "\n";', 'one the while itself tests');

done_testing;
