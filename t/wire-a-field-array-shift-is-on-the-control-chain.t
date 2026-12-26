# ABOUTME: shift/pop of a field array is a memory version on the control chain, as a `my` array's is:
# ABOUTME: a FieldAccess has no sigil, and the array test missed it (audit 16, td35).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Verify;

my $dir = tempdir( CLEANUP => 1 );
for my $c (
    [ 'shift as the value', q{use v5.38; use experimental "class"; class P { field @s = (1); method pp { shift @s } } print P->new->pp, "\n";} ],
    [ 'pop into a my',      q{use v5.38; use experimental "class"; class P { field @s = (1); method pp { my $x = pop @s; $x } } print P->new->pp, "\n";} ],
) {
    my ( $name, $src ) = @$c;
    open my $o, '>', "$dir/p.pl" or die $!;
    print $o $src;
    close $o;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>/dev/null) );
    my @v = map { "$_->{graph}#$_->{node} $_->{op} $_->{rule}" } SoN::Verify::verify($w)->{violations}->@*;
    is \@v, [], "$name: clean";
    my ($call) = grep { $_->{op} eq 'Call' && $_->{fields}{name} =~ /\A(?:shift|pop)\z/ } $w->{methods}{'P::pp'}{nodes}->@*;
    ok defined $call->{control_in}, "$name: on the control chain";
}
done_testing;
