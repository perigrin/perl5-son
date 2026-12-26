# ABOUTME: A followed module's file lexical, and the start-up block that stores it, are the module's own:
# ABOUTME: the deparse `use`s the module, which sets them -- neither is declared nor stored in the program.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

# THE DEFECT: with a module's file lexicals on the wire (named by its file),
# the deparse declared POSIX's `my %replacement` in the program, after a
# BEGIN that stored it undeclared: "Global symbol %replacement requires
# explicit package name" (corpus 013, 316, 317).
my $dir = tempdir( CLEANUP => 1 );
open my $m, '>', "$dir/FDep.pm" or die $!;
print $m "package FDep;\nmy \$priv = 5; my %h = (a => 1);\nsub priv { \$h{a} + \$priv }\n1;\n";
close $m;

for my $src (
    qq{use lib '$dir'; use FDep; print FDep::priv(), "\\n";},
    qq{use lib '$dir'; use FDep; my \$priv = 2; sub p { \$priv } print p(), FDep::priv(), "\\n";},
) {
    my $f = "$dir/p.pl";
    open my $o, '>', $f or die $!; print $o $src; close $o;
    my $want = qx($^X $f 2>&1);
    my $data = eval { Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) ) };
    my $out  = $data ? SoN::Deparse->new->render($data) : undef;
    ok defined $out, "renders: $src" or diag $data ? "gap" : "no wire";
    open $o, '>', "$dir/g.pl" or die $!; print $o $out // ''; close $o;
    is scalar qx($^X $dir/g.pl 2>&1), $want, "perl's answer: $src";
}
done_testing;
