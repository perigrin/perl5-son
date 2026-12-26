# ABOUTME: A sub that returns a method call on one path and calls exit on the other has one
# ABOUTME: returning exit: exit never returns, so there is no merge of an unknown count to refuse.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# FOUND COMPILING CHALK'S t/**: Chalk::CodeGen::Harness::LLI::lli is
# `return $class->path unless defined $why; print "1..0 # SKIP\n"; exit 0;`.
# The exit path counted as a second returning exit, so the merge of a
# method call (count unknown) with it was refused, and eight sampled tests
# with it. A die there was already known not to return.

my $dir = tempdir( CLEANUP => 1 );
sub run_perl ($src) {
    my $f = "$dir/r" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null);
}

my $src = <<'P';
package K; sub p { ("a", "b") }
package main;
sub f { my ($c, $w) = @_; return $c->p unless $w; print "bye\n"; exit 0 }
my @a = f("K", 0); print scalar(@a), " @a\n"; f("K", 1); print "not reached\n";
P

my $f = "$dir/g.pl";
open my $fh, '>', $f or die $!; print $fh $src; close $fh;
my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
my $err  = do { open my $e, '<', "$dir/err" or die; local $/; <$e> } =~ s/^\S+ syntax OK\n//mr;
is $err, '', 'the producer refuses nothing';
my $out = SoN::Deparse->new->render( eval { Sereal::Decoder->new->decode($json) } // {} );
ok defined $out, 'it renders' or done_testing, exit;
is run_perl($out), run_perl($src), 'and prints what perl prints, both paths';

done_testing;
