# ABOUTME: `field $x :writer` makes a sub whose one parameter perl names a bare `$`: it is translated,
# ABOUTME: and its value reaches the field.
use v5.42;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
open my $fh, '>', "$dir/p.pl" or die $!;
print $fh <<'P';
use v5.42; use experimental 'class';
class Box { field $x :reader :writer = 1; field $y :writer(put) = 2; }
my $b = Box->new; $b->set_x(3); $b->put(4); print $b->x;
P
close $fh;
my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>$dir/err);
my $said = do { local ( @ARGV, $/ ) = "$dir/err"; <> };
unlike $said, qr/INTERNAL|GAP/, 'nothing is refused' or diag $said;
my $w = Sereal::Decoder->new->decode($wire);
my $m = $w->{methods};
for my $sub (qw(Box::set_x Box::put)) {
    my @n = $m->{$sub}{nodes}->@*;
    is scalar( grep { $_->{op} eq 'Parameter' } @n ), 1, "$sub has its parameter";
    is scalar( grep { $_->{op} eq 'Assign' } @n ),    1, '... and stores it';
    is scalar( $w->{classes}{Box}{method_signatures}{ $sub =~ s{.*:}{}r }{params}->@* ),   1, '... which its signature lists';
}

done_testing;
