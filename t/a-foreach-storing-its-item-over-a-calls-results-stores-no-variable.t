# ABOUTME: A foreach over a call's results whose body stores its item stores a copy perl's leavesub made:
# ABOUTME: no variable of the program, unless the sub is :lvalue or not known. Its MOD set says so.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire_err ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err >/dev/null);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
# (FOUND SELF-HOSTING: Chalk::IR::Serialize::WireAliases::check -- `for my $t
# ( grep { ... } $targets->($n) )` inside a loop over a grep of `values`)
my $refused = qr/GAP: a foreach, map or grep over (?:the scalars sort, grep or reverse hand on|what a call returns as aliases)/;
my $head = 'use v5.36; my $h = { a => 1, b => 2 }; sub g ($x) { return ($x, $x + 1) } ';
my $ok = wire_err( $head . 'my $s = 0; for my $x (grep { 1 } values %$h) { for my $t (g($x)) { $t *= 2; $s += $t } } print "$s\n";' );
unlike $ok, qr/compilation errors/, 'it compiles';
unlike $ok, $refused, 'storing the item of a loop over a sub\'s copies stores no hash value';
like wire_err( 'use v5.36; my $h = { a => 1 }; my $v = 1; sub g :lvalue { $v } for my $x (grep { 1 } values %$h) { for my $t (g()) { $t = 5 } } print "$v\n";' ),
    qr/GAP/, 'an :lvalue sub\'s results are its variables: refused';
done_testing;
