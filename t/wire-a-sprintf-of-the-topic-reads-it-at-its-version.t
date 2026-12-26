# ABOUTME: `sprintf("<%s>", $_)` reads the package scalar $_ at its memory version: a "%s"-only
# ABOUTME: sprintf is a multiconcat that only reads its OPf_MOD operands, as padsv's and aelem's do.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Verify;

my $dir = tempdir(CLEANUP => 1);

sub wire ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err = do { local (@ARGV, $/) = "$dir/err"; <> } // '';
    return undef if $err =~ /GAP/;   # (refused: no wire to verify)
    return Sereal::Decoder->new->decode($json);
}

# Found by chalk's wire-verify.t on probe kg120 once a grep writing $_ was
# lowered: the sprintf's $_ was a store target's name token, read at no
# version (read-unversioned:package).
for my $src ('$_ = "x"; my $s = sprintf("<%s>", $_); $_ .= "y"; print "$s$_\n";',
             'my @a=("ab","cd"); for (@a) { my $s = sprintf("<%s>", $_); $_ .= "!"; print $s } print "[@a]\n";',
             'my %h = (a => "ab", b => "cd"); my @r = grep { my $s = sprintf("<%s>", $_); print $s; $_ .= "!"; 1 } @h{qw(a b)}; print "[@r][$h{a}$h{b}]\n";') {
    my $w = wire($src);
    ok $w, "a wire: $src";
    is SoN::Verify::verify($w)->{violations}, [], "no violation: $src";
}

# (`$_ .= 'd'` is a multiconcat too, not a fake one: a store, still lowered --
# probe kb116, and lw63's per-pass store)
for my $src (q{my $s = 'abc'; for ($s) { s/b/B/; $_ .= 'd' } print "$s\n";},
             q{my @a=(1,2); for my $i (1..2) { for (@a) { $_ .= "x" } } print "@a\n";}) {
    my $w = wire($src);
    ok $w, "a wire: $src";
    is SoN::Verify::verify($w)->{violations}, [], "no violation: $src" if $w;
}

done_testing;
