# ABOUTME: `my ($x, $y) = (1, [])` binds each variable to its value: `[...]` and `{...}` are one value each.
# ABOUTME: Taken for a list, they left the variables to be read by name, and after a swap a name meant two values.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::Wire ();

my $dir = tempdir( CLEANUP => 1 );

# values_of($source) -> what each `my $is_N = ...` of it is given: the operation.
sub values_of ( $source, $name ) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "use v5.42;\nsub show { return }\n$source\n";
    close $fh or die "close $file: $!";
    my $bytes = qx{$^X -Ilib -MO=-q,SoN,sereal,package=main $file 2>$dir/$name.err};
    die "no wire for $name" unless length $bytes;
    my $wire = SoN::Wire::by_name( Sereal::Decoder->new->decode($bytes) );
    my @node = ( $wire->{methods}{'main::__PROGRAM__'}{nodes} // [] )->@*;
    my %by   = map { ( $_->{id} => $_ ) } @node;
    my %said;
    for my $store ( grep { $_->{op} eq 'Assign' && !$_->{fields}{targets} } @node ) {
        my ( $to, $given ) = map { $by{$_} } $store->{inputs}->@*;
        $said{$1} = $given->{op} if ( $to->{fields}{symbol} // '' ) =~ /\Ais_([0-9])/;
    }
    return \%said;
}

is_deeply values_of( 'my ($x, $y) = (1, []); show(0, my $is_0 = $x); show(1, my $is_1 = $y);', 'array' ),
    { 0 => 'Constant', 1 => 'ArrayLiteral' }, 'a reference to an array is one value';
is_deeply values_of( 'my ($x, $y) = ({}, 1); show(0, my $is_0 = $x); show(1, my $is_1 = $y);', 'hash' ),
    { 0 => 'HashLiteral', 1 => 'Constant' }, 'so is one to a hash';
is_deeply values_of( 'my ($x, $y) = (1, []); ($x, $y) = ($y, $x); show(0, my $is_0 = $x); show(1, my $is_1 = $y);', 'swap' ),
    { 0 => 'ArrayLiteral', 1 => 'Constant' }, 'after a swap each has the value of the other';
my $flat = values_of( 'my @l = (1, 2); my ($x, $y) = (@l, []); show(0, my $is_0 = $x); show(1, my $is_1 = $y);', 'list' );
isnt $flat->{1}, 'ArrayLiteral', 'an array before it still takes its places';

# (a slice takes a value for each of its keys: what follows it has no position of its own)
isnt values_of( 'my @a = (1, 2); (@a[0, 1], my $x) = (4, 5, 6); show(0, my $is_0 = $x);', 'after-a-slice' )->{0}, 'Constant', 'what follows a slice is not bound by its place';

done_testing;
