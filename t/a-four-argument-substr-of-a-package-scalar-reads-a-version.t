# ABOUTME: `substr($x, 0, 1, "Z")` and `substr($x, 0, 1) = "Z"` of a package scalar name the version of $x
# ABOUTME: they rewrite, as they do of a `my` string and of an element (V6; probe n/g20).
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
    'our $x = "abc"; my $y = $x . substr($x, 0, 1, "Z"); print "$y\n";',
    'our $x = "abc"; my $y = substr($x, 0, 1, "Z"); print "$y$x\n";',
    'our $x = "abc"; substr($x, 0, 1, "Z"); substr($x, 1, 1, "Y"); print "$x\n";',
    'our $x = "abc"; substr($x, 0, 1) = "Z"; print "$x\n";',
    'our $x = "abc"; substr($x, 1) = "Z"; print "$x\n";',
    'our $x = 123; my $y = substr($x, 0, 1, "Z"); print "$y$x\n";',
    'our $x = "abc"; sub f { my $y = substr($x, 0, 1, "Z"); $y } print f(), f(), $x, "\n";',
    'our $x = "abcd"; for my $i (0 .. 2) { substr($x, $i, 1, $i) } print "$x\n";',
    'our $x = "abc"; { local $x = "xyz"; substr($x, 0, 1, "Z"); print "$x\n" } print "$x\n";',
);

done_testing;
