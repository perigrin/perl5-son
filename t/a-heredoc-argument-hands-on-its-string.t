# ABOUTME: An interpolated heredoc passed to a call hands on its new string, not the scalar()
# ABOUTME: wrapper's ex-pushmark: the call is not refused as one that may read a stored SV.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# FOUND COMPILING CHALK'S t/**: File::Temp::_wrap_file_spec_tmpdir ends
# `croak << "HERE"` with $tmpdir and $local_app in it. Perl wraps the
# heredoc's multiconcat in scalar(ex-pushmark, multiconcat); the leaf walk
# took scalar's first kid, the ex-pushmark, so the argument's leaf was a
# `null` that an unknown callee "may store", and 18 sampled tests were refused.

my $dir = tempdir( CLEANUP => 1 );
sub run_perl ($src) {
    my $f = "$dir/r" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    return scalar qx(/usr/bin/timeout 10 $^X $f 2>/dev/null);
}

my $src = <<'P';
sub g { print "[@_]\n" }
sub f { my ($c, $t, $u) = @_; $c->(<<"H"); return }
x $t
  $u
y
H
f(\&g, "a", "b");
P

my $f = "$dir/g.pl";
open my $fh, '>', $f or die $!; print $fh $src; close $fh;
my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
my $err  = do { open my $e, '<', "$dir/err" or die; local $/; <$e> } =~ s/^\S+ syntax OK\n//mr;
is $err, '', 'the producer refuses nothing';
my $out = SoN::Deparse->new->render( eval { Sereal::Decoder->new->decode($json) } // {} );
ok defined $out, 'it renders' or done_testing, exit;
is run_perl($out), run_perl($src), 'and prints what perl prints';

done_testing;
