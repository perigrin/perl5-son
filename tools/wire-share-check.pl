#!/usr/bin/env perl
# ABOUTME: Compiles a sample of the wires a shared wire cache handed out (SoN::WireBatch share => DIR)
# ABOUTME: again, without the cache, as each consumer asked; any wire not byte-identical fails.
use v5.42.0;
use FindBin;
use lib ( $FindBin::Bin =~ s{/tools\z}{}r ) . '/lib';    # (as the gates name it: the path is in the key)
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use Sereal::Encoder ();
use SoN::WireBatch;

# usage: wire-share-check.pl DIR [N] [--jobs J]
#   N hits of DIR/hits at random (default 200), each compiled fresh in
#   its consumer's directory with its options, -I/-M and PERL* environment.
#   A hit whose fresh wire differs is compiled once more: two fresh wires
#   that agree with each other and not with the cache are DIFFER (exit 1); two
#   that disagree are UNSTABLE, the compile's own (chalk's Runtime.pm holds
#   @DynaLoader::dl_librefs addresses), and not the cache's. A hit whose file
#   is gone or changed since (its key is not the recorded one) is GONE.
my ( $dir, $n, $jobs ) = ( undef, 200, 4 );
while (@ARGV) {
    my $a = shift;
    if    ( $a eq '--jobs' ) { $jobs = shift }
    elsif ( !defined $dir )  { $dir  = $a }
    else                     { $n    = $a }
}
die "usage: $0 DIR [N] [--jobs J]\n" unless defined $dir && -d $dir;
my $decoder = Sereal::Decoder->new;
my $encoder = Sereal::Encoder->new( { canonical => 1 } );
my @hits;
if ( open my $h, '<', "$dir/hits" ) { @hits = map { $decoder->decode( pack 'H*', $_ ) } grep {/\S/} map { chomp; $_ } <$h> }
my $seed = $ENV{SHARE_CHECK_SEED} // time;
srand $seed;
my %pick;
my @order = sort { $a->[0] <=> $b->[0] } map { [ rand, $_ ] } @hits;
for (@order) { my $h = $_->[1]; $pick{ $h->{key} } //= $h; last if keys %pick >= $n }
my @sample = values %pick;
my $tmp = tempdir( CLEANUP => 1 );
my %count = map { ( $_ => 0 ) } qw(same unstable differ gone);
my @differ;

sub slurp ($f) { open my $i, '<:raw', $f or return undef; local $/; <$i> }

# fresh(\@hits, $tag) -> { i => wire }: each compiled again, through an empty
# cache of its own (so as a shared compile runs: without PERL5LIB), in groups
# that share a batch.
sub fresh ( $list, $tag ) {
    my %group;
    push $group{ $encoder->encode( [ @{ $list->[$_] }{qw(dir opts inc modules env)} ] ) }->@*, $_ for 0 .. $#$list;
    my %wire;
    my $g_n = 0;
    for my $g ( values %group ) {
        my $h = $list->[ $g->[0] ];
        local %ENV = ( ( map { ( $_ => $ENV{$_} ) } grep { !/\A(?:PERL|LC_|LANG)/ } keys %ENV ), $h->{env}->%* );
        chdir $h->{dir} or die "$h->{dir}: $!";
        my $b = SoN::WireBatch->new( opts => $h->{opts}, inc => $h->{inc}, modules => $h->{modules}, jobs => $jobs,
            share => "$tmp/empty." . $tag . '.' . $g_n++ );
        my @todo;
        for my $i (@$g) {
            my $job = $list->[$i]{job};
            my @rest = $job->@[ 2 .. $#$job ];
            # (the key recomputed here must be the one recorded: the same inputs)
            my $k = $b->share_key( [ $job->[0], 'x', @rest ] );
            push @todo, [ $job->[0], "$tmp/$tag.$i.srl", @rest ] if defined $k && $k eq $list->[$i]{key};
        }
        $b->compile(@todo);
        $wire{$_} = slurp("$tmp/$tag.$_.srl") for @$g;
    }
    chdir $FindBin::Bin;
    return \%wire;
}

my $first = fresh( \@sample, 'a' );
my @again;
for my $i ( 0 .. $#sample ) {
    my $cached = slurp("$dir/$sample[$i]{key}.srl");
    if    ( !defined $first->{$i} || !defined $cached ) { $count{gone}++ }
    elsif ( $first->{$i} eq $cached )                    { $count{same}++ }
    else                                                 { push @again, $i }
}
if (@again) {
    my $second = fresh( [ @sample[@again] ], 'b' );
    for my $j ( 0 .. $#again ) {
        my $i = $again[$j];
        if ( defined $second->{$j} && $second->{$j} eq $first->{$i} ) {
            $count{differ}++;
            push @differ, "$sample[$i]{dir}: $sample[$i]{job}[0] ($sample[$i]{key})";
        }
        else { $count{unstable}++ }
    }
}
say "DIFFER: $_" for @differ;
say sprintf 'SHARE-CHECK hits %d sampled %d same %d unstable %d differ %d gone %d (seed %d)',
    scalar @hits, scalar @sample, @count{qw(same unstable differ gone)}, $seed;
exit( $count{differ} ? 1 : 0 );
