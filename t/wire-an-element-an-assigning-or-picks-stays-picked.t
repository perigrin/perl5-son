# ABOUTME: `$b[0] //= shift @b` stores into the element perl picked before the shift ran,
# ABOUTME: which is no longer in the array; so do `||=` and `&&=`, and a hash's deleted element.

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


round_trips(q{my @b = (undef, 5, 6); $b[0] //= shift @b; print "@b\n";}, '//= of a shift');
round_trips(q{my @b = (0, 5, 6); $b[0] ||= shift @b; print "@b\n";}, '||= of a shift');
round_trips(q{my @b = (1, 5, 6); $b[2] &&= pop @b; print scalar(@b), "\n";}, '&&= of a pop');
round_trips(q{my %h = (a => undef); $h{a} //= delete $h{a}; print exists $h{a} ? "e" : "n", "\n";}, '//= of a delete');
round_trips(q{sub take { return shift @{ $_[0] } } my $r = [undef, 5, 6]; $r->[0] //= take($r); print "@$r\n";}, 'a shift in a sub');
round_trips(q{my %h; $h{a} //= 4; $h{a} //= 5; print "$h{a}\n";}, 'one nothing moves');

round_trips(q{my @b = (1, 5, 6); $b[0] += shift @b; print "@b\n";}, '+= of a shift');
round_trips(q{my @b = (1, 5, 6); $b[2] .= pop @b; print "@b\n";}, '.= of a pop');
round_trips(q{my @b = (1, 5, 6); my $n = $b[0] += shift @b; print "$n @b\n";}, 'the value of one');

# (an index before the start dies naming the line it is on)
{
    my $wire = graph_of("my \@b = (1, 5, 6);\nmy \$i = \@ARGV;\n\$b[\$i] += shift \@b;\n");
    my ($ref) = grep { $_->{op} eq 'Ref' } $wire->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    is $ref->{fields}{line}, 3, 'the element picked names its line';
}
round_trips(q{for my $l (split /,/, "ab,c") { pos($l) = 0; my $n = 0; while (pos($l) < length $l) { $l =~ /\\G./gc; $n++ } print "$n\n" }}, 'pos of what a loop is at');

done_testing;
