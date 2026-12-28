# ABOUTME: `$k && !defined $d{$k}` reads the hash first in its right arm: the hash is the
# ABOUTME: hash on both paths, so a store after it goes into it, not into a choice of it and undef.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub choices ($src) {
    my $f = "$dir/g.pl";
    open my $fh, '>', $f or die $!; print $fh "use v5.42; use feature 'class'; no warnings;\n$src\n"; close $fh;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $w = eval { Sereal::Decoder->new->decode($wire) } or return 'no wire';
    my %by = map { $_->{id} => $_ } $w->{methods}{'S::go'}{nodes}->@*;
    return join ' ', map { $by{ $_->{inputs}[0] }{op} } grep { $_->{op} eq 'Subscript' } sort { $a->{id} <=> $b->{id} } values %by;
}

for my $test (
    [ 'a while test'   => 'while ( $k && !defined $d{$k} ) { $k = 0 } $d{5} = 1' ],
    [ 'an or\'s value' => 'my $r = $k || $d{x}; $d{x} = 5' ],
    [ 'a // value'     => 'my $r = $k // $d{x}; $d{x} = 5' ],
) {
    my ( $what, $body ) = @$test;
    is choices("class S { field %d; method go (\$k) { $body; return 1 } } S->new->go(0);"), 'FieldAccess FieldAccess', "a hash field, $what";
    is choices("package S; my %d; sub go (\$k) { $body; return 1 } S::go(0);"), 'LexicalAccess LexicalAccess', "a file's hash, $what";
}

done_testing;
