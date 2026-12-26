# ABOUTME: A sub one of whose exits is a call of a callee not known is built: the call runs in the
# ABOUTME: sub's caller's context (`want: caller`), whatever the exits beside it are.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp ();
use Sereal::Decoder ();
use SoN::MOP::Type ();

my $dir = File::Temp->newdir;
my sub graph_of ($name, $text) {
    open my $h, '>', "$dir/p.pl" or die $!;
    print $h "use v5.36;\n$text";
    close $h;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $dir/p.pl 2>/dev/null) );
    return ( $w->{methods}{$name}, $w->{refused}{$name} );
}
my sub calls ($g) { return grep { $_->{op} eq 'Call' && $_->{fields}{dispatch_kind} ne 'builtin' } $g->{nodes}->@* }

my %exits = (
    '`()`'                => 'return if $k;',
    'one value'           => 'return 9 if $k;',
    'a list'              => 'return ( 4, 5 ) if $k;',
    'an array'            => 'our @g = ( 4, 5 ); return @g if $k;',
    '`()` and one value'  => 'return if $k == 1; return 9 if $k;',
);
for my $beside ( sort keys %exits ) {
    my ( $g, $gap ) = graph_of( 'main::f', "sub f (\$k, \$c) { $exits{$beside} \$c->() } my \@x = f( 0, sub { ( 1, 2 ) } );" );
    ok $g, "a code value's call beside $beside is built" or do { diag $gap; next };
    is_deeply [ map { $_->{fields}{want} } calls($g) ], ['caller'], '... and made in the caller\'s context';
}

# (chalk's MOP::Class::find_method)
my ( $g, $gap ) = graph_of( 'C::find', <<'PERL' );
package C {
    sub new ( $c, $n, $p ) { bless { n => $n, p => $p }, $c }
    sub find ( $s, $w ) {
        return $s if $s->{n} eq $w;
        if ( defined $s->{p} ) { return $s->{p}->find($w) }
        return;
    }
}
my $r = C->new( 'a', undef )->find('a');
PERL
ok $g, "a method's call beside one value and `()` is built" or diag $gap;
# (beside `()` the sub's value has one face: `()` is undef to a scalar by its kind)
my ($ret) = grep { $_->{op} eq 'Return' } ( $g // {} )->{nodes}->@*;
is scalar( ( $ret->{inputs} // [] )->@* ), 1, '... with one face';

done_testing;
