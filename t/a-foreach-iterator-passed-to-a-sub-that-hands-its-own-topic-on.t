# ABOUTME: A foreach iterator passed to a sub that hands `$_` on: `$_` is an element of @_ only where the sub names @_
# ABOUTME: (`for (@_) { g($_) }`), which may keep the iterator's alias; one that never does keeps none.
use v5.42.0;
use Test::More;
use File::Temp qw(tempfile);

sub said ($src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; $src\n"; close $fh;
    return scalar qx($^X @{[ map { "-I$_" } @INC ]} -MO=-q,SoN,sereal $pl 2>&1 >/dev/null) =~ s/^\S+ syntax OK\n//mr;
}
my $loop = q{ sub w { $_[1] .= "" } sub walk { my @k; for my $x (@_) { push @k, h($x) ? 1 : k($x); w(1, $x) } return @k } my @r = walk([1], [2]); print "@r\n"; sub k ($n) { 2 } };
is said( 'sub h ($n) { return scalar grep { ref && t($_) } $n->@* } sub t ($m) { 1 }' . $loop ), '', q{a `$_` that is the sub's own list's};
like said( 'sub h { my @z = map { t($_) } @_; return $z[0] } sub t { \$_[0] }' . $loop ), qr/may alias a foreach iterator/, 'a `$_` that is an element of @_';
like said( 'sub h { my $i = 0; my @z; for ($_[$i]) { push @z, t($_) } return $z[0] } sub t { \$_[0] }' . $loop ), qr/may alias a foreach iterator/, 'or of one element of it';
done_testing;
