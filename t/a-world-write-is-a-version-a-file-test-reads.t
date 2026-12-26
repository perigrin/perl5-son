# ABOUTME: a write to the world (mkdir, unlink, ...) is a memory version, so a
# ABOUTME: later file test or $! read names it and cannot float above it.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

sub nodes_of ($src) {
    my $f = "$dir/g." . int(rand 1e9) . ".pl";
    open my $fh, '>', $f or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null);
    my $w = eval { Sereal::Decoder->new->decode($j) } or return;
    return $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
}

sub calls ( $name, @n ) { grep { $_->{op} eq 'Call' && ( $_->{fields}{name} // '' ) eq $name } @n }

# 1. `mkdir $r unless -d $r; die ... unless -d $r`: perl makes the directory,
# then looks again. The second -d and the $! read named MemStart, the memory
# before the mkdir, so chalk ran both above it and died "No such file".
{
    my @n = nodes_of(q{my $r = "/nonexistent/$$"; mkdir $r unless -d $r; die "no $r: $!\n" unless -d $r; print "ok\n";});
    my ($start) = map { $_->{id} } grep { $_->{op} eq 'MemStart' } @n;
    my ($mk) = calls( 'mkdir', @n );
    ok $mk && $mk->{mem_out}, 'mkdir is a memory version';
    my @d = calls( 'ftdir', @n );
    is scalar(@d), 2, 'two -d reads';
    isnt $d[1]{mem_in}, $start, 'the -d after the mkdir does not read the memory before it';
    my ($err) = grep { $_->{op} eq 'EntryDef' && ( $_->{fields}{symbol} // '' ) eq '!' } @n;
    isnt $err->{mem_in}, $start, '$! after the mkdir does not read the memory before it';
}

# 2. Straight-line: the file test names the unlink before it.
{
    my @n = nodes_of(q{unlink "/nonexistent/x"; print -e "/nonexistent/x" ? 1 : 0, "\n";});
    my ($ul) = calls( 'unlink', @n );
    my ($e)  = calls( 'ftis',   @n );
    ok $ul && $ul->{mem_out}, 'unlink is a memory version';
    is $e->{mem_in}, $ul->{id}, '-e reads the memory after the unlink';
}

done_testing;
