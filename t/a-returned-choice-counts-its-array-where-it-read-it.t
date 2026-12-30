# ABOUTME: `return @o ? @o : g($n) ? () : 'no'`: where the arms of a return meet, the array's count, which a scalar
# ABOUTME: caller is given, reads the array at the version the arm read it, not at none.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
open my $out, '>', "$dir/p.pl" or die $!;
print $out <<'SRC';
use v5.42;
sub g ($n) { return $n > 1 }
sub f ($n) { my @o = $n; push @o, 7 if $n; return @o ? @o : g($n) ? () : 'no' }
print f(1);
SRC
close $out;
my $wire  = Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal $dir/p.pl 2>$dir/err) );
my %op    = map { ( $_->{id} => $_ ) } $wire->{methods}{'main::f'}{nodes}->@*;
my @count = grep { $_->{op} eq 'Count' && $op{ $_->{inputs}[0] }{op} eq 'PostfixDeref' } values %op;
is scalar(@count), 1, 'the returned array is counted';
ok defined $count[0]{mem_in}, 'at a version';
is $count[0]{mem_in}, $op{ $count[0]{inputs}[0] }{mem_in}, 'which is the one the array is read at';

done_testing;
