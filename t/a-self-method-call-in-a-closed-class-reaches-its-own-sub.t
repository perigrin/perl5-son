# ABOUTME: `$self->m` in a feature class reaches only that class's m (or an inherited one) unless a string
# ABOUTME: eval could name the class: another class's m is no callee of it.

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
    return pass "$name: refused by name" if !defined $out && ( $d->gap // '' ) =~ /\AGAP: |\Ano main::__PROGRAM__ in the graph/;    # (skipped by name: B::SoN says why)
    my $said = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    return pass "$name: a sub refused by name" if !defined $out && $said =~ /^B::SoN: skipped \S+: GAP: /m;
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}



# FOUND SELF-HOSTING (chalk's Chalk::Regex::Graph::step: `$self->...` widened to every
# sub of that name in the program, one of which localized its argument). The owner's
# rule: a class is closed unless an eval could name it.
my $P = q{use v5.42; use experimental 'class'; no warnings; our %h = (k => 1); class Pa { method m ($v) { "A$v" } method go { $self->m($main::h{k}) } } class Pb { method m { local $main::h{k} = 2; my $r = \$_[0]; $$r } } };
round_trips( $P . q{print Pa->new->go, "\n";}, 'another class\'s m is no callee' );
round_trips( $P . q{sub nv { eval q{1} } print Pa->new->go, "\n";}, 'an eval that cannot name the class' );
not_wrong( $P . q{eval q{class Pc :isa(Pa) { method m ($v) { local $main::h{k} = 2; "C$v" } }}; print Pa->new->go, Pc->new->go, "\n";}, 'an eval that names the class' );
not_wrong( $P . q{my $c = "Pa"; eval "class Pc :isa($c) { method m (\$v) { local \$main::h{k} = 2; \"C\$v\" } }"; print Pa->new->go, "\n";}, 'an eval whose string is made at run time' );

done_testing;
