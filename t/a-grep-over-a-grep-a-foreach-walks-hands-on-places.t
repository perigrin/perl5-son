# ABOUTME: A grep whose list another place-collecting grep walks collects places too, so a foreach
# ABOUTME: over `grep {...} grep {...} @a` whose body may store aliases each element scalar, as perl.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

# THE DECISION (owner, 2026-12-17): a grep, map or foreach takes its list
# once, as perl's stack does -- a list of the element scalars, not their
# values. A grep a storing foreach walks collected its elements' places
# (_grep_walked_by_a_storing_foreach, t/a-foreach-over-a-grep-walks-its-
# elements.t); a grep under it took values, and the outer grep's list was
# refused ("what a call returns as aliases": WireInvariant::check's
# `$gap->(...) for grep {...} grep {...} ...`).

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
    # (perl prints [1][3][9]: the call stored into an element the walk had not reached)
    'a call storing into a later element' => <<'P',
our @a = (1, undef, 3, 4); our $s = "";
sub g ($v) { $a[3] = 9 if $v == 1; $s .= "[$v]" }
sub t { for my $x (grep { $_ > 0 } grep { defined } @a) { g($x) } }
t(); print "$s\n";
P
    'an unknown call, the inner grep over a deref' => <<'P',
my $s = ""; my $g = sub ($v) { $s .= "[$v]" }; my $f = sub ($v) { $v > 1 };
sub t ($a) { $g->($_) for grep { $f->($_) } grep { defined } @$a }
t([1, undef, 3]); print "$s\n";
P
);
for my $name ( sort keys %case ) {
    my ( $wire, $err ) = produce( $case{$name} );
    is $err, '', "a foreach over a grep over a grep, $name: not refused";
    my @k = kept($wire);
    is scalar(@k), 2, '... both greps on the wire';
    is [ map { [ $_->{op}, $_->{fields}{place} ? 1 : 0 ] } @k ], [ map { [ 'Subscript', 1 ] } @k ],
        '... each kept element appended as its place';
}

done_testing;
