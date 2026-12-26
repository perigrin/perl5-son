#!/usr/bin/env perl
# ABOUTME: Compares two wire caches (tools/wire-verify.pl --wires layout, SOURCE/NAME.srl)
# ABOUTME: file by file and graph by graph; prints what differs, exits 1 when anything does.
use v5.42.0;
use Sereal::Decoder ();
use FindBin;
use lib "$FindBin::Bin/../lib";
use SoN::Wire ();
use Sereal::Encoder ();
use Getopt::Long;

# usage: wire-diff.pl [--quiet] OLD NEW
#   A wire names the file a die is in, and the corpus cases are written to a
#   fresh temporary directory per run, so `/tmp/XXXX/NNN.pl` is compared as
#   `NNN.pl`, and a probe as its path from docs/research. A file missing on one side is a difference; a file empty on both
#   (no wire: the producer refused or died) is not.
#   Prints `SOURCE/NAME: graph G` per differing graph, then a count line.
#   --allow FILE: graphs a v1 bug fix changed on purpose (`GRAPH<TAB>why`, # comments;
#   a third column names the one wire, SOURCE/NAME.srl, a graph is allowed in),
#   printed as `allowed` and not counted.
my ( $quiet, $allow );
GetOptions( quiet => \$quiet, 'allow=s' => \$allow ) && @ARGV == 2 or die "usage: $0 [--quiet] [--allow FILE] OLD NEW\n";
my %allowed;
if ($allow) {
    open my $fh, '<', $allow or die "$allow: $!";
    while (<$fh>) {
        next if /^\s*(?:#|$)/;
        chomp;
        my ( $g, undef, $in ) = split /\t/;
        $allowed{ ( length( $in // '' ) ? "$in " : '' ) . "method $g" } = 1;
    }
}
my ( $old, $new ) = @ARGV;
my $decoder = Sereal::Decoder->new;
my $encoder = Sereal::Encoder->new( { canonical => 1 } );

sub load ($f) {
    return undef unless -s $f;
    open my $fh, '<', $f or die "$f: $!";
    local $/;
    my $w = eval { SoN::Wire::by_name( $decoder->decode(<$fh>) ) } // return { undecodable => 1 };
    return same_place($w);
}

# same_place($value) -- it, with each file name in it the same from any checkout.
# (A value with no path in it is left as it is: a number stays a number.)
sub same_place ($v) {
    return [ map { same_place($_) } @$v ] if ref $v eq 'ARRAY';
    return { map { ( $_ => same_place( $v->{$_} ) ) } keys %$v } if ref $v eq 'HASH';
    return $v unless defined $v && $v =~ m{/};
    $v =~ s{/tmp/[^/"]+/(\d+\.pl)}{$1}g;
    $v =~ s{\A.*/(docs/research/.+\.pl)\z}{$1}s;    # a probe, under whichever checkout
    return $v;
}

sub graphs ($w) {
    return {} unless $w;
    my %g = map { ( "method $_" => $w->{methods}{$_} ) } keys( ( $w->{methods} // {} )->%* );
    my $i = 0;
    $g{ 'phase ' . $i++ } = $_ for ( $w->{phase_blocks} // [] )->@*;
    my %rest = %$w;
    delete @rest{qw(methods phase_blocks)};
    $g{'(top level)'} = \%rest;
    return \%g;
}

my %files;
for my $root ( $old, $new ) {
    $files{ $_ =~ s{^\Q$root\E/}{}r } = 1 for glob "$root/*/*.srl";
}
my ( $n, $differ ) = ( 0, 0 );
for my $f ( sort keys %files ) {
    $n++;
    my ( $a, $b ) = ( load("$old/$f"), load("$new/$f") );
    next if !$a && !$b;
    if ( !$a || !$b ) { $differ++; say "$f: wire only in " . ( $a ? 'OLD' : 'NEW' ) unless $quiet; next }
    my ( $ga, $gb ) = ( graphs($a), graphs($b) );
    my @d = grep {
        !defined $ga->{$_} || !defined $gb->{$_} || $encoder->encode( $ga->{$_} ) ne $encoder->encode( $gb->{$_} )
    } sort( keys %{ { %$ga, %$gb } } );
    if ( my @ok = grep { $allowed{$_} || $allowed{"$f $_"} } @d ) {
        say "$f: graph $_ (allowed)" for $quiet ? () : @ok;
        @d = grep { !$allowed{$_} && !$allowed{"$f $_"} } @d;
    }
    next unless @d;
    $differ++;
    say "$f: graph $_" for $quiet ? () : @d;
}
say "# $differ of $n wires differ";
exit( $differ ? 1 : 0 );
