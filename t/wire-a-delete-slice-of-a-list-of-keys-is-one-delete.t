# ABOUTME: `delete @h{LIST}` in void context whose keys are a list (an array, a grep) is one
# ABOUTME: Delete of kind hash_slice over the hash and the list; other contexts stay refused by name.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use lib 'lib';

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $out = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    my $err = join( '', <$e> );
    return ( ( eval { Sereal::Decoder->new->decode($out) } // {} ), $err );
}
sub deletes ($w) {
    my $g = $w->{methods}{'main::__PROGRAM__'} // return ();
    return grep { $_->{op} eq 'Delete' } $g->{nodes}->@*;
}

{
    my ( $w, $err ) = wire('use v5.36; my %h = (a => 1, b => 2); my @k = grep { 1 } qw(a); delete @h{@k}; print join(",", keys %h), "\n";');
    unlike $err, qr/GAP/, 'an array of keys translates';
    my @d = deletes($w);
    is scalar(@d), 1, 'one Delete';
    is $d[0]{fields}{kind}, 'hash_slice', 'of kind hash_slice';
    is scalar( $d[0]{inputs}->@* ), 2, 'over the hash and the list';
}
{
    my ( $w, $err ) = wire('use v5.36; my $d = { m => { a => 1 } }; my @g = grep { 1 } keys $d->{m}->%*; delete $d->{m}->@{@g}; print scalar(keys $d->{m}->%*), "\n";');
    unlike $err, qr/GAP/, 'through a reference translates';
    is [ map { $_->{fields}{kind} } deletes($w) ], ['hash_slice'], 'one hash_slice Delete';
}
{
    my ( $w, $err ) = wire('use v5.36; my %h = (a => 1, b => 2); delete @h{qw(a b)}; print scalar(keys %h), "\n";');
    is [ map { $_->{fields}{kind} } deletes($w) ], [ 'hash', 'hash' ], 'constant keys: a Delete each, as before';
}
like( ( wire('use v5.36; my %h = (a => 1); my @k = grep { 1 } qw(a); my @v = delete @h{@k}; print "@v\n";') )[1],
    qr/GAP: a `delete` slice whose keys are a list .* read/, 'its removed values read: refused by name' );
like( ( wire('use v5.36; my @a = (1, 2); my @k = grep { 1 } (0); delete @a[@k]; print "@a\n";') )[1],
    qr/GAP: a `delete` slice whose keys are a list/, 'an array slice: refused by name' );
done_testing;
