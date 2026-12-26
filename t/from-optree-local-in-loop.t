# ABOUTME: `local` inside a loop body restores at the ITERATION boundary, which is what perl does.
# ABOUTME: The body walk models one iteration, so the unstack it stops at is that boundary.

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();

sub translate ($src) {
    my $file = __FILE__ . ".tmp.$$.pl";
    open my $fh, '>', $file or die $!;
    print $fh $src;
    close $fh;
    my $err = qx($^X -Ilib -MO=SoN,sereal,package=main $file 2>&1 >/dev/null);
    my $out = qx($^X -Ilib -MO=SoN,sereal,package=main $file 2>/dev/null);
    unlink $file;
    my $data = eval { Sereal::Decoder->new->decode($out) };
    return ($data ? $data->{methods}{'main::__PROGRAM__'} : undef, $err);
}

# `local` in a loop body restores ONCE PER ITERATION, and that is not a
# problem to be solved -- it is what perl does. Measured:
#
#     our $g = "outer";
#     for my $i (1,2) { print "top:$g "; local $g = "iter"; print "set:$g " }
#     print "| after:$g"
#       perl: top:outer set:iter top:outer set:iter | after:outer
#
# The SECOND iteration reads `outer`, not `iter`: the restore already happened.
# The refusal's stated reason had the semantics backwards -- per-iteration IS
# the correct timing, and the body walk models exactly one iteration, so the
# unstack it already stops at is that boundary.
subtest 'local in a for loop body lowers' => sub {
    my ($g, $err) = translate(<<'SRC');
our $g = "outer";
for my $i (1,2) { local $g = "iter"; }
print "$g\n";
SRC
    unlike $err, qr/GAP:/, 'it is not refused' or diag $err;
    ok defined $g, 'it translates' or return;

    my @ops = map { $_->{op} } $g->{nodes}->@*;
    ok scalar(grep { $_ eq 'Loop' } @ops), 'the loop is in the graph';
};

# THE READ AFTER THE LOOP MUST SEE THE OUTER BINDING. If the restore never
# fires, the print resolves to the localised value and the graph says "iter"
# where perl says "outer" -- a silent miscompile, not a missing optimisation.
subtest 'a read after the loop sees the restored binding' => sub {
    my ($g, $err) = translate(<<'SRC');
our $g = "outer";
for my $i (1,2) { local $g = "iter"; }
print "$g\n";
SRC
    ok defined $g, 'it translates' or return;

    my %by = map { $_->{id} => $_ } $g->{nodes}->@*;
    my ($print) = grep { $_->{op} eq 'Print' } $g->{nodes}->@*;
    ok defined $print, 'the print is in the graph' or return;

    # THE READ IS THROUGH MEMORY, so the question is which STORE its memory
    # version is -- not which Constants its data cone can reach. A package
    # scalar some sub assigns is never value-forwarded (see
    # _package_scalars_written in FromOptree.pm), so the localised store and
    # the restore store are BOTH in the cone, chained one after the other, and
    # only their order says which one the read observes.
    my @queue = $print->{inputs}->@*;
    my %done;
    my $read;
    while (my $id = shift @queue) {
        next if $done{$id}++;
        my $n = $by{$id} or next;
        if ($n->{op} eq 'EntryDef' && ($n->{fields}{symbol} // '') eq 'g') {
            $read = $n;
            last;
        }
        push @queue, $n->{inputs}->@*;
    }
    ok $read, 'the print reads the package scalar' or return;

    # THE STORES IT CAN OBSERVE, through the loop's memory merges: the
    # version is the loop exit's merge, over the header's, whose inputs are
    # the store before the loop and the restore at the end of each pass.
    my (@stores, %seen);
    my @mq = ( $read->{mem_in} // () );
    while (defined(my $m = shift @mq)) {
        next if $seen{$m}++;
        my $n = $by{$m} or next;
        if ($n->{op} eq 'Phi') { push @mq, ($n->{inputs} // [])->@*; next }
        push @stores, $n;
    }
    ok @stores && !grep({ $_->{op} ne 'EntryWrite' } @stores),
        'and reads it at a store' or return;
    # (a restore stores a READ of the scalar at the version before the
    # `local`, since 2026-11-19: the value is what that version stored)
    # Every constant such a value can be: through the read to the store its
    # version is, and through the loop's memory Phi to each store it merges.
    my $value_of;
    $value_of = sub ($id, $seen = {}) {
        my $n = $by{$id} or return '?';
        return () if $seen->{$id}++;                      # round the loop: nothing new
        return $n->{fields}{value} // '?' if $n->{op} eq 'Constant';
        return $value_of->( $n->{mem_in}, $seen ) if $n->{op} eq q(EntryDef) && defined $n->{mem_in};
        # (the restore binds the name back to the saved scalar, a Ref of it
        # read before the `local`, since places-everywhere: its value then)
        return $value_of->( $n->{inputs}[0], $seen ) if $n->{op} eq q(Ref);
        return $value_of->( $n->{inputs}[1], $seen ) if $n->{op} eq 'EntryWrite';
        return map { $value_of->( $_, $seen ) } $n->{inputs}->@* if $n->{op} eq 'Phi';
        return '?';
    };
    my @values = map { $value_of->( $_->{inputs}[1] ) } @stores;
    is [ grep { $_ ne 'outer' } @values ], [],
        'every store it can read is the outer value, none the localised one'
        or diag "read observes: @values";
};

# while and foreach reach the loop-body walker by different routes.
subtest 'local lowers in every loop kind' => sub {
    for my $case (
        ['while',   'our $g=1; my $i=0; while ($i<2) { local $g = $i; $i++; }'],
        ['foreach', 'our $g=1; my @a=(1,2); for my $x (@a) { local $g = $x; }'],
        ['special', 'for my $i (1,2) { local $^W = $i; }'],
    ) {
        my ($name, $src) = $case->@*;
        my (undef, $err) = translate($src);
        unlike $err, qr/GAP:/, "$name: not refused" or diag $err;
    }
    # AN AGGREGATE swaps a fresh one in and binds the old back at the
    # iteration boundary, as the scalar restores there.
    my (undef, $err) = translate('our @a=(1); for my $i (1,2) { local @a = ($i); }');
    unlike $err, qr/GAP:/, 'aggregate: not refused' or diag $err;
};

done_testing;
