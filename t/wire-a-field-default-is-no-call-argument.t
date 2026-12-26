# ABOUTME: `field $n :param = 0` sets the field to one scalar -- the argument, or the default --
# ABOUTME: never to a held list: a class's field setup is a node, and no call reads its value.
use 5.42.0;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::Wire ();

my $dir = tempdir( CLEANUP => 1 );
open my $fh, '>', "$dir/c.pl" or die "open: $!";
print {$fh} <<'PL';
use 5.42.0;
use experimental 'class';
class C { field $n :param = 0; method get { return $n } }
print C->new( n => 10 )->get, "\n";
PL
close $fh;
my $wire = qx{$^X -Ilib -MO=-q,SoN,sereal $dir/c.pl 2>$dir/err};
ok length $wire, 'the class compiles' or diag do { local ( @ARGV, $/ ) = "$dir/err"; <> };
my $nodes = SoN::Wire::by_name(Sereal::Decoder->new->decode($wire))->{methods}{'C::__INITFIELDS'}{nodes};
my %node  = map { $_->{id} => $_ } $nodes->@*;
my ($set) = grep { $_->{op} eq 'FieldInit' } $nodes->@*;
ok $set, 'the setup sets the field';
my $value = $node{ $set->{inputs}[1] };
is $value->{op},    'Phi',    'its value is the argument or the default';
is $value->{stamp}, 'Scalar', '... one scalar, not a list';
is_deeply [ grep { $_->{op} eq 'AliasList' } $nodes->@* ], [], 'nothing is held for a call';

done_testing;
