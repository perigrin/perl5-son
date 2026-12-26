# ABOUTME: A foreach or map over (my $x = SRC), ($x = SRC), ($x .= ...) or (++$x) aliases $x: a store through
# ABOUTME: the alias is $x's where it runs, and a store to $x by name is the alias's (audit 12, V1).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub graph_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    unlink $f; return eval { Sereal::Decoder->new->decode($j) };
}

sub producer_stderr () {
    open my $fh, '<', "$dir/err" or return ''; local $/; return <$fh> =~ s/^\S+ syntax OK\n//mr;
}

# THE DEPARSER IS NO WITNESS: the round trip of a graph with the alias's store
# at the pass's end can print perl's answer. The graph must order them: a read
# of $x after the store through the alias names a memory version the store
# made (walked back along mem_in without crossing a merge).
sub chain_has ($by, $from, $want) {
    for ( my ( $m, $n ) = ( $by->{$from}{mem_in}, 0 ); defined $m && $n < 1000; $m = $by->{$m}{mem_in}, $n++ ) {
        return 1 if $want->( $by->{$m} );
    }
    return 0;
}
sub stored_through_alias ($by, $n) {
    $n->{op} eq 'Assign' && ( $by->{ $n->{inputs}[0] }{op} // '' ) eq 'Subscript';
}
# a read of `$sym` (by name) whose memory follows the alias's store
sub reads_after_alias_store ($src, $name, $sym) {
    my $data = graph_of($src);
    is producer_stderr(), '', "$name: the producer says nothing";
    my $ok = 0;
    for my $m ( values( ( $data // {} )->{methods}->%* ) ) {
        my %by = map { $_->{id} => $_ } $m->{nodes}->@*;
        $ok ||= grep {
            $_->{op} eq 'LexicalAccess' && ( $_->{fields}{symbol} // '' ) eq $sym && !$_->{fields}{place} && defined $_->{mem_in}
                && chain_has( \%by, $_->{id}, sub ($p) { stored_through_alias( \%by, $p ) } )
        } $m->{nodes}->@*;
    }
    ok $ok, "$name: \$$sym is read after the store through the alias";
}

reads_after_alias_store(<<'P', 'kd293, a my iterator', 'x');
for my $e (my $x = $ENV{CHALK_NO_SUCH} // 'ab') { $e .= 'z'; print "$x\n" }
P
reads_after_alias_store(<<'P', 'kd255, an element source', 'x');
my %h = (k => 'ab'); for my $e (my $x = $h{k}) { $e .= 'z'; print "$x " } print "$h{k}\n";
P
reads_after_alias_store(<<'P', 'kd347, the topic', 'x');
my $s = $ENV{CHALK_NO_SUCH} // 'ab'; for (my $x = $s) { s/a/A/; print "$x " } print "$s\n";
P
reads_after_alias_store(<<'P', 'kd412, ($x = SRC)', 'x');
my %h = (k => 'ab'); my $x; for my $e ($x = $h{k}) { $e .= 'z'; if ($x eq 'abz') { print "y\n" } else { print "n\n" } }
P
reads_after_alias_store(<<'P', 'kd404, (++$x)', 'x');
my $x = 1; for my $e (++$x) { $e *= 10; print "$x\n" }
P
reads_after_alias_store(<<'P', 'kd401, a map', 'x');
my %h = (k => 'ab'); my $x; my @o = map { $_ .= 'z'; $x } ($x = $h{k}); print "@o\n";
P

# A `last` AFTER THE STORE THROUGH THE ALIAS keeps it: the memory the loop
# leaves by on that way is the store's (kd321; at the pass's end it was lost).
{
    my $data = graph_of(<<'P');
my %h = (k => 'ab'); my $x; for my $e ($x = $h{k}) { last if $e .= 'z' } print "$x\n";
P
    is producer_stderr(), '', 'kd321, last: the producer says nothing';
    my @n = $data->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by = map { $_->{id} => $_ } @n;
    ok scalar( grep { my $phi = $_; $phi->{op} eq 'Phi' && $phi->{fields}{memory} && defined $by{ $phi->{fields}{region} }{head}
                      && grep { stored_through_alias( \%by, $by{$_} ) } $phi->{inputs}->@* } @n ),
        'kd321, last: the loop is left with the store through the alias';
}

# A STORE BY NAME IS THE ALIAS'S: the iterator read after `$x .= 'y'` is the
# element at a version that store made (kd356).
sub iter_reads_after_name_store ($src, $name) {
    my $data = graph_of($src);
    is producer_stderr(), '', "$name: the producer says nothing";
    my $ok = 0;
    for my $m ( values( ( $data // {} )->{methods}->%* ) ) {
        my %by = map { $_->{id} => $_ } $m->{nodes}->@*;
        $ok ||= grep {
            $_->{op} eq 'Subscript' && ( $_->{fields}{kind} // '' ) eq 'array' && defined $_->{mem_in}
                && chain_has( \%by, $_->{id}, sub ($p) { $p->{op} eq 'Assign'
                    && ( $by{ $p->{inputs}[0] }{op} // '' ) eq 'LexicalAccess' && $by{ $p->{inputs}[0] }{fields}{symbol} eq 'x' } )
        } $m->{nodes}->@*;
    }
    ok $ok, "$name: the iterator is read after the store to \$x by name";
}
iter_reads_after_name_store(<<'P', 'kd356');
my %h = (k => 'ab'); for my $e (my $x = $h{k}) { $x .= 'y'; print "$e " } print "$h{k}\n";
P
iter_reads_after_name_store(<<'P', 'kd408');
my %h = (k => 'ab'); my $x; for my $e ($x = $h{k}) { $x .= 'y'; print "$e\n" }
P

done_testing;
