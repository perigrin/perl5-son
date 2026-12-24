# ABOUTME: A peephole-fused `multideref` (code perl compiled before B::SoN turned the optimizer off:
# ABOUTME: here by -M) is refused by name, not walked as an element with no index.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# TRACED (audit 16, ka145): List::Util::_Pair::key is `shift->[0]`, a
# multideref carrying its index in its aux list. The op map popped the
# container alone and made a Subscript with no index, at no memory version.
# (The module names an XS loader, so B::SoN does not compile it again: see
# wire-a-fused-element-op-is-refused.t.)
my $dir = tempdir( CLEANUP => 1 );
{ open my $o, '>', "$dir/Fused.pm" or die $!; print $o "package Fused;   # (XSLoader)\nsub key { return shift->[0] }\n1;\n"; close $o }
my $w = qx($^X -Ilib -I$dir -MFused -MO=-q,SoN,sereal,not_package=SoN -e 'use Fused; print "x\\n"' 2>$dir/err);
is $w, '', 'no wire';
like do { local ( @ARGV, $/ ) = "$dir/err"; <> }, qr/skipped Fused::key: GAP: .*multideref/, 'the sub refused by name';
done_testing;
