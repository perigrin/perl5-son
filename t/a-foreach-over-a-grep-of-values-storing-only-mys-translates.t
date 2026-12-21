# ABOUTME: A foreach, map or grep over the scalars a grep of `values` hands on (a hash's values) is
# ABOUTME: refused only where its body may store into that hash: one storing only its own `my`s translates.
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
    qx($^X -Ilib -MO=-q,SoN,json $f 2>$f.err >/dev/null);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
my $gap = qr/GAP: a foreach, map or grep over the scalars sort, grep or reverse hand on/;
my $refused = qr/GAP: a foreach, map or grep over (?:the scalars sort, grep or reverse hand on|what a call returns as aliases)/;
# (FOUND SELF-HOSTING: Chalk::IR::Serialize::WireAliases::check,
# `grep { ... } grep { $_->{op} eq 'If' } values $by{$g}->%*`)
my $head = 'use v5.36; my $by = { g => { a => { op => "If", n => 1 }, b => { op => "X", n => 2 } } }; ';
my $ok = wire_err( $head . 'my $c = 0; my $t; for my $x (grep { $_->{op} eq "If" } values $by->{g}->%*) { $t = $x->{n}; $c++ } print "$c $t\n";' );
unlike $ok, qr/compilation errors/, 'it compiles';
unlike $ok, $gap, 'a body storing only its own mys translates';
# (a sort's comparator block is no item it hands on: WireAliases::check's
# `sort { $a->{id} <=> $b->{id} } grep { ... } values $by{$g}->%*`)
my $sorted = wire_err( $head . 'my $c = 0; my $t; for my $x (sort { $a->{n} <=> $b->{n} } grep { $_->{op} eq "If" } values $by->{g}->%*) { $t = $x->{n}; $c++ } print "$c $t\n";' );
unlike $sorted, qr/compilation errors/, 'the sorted one compiles';
unlike $sorted, $gap, 'a sorted grep of values, a body storing only its own mys: translates';
like wire_err( $head . 'for my $x (grep { 1 } values $by->{g}->%*) { $by->{g}{a} = 5 } print scalar(keys $by->{g}->%*), "\n";' ),
    $refused, 'a body storing into the hash is refused';
like wire_err( $head . 'my $o = {}; for my $x (grep { 1 } values $by->{g}->%*) { $o->{k} = 1 } print scalar(keys %$o), "\n";' ),
    $refused, 'a body storing through another reference is refused (it may be the same hash)';
done_testing;
