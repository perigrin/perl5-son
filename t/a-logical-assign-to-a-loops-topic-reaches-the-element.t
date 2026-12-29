# ABOUTME: `$_ ||= 5`, `&&=` and `//=` in a foreach, map or grep over places write the element, as `$_ = 5` does:
# ABOUTME: each program is run by perl, and again as its wire says, and prints the same.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder qw(decode_sereal);
use SoN::MOP::Type;
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub both ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    my $put = sub ( $to, $text ) { open my $o, '>:raw', $to or die $!; print $o $text; close $o };
    $put->( $f, "use v5.42; no strict; $src" );
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    return 'no wire', $src unless length $wire;
    $put->( "$f.again", SoN::Deparse->new->render( decode_sereal($wire) ) );
    return scalar qx($^X $f.again 2>&1), scalar qx($^X $f 2>&1);
}
my %case = (
    'for, ||='             => 'my @a = (0, 2); for (@a) { $_ ||= 5 } print "@a\n";',
    'for, //='             => 'my @a = (undef, 2); for (@a) { $_ //= 5 } print "@a\n";',
    'for, &&='             => 'my @a = (1, 0); for (@a) { $_ &&= 5 } print "@a\n";',
    'postfix for'          => 'my @a = (0, 2); $_ ||= 5 for @a; print "@a\n";',
    'read after it'        => 'my @a = (0, 2); for (@a) { $_ ||= 5; print "$_;" } print "@a\n";',
    'its value used'       => 'my @a = (0, 2); for (@a) { my $y = ($_ ||= 5); print $y } print "@a\n";',
    'twice'                => 'my @a = (0, 2); for (@a) { $_ &&= 7; $_ ||= 5 } print "@a\n";',
    'after a plain store'  => 'my @a = (0, 2); for (@a) { $_ = 0; $_ ||= 5 } print "@a\n";',
    'in an arm'            => 'my @a = (0, 2); for (@a) { if ($_ < 1) { $_ ||= 5 } } print "@a\n";',
    'over scalars'         => 'my ($p, $q) = (0, 2); for ($p, $q) { $_ ||= 5 } print "$p $q\n";',
    'map'                  => 'my @a = (0, 2); my @b = map { $_ ||= 5; $_ } @a; print "@a @b\n";',
    'grep'                 => 'my @a = (0, 2); my $n = grep { $_ ||= 5 } @a; print "$n @a\n";',
    'a loop in a loop'     => 'my @a = (0, 2); for (1, 2) { for (@a) { $_ ||= 5 } } print "@a\n";',
    'a loop in a sub'      => 'sub g { for (@_) { $_ ||= 5 } } my ($p, $q) = (0, 2); g($p, $q); print "$p $q\n";',
    'no loop'              => '$_ = 0; $_ ||= 5; print "$_\n";',
    'our in a loop'        => 'our $g; for my $i (1, 2) { $g ||= $i } print "$g\n";',
    'our as the iterator'  => 'our $g = 9; my @a = (0, 2); for $g (@a) { $g ||= 5 } print "@a $g\n";',
);
for my $name ( sort keys %case ) {
    my ( $got, $want ) = both( $case{$name} );
    is $got, $want, $name;
}
# (a call on the right may move the list: refused, as `$_ = f() unless $_` is)
{
    my ( $got ) = both('sub f { 5 } my @a = (0, 2); for (@a) { $_ ||= f() } print "@a\n";');
    is $got, 'no wire', 'a call on the right is refused';
}
done_testing;
