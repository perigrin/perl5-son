# ABOUTME: A peephole-fused `aelemfast` of a package array (code perl compiled before B::SoN turned
# ABOUTME: the optimizer off: here by -M) is refused by name, not walked as an element of nothing.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# TRACED (the DynaLoader hold, audit 2026-11-22 section 6): a module loaded
# before B::SoN has its subs compiled with the peephole optimizer on. `$_[0]`
# is `aelemfast[*_]`, which the op map made a Subscript with no inputs. (Such a
# module is compiled again with the optimizer off, unless it names an XS
# loader, as this one does: its load is not to be run twice.)
my $dir = tempdir( CLEANUP => 1 );
{ open my $o, '>', "$dir/Fused.pm" or die $!; print $o "package Fused;   # (XSLoader)\nsub elem { return \$_[0] }\n1;\n"; close $o }
my $w = qx($^X -Ilib -I$dir -MFused -MO=-q,SoN,sereal,not_package=SoN -e 'use Fused; print "x\\n"' 2>$dir/err);
is $w, '', 'no wire';
like do { local ( @ARGV, $/ ) = "$dir/err"; <> }, qr/skipped Fused::elem: GAP: .*aelemfast/, 'the sub refused by name';
done_testing;
