# ABOUTME: Under `use bytes` length's operand is a Coerce to Bytes, and Length itself carries no mark of it.
# ABOUTME: Two constants perl keeps in different ways ("\xe9" flagged or not) are two nodes.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub nodes ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>:raw', $f or die $!;
    print $o $src;
    close $o;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    return Sereal::Decoder->new->decode($wire)->{methods}{'main::__PROGRAM__'}{nodes}->@*;
}
my %by;
my sub of ($id) { return $by{ ref $id ? $id->{id} : $id } }

my @n = nodes('my $s = shift @ARGV; { use bytes; print length($s) } print length($s);');
%by = map { ( $_->{id} => $_ ) } @n;
my @len = grep { $_->{op} eq 'Length' } @n;
is scalar @len, 2, 'both lengths are on the wire';
is [ sort map { of( $_->{inputs}[0] )->{op} } @len ], [ 'Call', 'Coerce' ], 'one of the string, one of its bytes';
my ($c) = grep { $_->{op} eq 'Coerce' && $_->{fields}{to_repr} eq 'Bytes' } @n;
ok $c, 'the conversion is a Coerce to Bytes';
ok !( grep { exists $_->{fields}{bytes} } @len ), 'Length has no bytes field';

@n = nodes(qq{print "\\xe9", "|"; { use utf8; print "\xc3\xa9" }});
is scalar( grep { $_->{op} eq 'Constant' && ( $_->{fields}{value} // '' ) eq "\xe9" } @n ), 2, 'equal strings kept in two ways are two constants';
done_testing;
