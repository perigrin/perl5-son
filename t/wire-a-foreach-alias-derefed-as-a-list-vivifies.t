# ABOUTME: A foreach `my` alias derefed whole as a map, grep or foreach list (`map { } @$i`)
# ABOUTME: makes its element an array first when undef, as perl does: a store into the element on the wire.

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
    is run_perl($out), $want, $name or diag "--- emitted ---\n$out";
}



# FOUND SELF-HOSTING (chalk's Chalk::IR::Node::_serialize_inputs:
# `map { ... } $input->@*` in an elsif arm of a foreach over the inputs).

# stores_viv($src): the main program holds an Assign of a DefinedOr whose
# fallback is a new array -- the vivify perl does, which a deparsed program
# would redo by itself (so round_trips alone cannot see it missing).
sub stores_viv ($src, $name) {
    my $data = graph_of($src) or return fail "$name: translates";
    my $ns = $data->{methods}{'main::__PROGRAM__'}{nodes} // [];
    my %by = map { ( $_->{id} => $_ ) } ref $ns eq 'HASH' ? values %$ns : @$ns;
    my $in = sub ($n, $i) { my $x = ( $n->{inputs} // [] )->[$i]; ref $x ? $x->[0] : $x };
    ok( ( grep { $_->{op} eq 'Assign' && do { my $v = $by{ $in->( $_, -1 ) // '' } // {}; ( $v->{op} // '' ) eq 'DefinedOr'
        && ( ( $by{ $in->( $v, 1 ) // '' } // {} )->{op} // '' ) =~ /\A(?:Array|Hash)Literal\z/ } } values %by ), "$name: the element is stored" );
}

stores_viv(q{my @l = (undef, [1]); my @p; for my $i (@l) { my @d = map { $_ } @$i; push @p, scalar @d } print "@p\n";}, 'a map over an alias');
stores_viv(q{my @l = (undef); my $n = 0; for my $i (@l) { $n += grep { 1 } $i->@* } print "$n\n";}, 'a grep over an alias');
round_trips(q{my @l = (undef, [1]); my @p; for my $i (@l) { if (@p > 5) { push @p, "u" } else { my @d = map { $_ } @$i; push @p, scalar @d } } print "@p [", join(",", map { ref } @l), "]\n";}, 'in an arm');
round_trips(q{my @l = ([1], [2, 3]); my @p; for my $i (@l) { push @p, join "", map { $_ * 2 } @$i } print "@p\n";}, 'arrays there: unchanged');

# OVER A LIST A CALL MAY RESHAPE: the vivify stores where the deref runs, so
# a call or reshape before it in the same pass is the only risk.
round_trips(q{use v5.36; sub ser ($l) { my @p; for my $i ($l->@*) { if (!defined $i) { push @p, "u" } elsif (ref $i eq "ARRAY") { my @d = map { $_ } $i->@*; push @p, "@d" } else { push @p, $i->{id} } } return @p } print join("|", ser([[1, 2], undef, {id => 3}])), "\n";}, 'a push in another arm, over a list a call may reach');
not_wrong(q{my $l = [undef, undef]; my $f = sub { shift @$l }; my @p; for my $i ($l->@*) { $f->(); push @p, scalar map { 1 } @$i } print "@p [", join(",", map { ref } @$l), "]\n";}, 'a call before the deref');

done_testing;
