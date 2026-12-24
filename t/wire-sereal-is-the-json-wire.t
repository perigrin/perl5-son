# ABOUTME: `-MO=SoN,sereal` writes the same wire as `-MO=SoN,json`, encoded as a Sereal v5
# ABOUTME: document: uncompressed, canonical, no shared keys, no deduped strings.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use JSON::PP ();
use Sereal::Decoder ();

my $dir = tempdir( CLEANUP => 1 );

sub wire ( $format, $src, $name ) {
    my $file = "$dir/$name.pl";
    open my $fh, '>:utf8', $file or die "open $file: $!";
    print {$fh} "use 5.42.0;\nuse utf8;\n$src\n";
    close $fh;
    my $out = qx{$^X -Ilib -MO=SoN,$format,package=main $file 2>$dir/$name.err};
    die "no $format wire for $name" unless length $out;
    return $out;
}

# A JSON boolean and a perl boolean are the same truth: compare as 0/1.
sub plain ($d) {
    return [ map { plain($_) } @$d ] if ref $d eq 'ARRAY';
    return { map { ( $_ => plain( $d->{$_} ) ) } keys %$d } if ref $d eq 'HASH';
    return $d ? 1 : 0 if ref $d eq 'JSON::PP::Boolean' || builtin::is_bool($d);
    return $d;
}

{ open my $o, '>', "$dir/Loaded.pm" or die $!; print $o "package Loaded;\nsub one { 1 }\n1;\n"; close $o }
my %program = (
    numbers  => 'my @n = (0, 15, -16, 300, -300, 1.5, 2**40); print "@n\n";',
    strings  => 'my $s = "caf\x{e9} \x{263a}"; print length($s), "\n";',
    subs     => 'sub f ($x) { $x > 2 ? "big" : undef } print f(3) // "u", "\n";',
    # (a program that loads modules of its own: the encoder is B::SoN's,
    # loaded before the program is, not required once it has run)
    loads    => qq{use lib '$dir'; use Loaded (); print "loaded: ", (\$INC{"Loaded.pm"} ? "yes" : "no"), "\\n";},
    classes  => 'use experimental "class"; class P { field $x :param :reader = 1; method d { $x * 2 } } print P->new(x => 2)->d, "\n";',
);

for my $name ( sort keys %program ) {
    my $sereal = wire( 'sereal', $program{$name}, $name );
    my $json   = wire( 'json',   $program{$name}, $name );
    is substr( $sereal, 0, 5 ), "=\xF3rl\x05", "$name: a Sereal v5 document, uncompressed";
    is_deeply plain( Sereal::Decoder->new->decode($sereal) ), plain( JSON::PP->new->utf8->decode($json) ),
        "$name: the same wire";
}

done_testing;
