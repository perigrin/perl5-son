# ABOUTME: `\$x` is a ScalarRef whatever $x holds, `\@a` an ArrayRef, `\%h` a HashRef: the place the
# ABOUTME: backslash takes types the reference, not the value found there, and not a later pass.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::Wire ();
use File::Temp qw(tempdir);

my $dir = tempdir( CLEANUP => 1 );

for my $c (
    [ '\$u',        'ScalarRef', 'an undef `my`' ],
    [ '\$y',        'ScalarRef', 'a `my` holding an array reference' ],
    [ '\$h',        'ScalarRef', 'a `my` holding a hash reference' ],
    [ '\$c',        'ScalarRef', 'a `my` holding a code reference' ],
    [ '\$o',        'ScalarRef', 'a `my` of no known value' ],
    [ '\$l[0]',     'ScalarRef', 'an element holding an array reference' ],
    [ '\$m{k}',     'ScalarRef', 'a value holding a hash reference' ],
    [ '\$y->[0]',   'ScalarRef', 'an element through a reference' ],
    [ '\$$s',       'ScalarRef', 'a scalar through a reference' ],
    [ '\$main::g',  'ScalarRef', 'a package scalar' ],
    [ '\substr($u, 0, 1)', 'ScalarRef', 'a substr' ],
    [ '\@a',        'ArrayRef',  'a `my` array' ],
    [ '\$y->@*',    'ArrayRef',  'an array through a reference' ],
    [ '\@main::G',  'ArrayRef',  'a package array' ],
    [ '\%m',        'HashRef',   'a `my` hash' ],
    [ '\$h->%*',    'HashRef',   'a hash through a reference' ],
    [ '\&main::f',  'CodeRef',   'a sub' ],
) {
    my ( $expr, $want, $name ) = @$c;
    open my $fh, '>', "$dir/p.pl" or die $!;
    print $fh <<~"SRC";
        my \$u; my \$y = [1]; my \$h = {}; my \$c = sub { 1 }; \$c->(); my \$o = shift \@ARGV; my \$t; my \$s = \\\$t;
        my \@a = (1); my \@l = ([1]); my \%m = (k => {}); sub f { 1 }
        sub keep { \$main::KEPT = \$_[0] } keep($expr);
        SRC
    close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err);
    my $g = SoN::Wire::by_name(Sereal::Decoder->new->decode( $j || '{}' ))->{methods}{'main::__PROGRAM__'} or do { fail "$name: built"; next };
    my %by = map { ( $_->{id} => $_ ) } $g->{nodes}->@*;
    my ($call) = grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq 'main::keep' } values %by;
    my $arg = $call && $by{ ( $call->{inputs} // [] )->[0] // -1 };
    is $arg && "$arg->{op} $arg->{stamp}", "Ref $want", "$expr, $name";
}
done_testing;
