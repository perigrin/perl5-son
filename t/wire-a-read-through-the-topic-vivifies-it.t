# ABOUTME: A read through the topic aliased to an element (`$_->[0]{op}` in a grep)
# ABOUTME: makes the element an array first when it is undef there, as perl does (OPpDEREF_AV).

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

sub round_trips ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return fail "$name: translates";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    unless (defined $out) { my $g = $d->gap // '(no reason)'; $g =~ s/\n.*//s; fail "$name: renders"; diag $g; return }
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}

# not_wrong($src, $name): perl's answer, or a refusal by name -- never another answer.
sub not_wrong ($src, $name) {
    my $want = run_perl($src);
    my $data = graph_of($src) or return pass "$name: refused";
    my $d = SoN::Deparse->new;
    my $out = $d->render($data);
    return pass "$name: refused by name" if !defined $out && ( $d->gap // '' ) =~ /\AGAP: /;
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}


# FOUND SELF-HOSTING (chalk's WireCheck::_inert: `grep { $_->[0]{op} ne 'Return' } ...`).
round_trips(q{sub inert { my ($g, $id) = @_; return 0 if grep { $_->[0]{op} ne 'Return' } ( $g->{cons}{$id} // [] )->@*; return 1 } print inert({ cons => { 1 => [[{op=>'Return'}]] } }, 1), inert({ cons => { 1 => [[{op=>'x'}]] } }, 1), inert({}, 2), "\n";}, 'a grep, an array there');
round_trips(q{my @l = (undef); my $n = grep { $_->[0]{op} } @l; print $n, ref $l[0], ref $l[0][0], "\n";}, 'a grep, undef there: made an array, then a hash');
round_trips(q{my @l = ([[1, 2]]); my @m = map { $_->[0][1] } @l; print "@m\n";}, 'a map');
# (an element of `values`, stored through: the deparse has no variable to name)
not_wrong(q{my %h = (a => undef); for (values %h) { my $x = $_->{k} } print ref $h{a}, "\n";}, 'a foreach over a hash\'s values, undef there');
# (an unnamed list of a variable a sub reaches too -- deparse corpus's chalk-found-gaps: not made)
round_trips(q{my @F = ({name => "a"}, {name => "b"}); sub ff { return @F } my %I = do { my $i = 0; map { $_->{name} => $i++ } @F }; sub ix { $I{$_[0]} } print ix("a"), ix("b"), scalar(ff()), "\n";}, 'a map over an array a sub reaches');
# (a list written out of [...]s: none undef, no vivify, nothing to store into)
round_trips(q{sub f { return scalar @_ } print join(",", map { f(@$_) } [4,20],[1]), "\n";}, 'a map over a list of anonymous arrays, each passed whole');
round_trips(q{my %t; sub f { my ($c, $a) = @_; if ($c) { $t{$a} = 1; return } } my @r = map { scalar(f(@$_)) // "u" } [1,"P"],[0,1]; print "@r|", join(",", sort keys %t), "\n";}, 'a map whose sub stores and returns, over [...]s');

done_testing;
