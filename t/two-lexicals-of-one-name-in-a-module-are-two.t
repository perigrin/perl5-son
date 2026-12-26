# ABOUTME: Two file lexicals of one name in a used module are two variables, as in the program: each sub of the
# ABOUTME: module names the one it closes over, and the module's own statements store both.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp ();

my $dir = File::Temp->newdir;
my sub put ($name, $src) { open my $h, '>', "$dir/$name" or die $!; print $h $src; close $h }
put('UtTwo.pm', "package UtTwo; use v5.42; { my \$x = 1; sub f { \$x } } { my \$x = 2; sub g { \$x } } 1;\n");
put('p.pl', "use v5.42; use UtTwo; print UtTwo::f(), UtTwo::g(), qq(\\n);\n");
my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -I$dir -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err) );
my sub vars ($g) {
    my %s = map { ( "$_->{fields}{symbol} " . ( $_->{fields}{file} =~ s{.*/}{}r ) => 1 ) } grep { $_->{op} eq 'LexicalAccess' } ( $g->{nodes} // [] )->@*;
    return join ', ', sort keys %s;
}
is vars( $w->{methods}{'UtTwo::f'} ), 'x UtTwo.pm',    'the first $x';
is vars( $w->{methods}{'UtTwo::g'} ), 'x__2 UtTwo.pm', 'the second';
is [ grep { length } map { vars($_) } $w->{phase_blocks}->@* ], ['x UtTwo.pm, x__2 UtTwo.pm'], "the module's statements store both";
done_testing;
