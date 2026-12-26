# ABOUTME: A list builtin (reverse, keys, values, localtime...) among the items of a returned list is
# ABOUTME: called for a list there, and the last item's scalar face its scalar-context value; a lone one is the caller's context's.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# Eighth final audit, R10 (trs166-trs182, tra260 tra660 trc474): an item of
# `return (0, reverse @x)` (or the sub's last list) is in its caller's
# context, perl's op says nothing (want 0); the wire's Call carried no want
# and was stamped one value, and chalk read reverse's joined string.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return ( join( '', <$e> ), $json );
}
# -> (list face's item for the builtin: its want; scalar face's: its want or '-')
sub faces ($json, $name, $builtin) {
    my $w = eval { Sereal::Decoder->new->decode($json) } or return ( 'none', 'none' );
    my %by = map { ( $_->{id} => $_ ) } ( $w->{methods}{$name}{nodes} // [] )->@*;
    my ($ret) = grep { $_->{op} eq 'Return' } values %by or return ( 'none', 'none' );
    my $list = $by{ $ret->{inputs}[0] };
    my ($item) = grep { $_->{op} eq 'Call' && $_->{fields}{name} eq $builtin } map { $by{$_} } $list->{inputs}->@*;
    my $sc = defined $ret->{inputs}[1] ? $by{ $ret->{inputs}[1] } : undef;
    $sc = $by{ $sc->{inputs}[0] } if $sc && $sc->{op} eq 'Coerce';
    return ( $item ? $item->{fields}{want} // 'none' : 'missing',
             $sc && $sc->{op} eq 'Call' ? $sc->{fields}{want} // 'none' : '-' );
}

for my $c (
    [ 'my @x = (1, 2); sub r { return (0, reverse @x) } print join(",", r()), "\n";', 'reverse', 'list', 'scalar' ],
    [ 'my @x = (1, 2); sub r { (0, reverse @x) } print join(",", r()), "\n";',        'reverse', 'list', 'scalar' ],
    [ 'my %x = (k => 1); sub r { return (keys %x, 0) } print join(",", r()), "\n";', 'keys',    'list', '-' ],
    [ 'my %x = (k => 1); sub r { return (0, keys %x) } print join(",", r()), "\n";', 'keys',    'list', 'scalar' ],
) {
    my ( $src, $b, @want ) = @$c;
    my ( $err, $json ) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
    is [ faces( $json, 'main::r', $b ) ], \@want, "the list's item a list, the scalar face a scalar: $src";
}

# R23 (trs364 trl099): a lone caller (localtime, gmtime) as the sub's value
# had one face, the list: chalk's scalar reading of it was its count. It is
# made once, in the caller's context threaded in: one value, `want: caller`
# (docs/research/2026-12-05-list-assign-targets-and-the-caller-s-context.md).
for my $src (
    'package P; sub w { caller() } package main; print scalar(P::w()), "\n";',
    'sub w { localtime(0) } print scalar(w()) =~ /1970/ ? "y" : "n", "\n";',
    'sub w { return gmtime(0) } print scalar(w()) =~ /1970/ ? "y" : "n", "\n";',
) {
    my ( $err, $json ) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
    my $w = Sereal::Decoder->new->decode($json);
    my ($name) = grep { /::w\z/ } keys $w->{methods}->%*;
    my %by = map { ( $_->{id} => $_ ) } $w->{methods}{$name}{nodes}->@*;
    my ($ret) = grep { $_->{op} eq 'Return' } values %by;
    is [ map { $by{$_}{fields}{want} // 'none' } $ret->{inputs}->@* ], ['caller'], "one value, in its caller's context: $src";
}

done_testing;
