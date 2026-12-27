# ABOUTME: reaches($program, "name: Pkg::sub ...", $why): a test that a program's first call of a method
# ABOUTME: can reach just those subs (or "name: unknown"), as B::SoN's type passes leave it (ReachOf).
use v5.42;
use Test::More;
use File::Temp ();

sub reaches ( $program, $want, $why ) {
    my $f = File::Temp->new( SUFFIX => '.pl' );
    print $f "use v5.42; use experimental 'class';\n$program\n";
    close $f;
    my $name = $want =~ s{:(?: .*)?\z}{}r;
    my ($got) = grep { /\A\Q$name\E:(?: |\z)/ } map { /\Areach (.*)/ ? $1 : () }
        split /\n/, qx($^X -Mblib -It/lib -MReachOf -MO=-q,SoN,sereal $f 2>&1 >/dev/null);
    return is( $got, $want, $why );
}
1;
