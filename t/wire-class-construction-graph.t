# ABOUTME: B::SoN builds each class's constructor, K::new, from its MOP (SoN::MOP's protocol):
# ABOUTME: NewObject, a FieldInit per field in order (param or initializer), ADJUST calls, the object.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use JSON::PP;

my $dir = tempdir(CLEANUP => 1);

sub wire_for ($src, $name) {
    my $file = "$dir/$name.pl";
    open my $fh, '>', $file or die "open $file: $!";
    print {$fh} "use 5.42.0;\nuse experimental 'class';\n$src\n";
    close $fh;
    my $json = qx{$^X -Ilib -MO=SoN,json $file 2>$dir/$name.err};
    die "no JSON emitted for $name: " . `cat $dir/$name.err` unless length $json;
    return JSON::PP->new->decode($json);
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
my @fi = map { "$_->{fields}{field_stash}:$_->{fields}{field_index}" } grep { $_->{op} eq 'FieldInit' } @n;
is_deeply [ sort @fi ], [ sort 'Base:0', 'K:1', 'K:2', 'K:3' ], 'a FieldInit for each field of the chain, by perl\'s fieldix (as FieldAccess)';
my @calls = sort map { $_->{fields}{name} } grep { $_->{op} eq 'Call' && ( $_->{fields}{dispatch_kind} // '' ) eq 'direct' } @n;
is_deeply [ grep { /__(?:DEFAULT|ADJUST)_/ } @calls ],
    [ sort 'K::__DEFAULT_1', 'K::__DEFAULT_2', 'Base::__ADJUST_0', 'K::__ADJUST_0' ],
    'it calls each default and each ADJUST by its graph';
my ($ret) = grep { $_->{op} eq 'Return' } @n;
ok $ret, 'it returns';

done_testing;
