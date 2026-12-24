# ABOUTME: B::SoN writes no wire for a program perl refuses to compile: `o(7) = o(8) if 0`
# ABOUTME: is a compile error perl queues and reports, and the backend still ran at CHECK.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);

# THE DEFECT (seventh final audit, tk45): perl queues some compile errors
# ("Can't modify non-lvalue subroutine call") and finishes the parse; under
# -MO it then says "had compilation errors" and still runs CHECK blocks, so
# B::SoN walked the optree and wrote a wire, and chalk ran a program that
# does not exist. Perl's failure status is in `$?` at CHECK.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub son ($src, $opt = '') {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $out = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN$opt $f 2>$dir/err);
    my $err = do { local ( @ARGV, $/ ) = "$dir/err"; <> } // '';
    return ( $out, $err );
}

for my $src (
    'sub o { $_[0] } o(7) = o(8) if 0; print "x\n";',
    'my $x = 1; 1 = $x; print "$x\n";',
) {
    my ( $out, $err ) = son($src);
    is $out, '', "no wire: $src";
    like $err, qr/compilation errors/, "and the reason is perl's: $src";
}

my ( $out ) = son('sub o { $_[0] } my $y = o(8); print "$y\n";');
like $out, qr/\A=\xF3rl/, 'a program perl compiles still gets its wire';

# THE VERIFIER ASKS FOR IT BY NAME: tools/wire-verify.pl checks the memory
# threading of what compiled (chalk's Node/*.pm do not compile alone), and
# runs nothing. `partial` writes that wire; nothing else gets one.
( $out ) = son( 'sub o { $_[0] } o(7) = o(8) if 0; print "x\n";', ',partial' );
like $out, qr/\A=\xF3rl/, 'partial: the verifier still gets the wire of what compiled';

done_testing;
