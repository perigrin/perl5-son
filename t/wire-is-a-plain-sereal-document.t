# ABOUTME: The wire is a Sereal v5 document chalk's own decoder can read: uncompressed, canonical,
# ABOUTME: and no value shared but a type, which is one object wherever it is met: no COPY or ALIAS tag.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use Sereal::Encoder ();

my $dir = tempdir( CLEANUP => 1 );

sub wire ( $src, $name ) {
    my $file = "$dir/$name.pl";
    open my $fh, '>:utf8', $file or die "open $file: $!";
    print {$fh} "use 5.42.0;\nuse utf8;\n$src\n";
    close $fh;
    my $out = qx{$^X -Ilib -MO=SoN,sereal,package=main $file 2>$dir/$name.err};
    die "no wire for $name" unless length $out;
    return $out;
}

# every array and hash of $d met twice, by its address (a type is one object: left out)
sub met_twice ( $d, $seen = {} ) {
    return () if !ref $d || $d isa SoN::MOP::Type;
    return $d if $seen->{ builtin::refaddr($d) }++;
    return map { met_twice( $_, $seen ) } ref $d eq 'ARRAY' ? @$d : values %$d;
}

{ open my $o, '>', "$dir/Loaded.pm" or die $!; print $o "package Loaded;\nsub one { 1 }\n1;\n"; close $o }
my %program = (
    numbers  => 'my @n = (0, 15, -16, 300, -300, 1.5, 2**40); print "@n\n";',
    strings  => 'my $s = "caf\x{e9} \x{263a}"; print length($s), "\n";',
    subs     => 'sub f ($x) { $x > 2 ? "big" : undef } print f(3) // "u", "\n";',
    # (a program that loads a module: the encoder is B::SoN's,
    # loaded before the program is, not required once it has run)
    loads    => qq{use lib '$dir'; use Loaded (); print "loaded: ", (\$INC{"Loaded.pm"} ? "yes" : "no"), "\\n";},
    classes  => 'use experimental "class"; class P { field $x :param :reader = 1; method d { $x * 2 } } print P->new(x => 2)->d, "\n";',
);

for my $name ( sort keys %program ) {
    my $sereal = wire( $program{$name}, $name );
    is substr( $sereal, 0, 5 ), "=\xF3rl\x05", "$name: a Sereal v5 document, uncompressed";
    my $data = Sereal::Decoder->new->decode($sereal);
    is $data->{version}, 2, "$name: it decodes";
    is_deeply [ met_twice($data) ], [], "$name: no value is shared";
    is wire( $program{$name}, $name ), $sereal, "$name: the same bytes each time";
}

done_testing;
