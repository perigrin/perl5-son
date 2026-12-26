# ABOUTME: the class section's flags reach the wire as booleans, not as 1 and 0:
# ABOUTME: chalk's loader declared each a boolean.
use 5.42.0;
no warnings 'experimental::builtin';
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $PERL = $^X;
my $dir  = tempdir( CLEANUP => 1 );

# true and 1 compare equal under `==`; is_bool tells them apart. Chalk's loader
# replays this section through its MOP, so a flag arriving as 1 where it
# declared a boolean is a contract change, not a formatting one.
sub wire ( $src, $name, $pkg = 'main' ) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "$src\n";
    close $fh;
    return eval { Sereal::Decoder->new->decode( scalar qx{$PERL -Ilib -MO=SoN,sereal,package=$pkg $file 2>/dev/null} ) };
}

# every value under the key $key, at any depth
sub under ( $key, $d ) {
    return map { under( $key, $_ ) } @$d if ref $d eq 'ARRAY';
    return map { ( $_ eq $key && !ref $d->{$_} ? $d->{$_} : () ), under( $key, $d->{$_} ) } sort keys %$d if ref $d eq 'HASH';
    return ();
}
sub all_boolean ( $d, $key ) {
    my @v = under( $key, $d );
    ok scalar(@v), "$key is on the wire";
    is scalar( grep { !builtin::is_bool($_) } @v ), 0, "... a boolean each time";
}

# Every boolean the model builds lands in the `classes` section, which the
# serializer emits RAW -- there is no _extract_fields pass over it. So these
# flags are the ones a model/encoder decoupling could silently flip to 1/0.
subtest 'a class section flag is a boolean' => sub {
    my $w = wire( <<'SRC', 'flags', 'Point' );
use feature 'class';
no warnings 'experimental::class';
class Point {
    field $x :param = 0;
    field $y :reader = 1;
    method sum { $x }
}
SRC
    ok $w, 'it translates' or return;
    all_boolean( $w->{classes}, $_ ) for qw(is_param has_default is_reader invocant);
};

# uses_args rides on a plain sub rather than a class, so it needs its own
# program to appear at all.
subtest 'uses_args is a boolean' => sub {
    my $w = wire( 'sub f { my $n = shift; return $n } print f(1);',
        'uses-args' );
    ok $w, 'it translates' or return;
    all_boolean( $w->{classes}, 'uses_args' );
};

done_testing;
