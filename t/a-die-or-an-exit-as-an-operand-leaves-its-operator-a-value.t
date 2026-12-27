# ABOUTME: `$x . die("q\n")`: a die or an exit that is an operand never returns, so its operator never runs;
# ABOUTME: the walk still builds that dead operator, and takes no operand of the live code before it (probe n/e20).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Deparse;
use SoN::Verify;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub file ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return $f;
}
sub run_perl ($src) { my $f = file($src); return scalar qx($^X $f 2>&1) =~ s/\Q$f\E/FILE/gr }

# The wire breaks no rule, and rendered back it prints what perl prints.
sub says_what_perl_says ($src) {
    my $f    = file($src);
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,wire=2,not_package=SoN $f 2>$dir/err);
    my $err  = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> } =~ s/^.* syntax OK\n//mr;
    return fail( "a wire: $src", $err ) unless length $wire;
    my $w = Sereal::Decoder->new->decode($wire);
    is [ map { "$_->{op}#$_->{node} $_->{rule}" } SoN::Verify::verify($w)->{violations}->@* ], [], "clean: $src";
    my $d   = SoN::Deparse->new;
    my $out = $d->render($w);
    return fail( "renders: $src", $d->gap ) unless defined $out;
    is run_perl($out), run_perl($src), "perl's answer: $src" or diag $out;
}
says_what_perl_says($_) for (
    'our $x = "a"; eval { $x = $x . die("q\n") }; print "$x\n";',
    'my $x = "a"; eval { $x = $x . die("q\n") }; print "$x $@";',
    'our $x = "a"; eval { my $z = $x . die("q\n") }; print "$x\n";',
    'my $x = "a"; eval { $x = die("q\n") }; print "$x\n";',
    'our $x = 1; eval { $x = $x + die("q\n") }; print "$x\n";',
    'our $x = "a"; eval { $x .= die("q\n") }; print "$x\n";',
    'my $x = "a"; my %h; eval { $h{a} = $x . die("q\n") . "z" }; print "$x", scalar(keys %h), "\n";',
    # (the outer operand waits on the stack while the eval dies)
    'my $x = 3; my $y = $x + (eval { 2 + die("q\n") } // 10); print "$y\n";',
    'my $x = 3; for my $i (1, 2) { eval { $x = $x + die("q$i\n") }; print $@ } print "$x\n";',
    'my $c = 1; my $x = 3; eval { if ($c) { $x = $x + die("q\n") } }; print "$x $@";',
    'my $x = 3; $x = $x . die("q\n"); print "$x\n";',
    'my $x = 3; print "a\n"; $x = $x . exit; print "$x\n";',
    'my $y = eval { 2 + do { print "in\n"; die "q\n" } }; print $@;',
    'sub f { my $x = shift; $x > 1 ? $x + die("q\n") : 5 } print f(1), eval { f(2) } // $@;',
    'my $x = 1; print "a\n"; if ($x == exit) { print 1 } print 2;',
    'our $x = 1; $x ||= die("q\n"); print "$x\n";',
    'our $x = 0; eval { $x ||= die("q\n") }; print "$x $@";',
    'my %h = (a => 1); $h{a} //= die("q\n"); eval { $h{b} //= die("r\n") }; print scalar(keys %h), $@;',
    # (an arm that dies is no operand: it stays as it was)
    'my $c = 0; my $x = 3; my $y = $x . ($c ? die("q\n") : 1); print "$y\n";',
    'my $c = 1; my $x = 3; my $y = $x . ($c || die("q\n")); print "$y\n";',
);

# A loop whose condition always leaves never goes round: refused by name.
for my $src (
    'my $x = 1; while ($x < die("q\n")) { $x++ }',
    'my $x = 1; eval { until (1 + die("q\n")) { $x++ } }; print $@;',
    'for (my $i = 0; $i < 3 + exit; $i++) { print $i }',
) {
    my $f = file($src);
    is scalar qx($^X -Ilib -MO=-q,SoN,sereal,wire=2,not_package=SoN $f 2>$dir/err), '', "no wire: $src";
    open my $e, '<', "$dir/err" or die $!;
    like join( '', <$e> ), qr/GAP: a loop whose condition always leaves/, "refused by name: $src";
}

done_testing;
