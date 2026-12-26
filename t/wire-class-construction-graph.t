# ABOUTME: B::SoN builds each class's constructor, K::new, from its MOP (SoN::MOP's protocol):
# ABOUTME: NewObject, a call of the class's field setup (K::__INITFIELDS), ADJUST calls, the object.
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
    die "no JSON emitted for $name: " . `cat $dir/$name.err` unless length $json;
    return Sereal::Decoder->new->decode($json);
}

my $w = wire_for(<<'EOF2', 'k');
class Base { field $id :param; ADJUST { 1 } }
class K :isa(Base) { field $a :param = 2; field $b = $a * 3; field @l; ADJUST { 2 } method b { $b } }
print K->new(id => 1)->b, "\n";
EOF2

is $w->{classes}{K}{constructor}, 'K::new', 'the class record names its constructor';
my $g = $w->{methods}{'K::new'};
ok $g, 'K::new is a graph on the wire' or BAIL_OUT('no K::new');
my @n = $g->{nodes}->@*;
my ($no) = grep { $_->{op} eq 'NewObject' } @n;
ok $no, 'it makes a NewObject';
is $no->{fields}{class_name}, 'K', 'of K';
sub inits ($g) { [ sort map { "$_->{fields}{field_stash}:$_->{fields}{field_index}" } grep { $_->{op} eq 'FieldInit' } $g->{nodes}->@* ] }
sub calls ($g) { [ sort map { $_->{fields}{name} } grep { $_->{op} eq 'Call' && ( $_->{fields}{dispatch_kind} // '' ) eq 'direct' } $g->{nodes}->@* ] }
is_deeply inits($g), [], 'it sets no field itself';
is_deeply calls($g), [ sort 'K::__INITFIELDS', 'Base::__ADJUST_0', 'K::__ADJUST_0' ],
    'it calls the class\'s field setup and each ADJUST by its graph';
# (perl's initfields: one a class, a subclass's calling its parent's)
is $w->{classes}{$_}{init_fields}, "${_}::__INITFIELDS", "the record of $_ names its field setup" for qw(Base K);
my ( $bi, $ki ) = map { $w->{methods}{"${_}::__INITFIELDS"} } qw(Base K);
ok $bi && $ki, 'each is a graph on the wire' or BAIL_OUT('no __INITFIELDS');
is_deeply inits($bi), ['Base:0'], 'the parent\'s sets its own field';
is_deeply inits($ki), [ 'K:1', 'K:2', 'K:3' ], 'the subclass\'s sets its own, by perl\'s fieldix (as FieldAccess)';
is_deeply calls($ki), [ sort 'Base::__INITFIELDS', 'K::__DEFAULT_1', 'K::__DEFAULT_2' ], 'and calls its parent\'s, and each default by its graph';
my ($ret) = grep { $_->{op} eq 'Return' } @n;
ok $ret, 'it returns';

done_testing;
