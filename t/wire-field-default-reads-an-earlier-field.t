# ABOUTME: A field default that reads an earlier field (`field $b = $a * 3`) is a graph of its
# ABOUTME: own whose field reads are the object's, each at its memory version -- not unmodeled.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = tempdir(CLEANUP => 1);

sub wire_for ($src, $name) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "use 5.42.0;\nuse experimental 'class';\n$src\n";
    close $fh;
    my $json = qx{$^X -Ilib -MO=SoN,sereal $file 2>$dir/$name.err};
    die "no JSON emitted for $name" unless length $json;
    return Sereal::Decoder->new->decode($json);
}

# Perl runs a field's default with the earlier fields already set: `$a` in
# `field $b = $a * 3` is this object's. B::SoN said such a default was
# unmodeled, and chalk refused the class.
for my $case (
    [ 'class K { field $a :param = 2; field $b = $a * 3; method b { $b } }', 'scalar', 1, '$a', 'scalar' ],
    [ 'class K { field $l :param = []; field %r = map { ($_ => 1) } $l->@*; method r { %r } }', 'map', 1, '$l', 'list' ],
) {
    my ($src, $name, $ix, $reads, $context) = @$case;
    my $w = wire_for($src, $name);
    my ($f) = grep { $_->{fieldix} == $ix } $w->{classes}{K}{fields}->@*;
    ok !$f->{default_unmodeled}, "$name: the default is modeled";
    ok $f->{has_default}, "$name: the field has its default";
    is $f->{default_context}, $context, "$name: perl runs it in $context context";
    my $g = $w->{methods}{ $f->{default_ref} // '' };
    ok $g, "$name: the default is a graph" or next;
    my @fa = grep { $_->{op} eq 'FieldAccess' } $g->{nodes}->@*;
    ok scalar(@fa), "$name: the default reads $reads, a field";
    ok !( grep { !defined $_->{mem_in} } @fa ), "$name: each field read is at a memory version";
    is_deeply [ map { $_->{fields}{field_index} } @fa ], [ map { 0 } @fa ], "$name: the field read is the earlier one";
}

# A LEXICAL OUTSIDE THE CLASS is no field: refused by name.
{
    ok !eval { wire_for('my $x = 4; class K { field $b = $x; method b { $b } }', 'outer') }, 'a file lexical in a default: no wire';
    like do { local ( @ARGV, $/ ) = "$dir/outer.err"; <> }, qr/GAP: .*a field default the producer does not model \(K \$b\)/, '... refused by name';
}

done_testing;
