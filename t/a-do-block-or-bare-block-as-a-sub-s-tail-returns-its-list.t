# ABOUTME: A sub whose last statement is a `do` block or a bare block ending in a list returns
# ABOUTME: that list (every item, and its last item as the scalar), not the list's last item.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# Eighth final audit, R9 (trs128-trs146, tra058-tra407): the elided-return
# path recognised a trailing list only directly in the body; inside `do {}`
# or a bare block it popped one value, the last item.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return ( join( '', <$e> ), $json );
}
sub returned_list_size ($json, $name) {
    my $w = eval { Sereal::Decoder->new->decode($json) } or return -1;
    my %by = map { ( $_->{id} => $_ ) } ( $w->{methods}{$name}{nodes} // [] )->@*;
    my ($ret) = grep { $_->{op} eq 'Return' } values %by or return -1;
    my $v = $by{ $ret->{inputs}[0] };
    return -1 unless $v->{op} eq 'ArrayLiteral' && $ret->{inputs}->@* == 2;
    return scalar $v->{inputs}->@*;
}

for my $c (
    [ 'sub r { do { (1, 2, 3) } } print join(",", r()), "\n";',                         'main::r', 3 ],
    [ 'my @x = (1, 2); sub r { do { 1; (@x, 3) } } print join(",", r()), "\n";',       'main::r', 2 ],
    [ 'sub three { 3 } sub r { { (1, three()) } } print join(",", r()), "\n";',         'main::r', 2 ],
    [ 'sub three { 3 } sub r { do { (three(), three()) } } print join(",", r()), "\n";', 'main::r', 2 ],
) {
    my ( $err, $json ) = wire( $c->[0] );
    unlike $err, qr/GAP/, "lowered: $c->[0]";
    is returned_list_size( $json, $c->[1] ), $c->[2], "the list, each item: $c->[0]";
}

# (the lists rule reaches it too: an aggregate beside a later call that only
# stores into it is the slice of its elements then, read now -- audit 8, R9)
my ($err) = wire('our @x = (1, 2); sub c { $x[1] = 9; "c" } sub r { do { (@x, c()) } } print join(",", r()), "\n";');
unlike $err, qr/GAP/, 'tra058: lowered';

done_testing;
