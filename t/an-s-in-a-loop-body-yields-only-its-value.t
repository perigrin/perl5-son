# ABOUTME: An s/// (or tr///) whose subject is stacked -- a package scalar, `$@`, an `our` iterator, `(my $t = $s)` --
# ABOUTME: yields its value alone in a list, in a loop body as at top level and in an arm (audit 15, Y2).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub run ($file) { scalar qx{$^X $file 2>/dev/null} }

# THE DEPARSED WIRE IS THE WITNESS: a value left on the walk's stack is an
# extra element in the list the deparser spells.
sub roundtrip ($src) {
    open my $fh, '>', "$dir/src.pl" or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/src.pl 2>$dir/err);
    my $err = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> =~ s/^\S+ syntax OK\n//mr };
    return ( undef, $err ) if $err =~ /\bGAP: /;
    my $out = SoN::Deparse->new->render( Sereal::Decoder->new->decode($j) ) // '';
    open $fh, '>', "$dir/dp.pl" or die $!; print $fh $out; close $fh;
    return ( run("$dir/dp.pl"), $err );
}

for my $c (
    [ 'kg204, our, foreach',        q{our $g = "xx"; for my $i (1) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l][$g]"; } print "|\n";} ],
    [ 'kg205, our, map',            q{our $g = "xx"; my @o = map { $g =~ s/x/y/r } 1, 2; print scalar(@o), "[@o]|\n";} ],
    [ 'kg206, our, join',           q{our $g = "xx"; for my $i (1) { print "[", join(",", $g =~ s/x/y/r), "]"; } print "|\n";} ],
    [ 'kg207, our, () =',           q{our $g = "xx"; for my $i (1) { my $n = () = $g =~ s/x/y/r; print "[$n]"; } print "|\n";} ],
    [ 'kg208, our, while',          q{our $g = "xx"; my $i = 0; while ($i++ < 1) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]"; } print "|\n";} ],
    [ 'kg209, (my $t = $s)',        q{my $s = "xx"; for my $i (1) { my @l = ((my $t = $s) =~ s/x/y/r); print scalar(@l), "[@l]"; } print "|\n";} ],
    [ 'kg210, $@',                  q{for my $i (1, 2) { eval { die "x$i\n" }; print $@ =~ s/\n//r; } print "|\n";} ],
    [ 'kg213, destructive, list',   q{our $g = "xx"; for my $i (1) { my $n = () = ($g =~ s/x/y/g); print "[$n][$g]"; } print "|\n";} ],
    [ 'kg214, a sub argument',      q{sub h { scalar @_ } our $g = "xx"; for my $i (1) { print h($g =~ s/x/y/r); } print "|\n";} ],
    [ 'kg217, $main::g',            q{$main::g = "xx"; for my $i (1) { my @l = ($main::g =~ s/x/y/r); print scalar(@l), "[@l]"; } print "|\n";} ],
    [ 'kg218, $_ foreach',          q{our $g = "xx"; for (1) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]"; } print "|\n";} ],
    [ 'kg343, an our iterator',     q{our $g; my @a = ('xa', 'xb'); for $g (@a) { my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]" } print "[@a]\n";} ],
    # the neighbours: tr///r and y///r take one path (_step) in every walker
    [ 'tr///r, our, foreach',       q{our $g = "xx"; for my $i (1) { my @l = ($g =~ tr/x/y/r); print scalar(@l), "[@l][$g]"; } print "|\n";} ],
    [ 'y///r, our, map',            q{our $g = "xx"; my @o = map { $g =~ y/x/y/r } 1, 2; print scalar(@o), "[@o]|\n";} ],
    [ 'tr///r, (my $t = $s)',       q{my $s = "xx"; for my $i (1) { my @l = ((my $t = $s) =~ tr/x/y/r); print scalar(@l), "[@l]"; } print "|\n";} ],
    # and where it was right: top level, an arm, a `my` subject in a loop
    [ 'our, top level',             q{our $g = "xx"; my @l = ($g =~ s/x/y/r); print scalar(@l), "[@l]|\n";} ],
    [ 'our, an arm in a loop',      q{our $g = "xx"; for my $i (1) { my @l = $i ? ($g =~ s/x/y/r) : (); print scalar(@l), "[@l]"; } print "|\n";} ],
    [ 'my, foreach, destructive',   q{my $g = "xx"; for my $i (1, 2) { $g =~ s/x/y/; print "[$g]"; } print "|\n";} ],
    [ '$_ foreach, destructive',    q{my @a = ('xa', 'xb'); for (@a) { s/x/y/ } print "[@a]|\n";} ],
    # a copied iterator's in-place s/// rebinds its slot, as the pass's
    # statement _demoted_rebinds says it does (else refused: ke053, ke140).
    # Translated is the check: the deparser spells a real foreach, which
    # aliases, and is no witness of a copy (chalk's rows are)
    [ 'ke053, a hash slice',        q{my %h = (a => 'ab', b => 'cd'); for my $e (@h{qw(a b)}) { $e =~ s/./X/; print "$h{a}$h{b} " } print "\n";}, 1 ],
    [ 'ke140, a call list',         q{sub f { return ('ab', 'cd') } for my $e (f()) { $e =~ s/./X/; print "$e " } print "\n";}, 1 ],
) {
    my ( $name, $src, $translated ) = @$c;
    open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh;
    my $want = run("$dir/p.pl");
    my ( $got, $err ) = roundtrip($src);
    if ( !defined $got ) { ok !$translated, "$name: refused by name ($err)"; next }
    if ($translated) { pass "$name: translated"; next }
    is $got, $want, "$name: the deparsed wire prints what perl prints";
}

done_testing;
