# ABOUTME: Compiles many files to wires at once through tools/son-fork-server.pl (B::SoN loaded once),
# ABOUTME: each wire byte-identical to `perl -MO=-q,SoN,OPTS FILE`; says each job's status.
use v5.42.0;
use experimental 'class';

# WHY. Loading perl and B::SoN is ~186 ms of a ~250 ms probe compile; the
# server loads it once and forks per file (docs/memory/
# a-fork-server-unit-is-not-the-main-program.md). The server needs the built
# XS (SoN::ForkServer in FieldInfo.xs): SON_XS names the directory it is in
# (blib/arch; tools/gates.sh builds one). Without it every job is -MO's, as
# before, only run from here.
#
#   my $st = SoN::WireBatch->new( opts => 'json,not_package=SoN', jobs => 4,
#       timeout => 900, stderr => 1 )->compile( [FILE, OUT, CWD, DIR...], ... );
#   $st->{OUT} is the compile's status (`$?`): 0 when the wire was written; a
#   compile killed at the timeout is signal 14. CWD and the DIRs (extra -I,
#   after B::SoN's lib) are optional. With stderr, the compile's stderr is
#   OUT.err. inc => [DIR...] and modules => [MODULE...] are perl's -I and
#   -M, an instrument's (t/lib/ScanAgree.pm), loaded before B::SoN.
#   done => sub ($out, $status) {...} is called as each job ends.
class SoN::WireBatch {
    use File::Temp ();

    my $LIB    = __FILE__ =~ s{/SoN/WireBatch\.pm\z}{}r;
    my $SERVER = "$LIB/../tools/son-fork-server.pl";

    field $opts    :param;
    field $jobs    :param = 1;
    field $timeout :param = undef;
    field $stderr  :param = 0;
    field $inc     :param = [];    # -I dirs after B::SoN's lib (an instrument's)
    field $modules :param = [];    # -M modules, loaded before B::SoN
    field $done    :param = undef; # called (OUT, status) as each job ends

    method compile (@todo) {
        return {} unless @todo;
        # (the jobs go in by a file: written down a pipe they would block the
        # server's answers coming back up the other)
        my $list = File::Temp->new;
        print $list join( "\t", map { $_ // '' } @$_ ), "\n" for @todo;
        close $list;
        my @cmd = ( $^X, $SERVER, '--jobs', $jobs, ( $timeout ? ( '--timeout', $timeout ) : () ),
            ( $stderr ? '--stderr' : () ), map( { ( '-I', $_ ) } $ENV{SON_XS} // (), $LIB, @$inc ), map( { ( '-M', $_ ) } @$modules ), $opts );
        # 4 GB a compile, as every -MO compile of the gates had: a producer
        # that balloons is a missing wire, not a stalled machine.
        open my $from, '-|', 'sh', '-c', 'ulimit -v 4000000; exec "$@" < "$0"', $list->filename, @cmd
            or die "son-fork-server: $!";
        my %status;
        while ( my $line = <$from> ) {
            chomp $line;
            my ( $out, $st ) = split /\t/, $line;
            $status{$out} = $st;
            $done->( $out, $st ) if $done;
        }
        close $from or die "son-fork-server failed: $? $!\n";
        return \%status;
    }
}

1;
