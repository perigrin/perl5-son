# ABOUTME: A foreach over a grep walks the element scalars grep handed on: the grep collects their
# ABOUTME: places where the foreach body may store, over a snapshot where it may move the array.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

# FOUND COMPILING CHALK'S lib/ (Chalk::IR::ReferenceFlow): `for my $n (grep
# {...} $nodes->@*) { ...calls... }` was refused as "a foreach over what a
# call returns as aliases". perl's foreach aliases what grep returned -- the
# element scalars -- so a store into an element by the body (or a call) is
# seen by a later pass, and a shift of the array moves nothing grep pushed.

my $dir = tempdir( CLEANUP => 1 );
sub produce ($src) {
    my $f = "$dir/g" . int( rand 1e9 ) . '.pl';
    open my $fh, '>', $f or die $!; print $fh "use v5.42.0;\n$src"; close $fh;
    my $wire = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    my $err  = do { open my $e, '<', "$dir/err" or die; local $/; <$e> } =~ s/^\S+ syntax OK\n//mr;
    return ( $wire, $err );
}
sub kept ($wire) {
    my $j = eval { Sereal::Decoder->new->decode($wire) } // return;
    my @k;
    for my $m ( values $j->{methods}->%* ) {
        my $ns = $m->{nodes}; my @ns = ref $ns eq 'HASH' ? values %$ns : @$ns;
        my %n = map { $_->{id} => $_ } @ns;
        push @k, map { $n{ $_->{inputs}[1] } }
            grep { $_->{op} eq 'ListAppend' && ( $_->{fields}{collector} // '' ) eq 'grep' } @ns;
    }
    return @k;
}

my %case = (
    'a call storing into a later element' => [ <<'P', "1 9 3\n" ],
my @a = (1, 2, 3); my @o;
sub f { $a[1] = 9 }
for my $x (grep { 1 } @a) { f(); push @o, $x }
print "@o\n";
P
    'a call shifting the array' => [ <<'P', "1 2 3 | \n" ],
my @a = (1, 2, 3); my @o;
sub f { shift @a }
for my $x (grep { 1 } @a) { f(); push @o, $x }
print "@o | @a\n";
P
    'a method run by name over a deref' => [ <<'P', "1 9 3\n" ],
package O { sub new ($c, $v) { bless { v => $v }, $c } sub v ($s) { $s->{v} } sub poke ($s) { $main::r->[1] = O->new(9) } }
our $r = [ O->new(1), O->new(2), O->new(3) ]; my @o; my $m = 'poke';
for my $x ( grep { 1 } $r->@* ) { $x->$m(); push @o, $x->v }
print "@o\n";
P
);
for my $name ( sort keys %case ) {
    my ( $src, $want ) = $case{$name}->@*;
    my ( $wire, $err ) = produce($src);
    is $err, '', "a foreach over a grep, $name: not refused";
    my @k = kept($wire);
    ok @k, '... a grep collector on the wire';
    is [ map { [ $_->{op}, $_->{fields}{place} ? 1 : 0 ] } @k ], [ map { [ 'Subscript', 1 ] } @k ],
        '... each kept element appended as its place';
}

# A ?: OF AN ARRAY AND A GREP (Chalk::IR::ReferenceFlow ADJUST: `$wake->($_)
# for $any ? @subs : grep {...} @subs`): perl's list is the array's element
# scalars or grep's, so the array arm is an AliasList and the grep collects
# places; the foreach walks the merged list, not a copy.
for my $c ( 0, 1 ) {
    my ( $wire, $err ) = produce(qq{my \@a = (1, 2, 3); my \@o; my \$c = $c; sub f { \$a[2] = 7 }\n}
        . q{for my $x ($c ? @a : grep { $_ > 1 } @a) { f(); push @o, $x } print "@o\n";});
    is $err, '', "a foreach over a ?: of an array and a grep (c=$c): not refused";
    is [ map { [ $_->{op}, $_->{fields}{place} ? 1 : 0 ] } kept($wire) ], [ [ 'Subscript', 1 ] ], '... the grep appends places';
    my $j = Sereal::Decoder->new->decode($wire);
    ok scalar( grep { $_->{op} eq 'AliasList' } map { $_->{nodes}->@* } values $j->{methods}->%* ), '... the array arm is an AliasList';
}
{
    my ( $wire, $err ) = produce(q{my @a = (1, 2, 3); my @o; my $c = 1; sub f { $a[2] = 7 } f(), push @o, $_ for $c ? @a : grep { $_ > 1 } @a; print "@o\n";});
    is $err, '', 'the statement-modifier form, over $_: not refused';
    ( $wire, $err ) = produce(q{my @a = (1, 2, 3); my $c = shift(@ARGV) // 0; my $w = sub { $_[0] .= "w" }; $w->($_) for $c ? @a : grep { $_ > 1 } @a; print "@a\n";});
    is $err, '', '... each handed to a code value, which may store it: not refused';
}

# A BODY STORING THROUGH ITS ALIAS stores the element grep handed on: the
# list is its places (round-tripped by a-loop-storing-what-a-grep-or-slice-hands-on-stores-the-element.t).
{
    my ( $wire, $err ) = produce(q{my @a = (1, 2, 3); for my $x (grep { $_ > 1 } @a) { $x *= 10 } print "@a\n";});
    is $err, '', 'a body storing its alias: not refused';
    is [ map { [ $_->{op}, $_->{fields}{place} ? 1 : 0 ] } kept($wire) ], [ [ 'Subscript', 1 ] ], '... the grep appends places';
}

done_testing;
