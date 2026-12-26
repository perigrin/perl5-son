# ABOUTME: A class's array or hash declared with no default is stamped by its sigil, as one with a default is, so a
# ABOUTME: reference to it is an ArrayRef or a HashRef.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::Wire ();

my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
print $fh q{use v5.42; use experimental 'class'; class R { field @k; field %h; field $s; method kr { \@k } method hr { \%h } method sr { $s } } print scalar R->new->kr->@*, "\n";};
close $fh;
my $w = SoN::Wire::by_name(Sereal::Decoder->new->decode( scalar qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null) ));
my $st = sub ($m, $op) { join ',', map { $_->{stamp} // '' } grep { $_->{op} eq $op } $w->{methods}{"R::$m"}{nodes}->@* };
is $st->( kr => 'FieldAccess' ), 'Array',    'the array';
is $st->( kr => 'Ref' ),         'ArrayRef', 'a reference to it';
is $st->( hr => 'Ref' ),         'HashRef',  'a reference to the hash';
isnt $st->( sr => 'FieldAccess' ), 'Array',  'a scalar field is none';
done_testing;
