# ABOUTME: A sub's first read of a closed-over array, read whole, is at the sub's memory version, as its
# ABOUTME: later reads are: `\@a` beside it makes @a changeable state (audit 16, kb140).
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use lib 'lib';
use SoN::Verify;

my $dir = tempdir( CLEANUP => 1 );
for my $c (
    [ 'wantarray ? @a : \@a', q{my @a = (1, 2, 3); sub g { return wantarray ? @a : \@a } my @l = g(); my $s = g(); print scalar(@l), ref($s), "\n";} ],
    [ 'a hash and its ref',   q{my %h = (a => 1); sub g { return wantarray ? %h : \%h } my @l = g(); print scalar(@l), "\n";} ],
) {
    my ( $name, $src ) = @$c;
    open my $o, '>', "$dir/p.pl" or die $!;
    print $o $src;
    close $o;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>/dev/null) );
    is [ map { "$_->{graph}#$_->{node} $_->{op} $_->{rule}" } SoN::Verify::verify($w)->{violations}->@* ], [], "$name: clean";
}
done_testing;
