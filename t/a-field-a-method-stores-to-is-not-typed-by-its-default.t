# ABOUTME: A field's default types it only when nothing stores to the field: one a method writes, by any way there is,
# ABOUTME: holds any scalar, and a reader of it returns one.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::Wire ();

sub types ( $default, $body ) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; use experimental 'class'; class N { field \$s :reader = $default; method r { return \$s } method w (\$v) { $body; return } }\n",
        qq{my \$b = N->new; \$b->w("x"); print \$b->r, \$b->s, "\\n";\n};
    close $fh;
    my $w = SoN::Wire::by_name(Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null) ));
    return join ' ', map { my $m = $_; map { "$_->{stamp}" } grep { $_->{op} eq 'FieldAccess' } $w->{methods}{"N::$m"}{nodes}->@* } qw(r s);
}

is types( 1, $_ ), 'Scalar Scalar', "= 1, then $_" for
    '$s = $v', '$s .= $v', '$s++', 'my $f = sub { $s = $v }; $f->()', 'my $r = \$s; $r->$* = $v',
    '( $s, my $q ) = ( $v, 2 )', 'for ($s) { $_ = $v }';
is types( 'undef', '$s = $v' ), 'Scalar Scalar',     '= undef, then a store';
is types( '[]',    '$s = $v' ), 'Scalar Scalar',     '= [], then a store';
is types( 1,       'print $s + $v' ), 'Int Int',     '= 1, only read: its default\'s';
is types( '[]',    'push @$s, $v' ), 'ArrayRef ArrayRef', '= [], pushed to: still the array';

# THE PLACE IS NOT CONVERTED: a Coerce of it reads the field at no memory
# version, and leaves the store no field to store to.
for my $body ( 'substr($s, 0, 1) = $v', 'substr($s, 0, 1, $v)' ) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; use experimental 'class'; class N { field \$s = 'ab'; method w (\$v) { $body; return \$s } } print N->new->w('Z'), \"\\n\";\n";
    close $fh;
    my $w = SoN::Wire::by_name(Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null) ));
    my @n = $w->{methods}{'N::w'}{nodes}->@*;
    my %place = map { ( $_->{id} => 1 ) } grep { $_->{op} eq 'FieldAccess' && !defined $_->{mem_in} } @n;
    is scalar( grep { $_->{op} eq 'Coerce' && $place{ $_->{inputs}[0] } } @n ), 0, "$body: the place itself";
}
done_testing;
