# ABOUTME: A sort block calling a method of $a and $b is lowered whatever other sorts hand their own $a and $b
# ABOUTME: to: perl gives each sort its own. A callee that writes this sort's is still refused by name.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
sub file_of ($src) { open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh; return "$dir/p.pl" }
sub produce ($src) {
    my $f = file_of($src);
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!;
    return ( $j, do { local $/; <$e> } =~ s/^\S+ syntax OK\n//mr );
}
my $K = <<'P';
use v5.36;
package K { sub new ($c, $n) { bless { n => $n }, $c } sub name ($s) { $s->{n} } }
my @k = map { K->new($_) } qw(b c a);
P
my %case = (
    'the shape of chalk _stamp_method_call_reprs' =>
        'print join(",", map { $_->name } sort { $a->name cmp $b->name } @k), "\n";',
    'beside a sort handing its own to a writer' =>
        'my $w = sub ($x, $y) { $_[0] = "z" if 0; $x cmp $y }; my @s = sort { $w->("$a", "$b") } qw(q p);'
        . ' print join(",", @s, map { $_->name } sort { $a->name cmp $b->name } @k), "\n";',
);
for my $name ( sort keys %case ) {
    my $src  = "$K$case{$name}\n";
    my $want = do { my $f = file_of($src); scalar qx($^X $f 2>/dev/null) };
    my ( $j, $err ) = produce($src);
    unlike $err, qr/may write \$a or \$b/, "$name: not refused" or next;
    my $d   = SoN::Deparse->new;
    my $out = $d->render( Sereal::Decoder->new->decode($j) );
    is defined $out ? do { my $f = file_of($out); scalar qx($^X $f 2>/dev/null) } : 'GAP: ' . $d->gap, $want, $name or diag $out // '';
}
( undef, my $other ) = produce( $K . q{sub by ($f, @l) { return sort { $f->($a, $b) } @l } print by( sub ($x, $y) { 0 }, 1, 2 ), map { $_->name } sort { $a->name cmp $b->name } @k;} );
unlike $other, qr{__PROGRAM__::__SORTCMP__}, "beside a sort by an unknown callee, refused itself: not refused";
my ( undef, $err ) = produce( $K . 'sub K::cut { $a = $b; 0 } print map { $_->name } sort { $a->cut || $a->name cmp $b->name } @k;' );
like $err, qr/may write \$a or \$b/, 'a method that writes them: refused by name';
done_testing;
