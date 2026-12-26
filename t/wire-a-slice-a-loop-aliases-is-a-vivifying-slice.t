# ABOUTME: A slice a foreach, map or grep aliases makes each element it names exist (pp_aslice's lval):
# ABOUTME: on the wire one Slice with vivify, a memory version where it stands -- no unrolling, no refusal.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $out = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    my $err = join( '', <$e> );
    return ( ( eval { Sereal::Decoder->new->decode($out) } // {} ), $err );
}
sub viv_slices ($w) {
    my $g = $w->{methods}{'main::__PROGRAM__'} // return ();
    return grep { $_->{op} eq 'Slice' && ( $_->{fields} // {} )->{vivify} } $g->{nodes}->@*;
}

# (FOUND SELF-HOSTING: chalk's tools/self-host.pl,
# `grep {defined} @fail[ 0 .. ( $next || 10 ) - 1 ]`)
for my $case (
    [ 'a grep over an array slice of run-time indices', 'my @f = (1, 2); my $n = 5; my @g = grep { defined } @f[0 .. $n - 1]; print scalar(@f), "\n";', 'array' ],
    [ 'a foreach over one',                             'my @f = (1, 2); my $n = 5; my $c = 0; for (@f[0 .. $n - 1]) { $c++ } print scalar(@f), " $c\n";', 'array' ],
    [ 'a map over a hash slice of run-time keys',       'my %h; my @k = grep { 1 } qw(a b); my @x = map { 1 } @h{@k}; print scalar(keys %h), "\n";', 'hash' ],
) {
    my ( $name, $src, $kind ) = @$case;
    my ( $w, $err ) = wire("use v5.36; $src");
    unlike $err, qr/GAP|compilation errors/, "$name translates";
    ok $w->{methods}{'main::__PROGRAM__'}, "$name: a wire was produced";
    my @s = viv_slices($w);
    is scalar(@s), 1, "$name: one vivifying Slice";
    is $s[0]{fields}{kind}, $kind, "$name: of kind $kind";
    ok defined $s[0]{mem_in}, "$name: it follows the memory before it (a version: it stores)";
}
{
    my ( $w, $err ) = wire('use v5.36; my @f = (1, 2); my $n = 2; print join(",", @f[0 .. $n - 1]), "\n";');
    is [ viv_slices($w) ], [], 'a slice only read is no vivifying Slice';
}
done_testing;
