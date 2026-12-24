# ABOUTME: Compiles many files to wires at once through tools/son-fork-server.pl (B::SoN loaded once),
# ABOUTME: each wire byte-identical to `perl -MO=-q,SoN,OPTS FILE`; says each job's status.
use v5.42.0;
use experimental 'class';

# WHY. Loading perl and B::SoN is ~186 ms of a ~250 ms probe compile; the
# server loads it once and forks per file (docs/memory/
# a-fork-server-unit-is-not-the-main-program.md). The server needs the built
# XS (SoN::ForkServer in FieldInfo.xs): blib/arch beside B::SoN, or the
# directory SON_XS names (tools/gates.sh builds one). None built, or one older
# than its C, is an error. SON_XS='' asks for the slow way: every job is -MO's.
#
#   my $st = SoN::WireBatch->new( opts => 'sereal,not_package=SoN', jobs => 4,
#       timeout => 900, stderr => 1 )->compile( [FILE, OUT, CWD, DIR...], ... );
#   $st->{OUT} is the compile's status (`$?`): 0 when the wire was written; a
#   compile killed at the timeout is signal 14. CWD and the DIRs (extra -I,
#   after B::SoN's lib) are optional. With stderr, the compile's stderr is
#   OUT.err. inc => [DIR...] and modules => [MODULE...] are perl's -I and
#   -M, an instrument's (t/lib/ScanAgree.pm), loaded before B::SoN.
#   done => sub ($out, $status) {...} is called as each job ends.
#
# share => DIR: ONE COMPILE PER DISTINCT INPUT, across every batch (and
# process) given the same DIR -- the gates' probes, ratchet and chalk's
# wire-verify.t (docs/memory/one-wire-cache-keyed-on-every-input.md). A job
# whose key is in DIR is not compiled: its wire (and stderr) is copied to OUT,
# status 0. The key (share_key) is everything that can change the bytes: the
# producer (every file of B::SoN's lib, the server, the XS, the perl), the
# options, the -M modules, the -I dirs in order, the directory compiled in,
# the file's path as given and its bytes, and the PERL*/locale environment.
# Only a compile that ended 0 is kept. A shared compile runs without
# PERL5LIB (prove's lib dirs, different in every consumer): its -I list is
# what the batch is given. Each hit is a line of DIR/hits, which
# tools/wire-share-check.pl compiles again from a sample and compares.
class SoN::WireBatch {
    use File::Temp ();
    use File::Copy ();
    use File::Path ();
    use Cwd ();
    use Digest::SHA ();
    use Sereal::Encoder ();

    my $LIB    = __FILE__ =~ s{/SoN/WireBatch\.pm\z}{}r;
    my ($ROOT) = grep { -e "$_/tools/son-fork-server.pl" } "$LIB/..", "$LIB/../..";    # (lib, or blib/lib)
    $ROOT //= "$LIB/..";
    my $SERVER = "$ROOT/tools/son-fork-server.pl";
    my $SEREAL = Sereal::Encoder->new( { canonical => 1 } );

    field $opts    :param;
    field $jobs    :param = 1;
    field $timeout :param = undef;
    field $stderr  :param = 0;
    field $inc     :param = [];    # -I dirs after B::SoN's lib (an instrument's)
    field $modules :param = [];    # -M modules, loaded before B::SoN
    field $done    :param = undef; # called (OUT, status) as each job ends
    field $share   :param = undef; # a wire cache shared by every batch given it

    # xs_dir() -> the built XS's directory, or undef where SON_XS is empty.
    sub xs_dir () {
        return length $ENV{SON_XS} ? $ENV{SON_XS} : undef if defined $ENV{SON_XS};
        my $so    = "$ROOT/blib/arch/auto/SoN/SoN.so";
        my $build = "(cd $ROOT; perl Makefile.PL && make), or SON_XS='' for the slow way, B::SoN loaded for every file\n";
        die "SoN::WireBatch: no built XS at $so: $build" unless -e $so;
        for my $c ( glob "$ROOT/*.{c,h,xs}" ) {
            die "SoN::WireBatch: $so is older than " . ( $c =~ s{.*/}{}r ) . ": $build" if ( stat $c )[9] > ( stat $so )[9];
        }
        return Cwd::abs_path("$ROOT/blib/arch");
    }

    my $producer;    # (B::SoN's content: one digest per process)
    sub producer_id () {
        return $producer //= do {
            my $d = Digest::SHA->new(256);
            my @f;
            my $walk;
            $walk = sub ($p) {
                if ( -d $p ) { opendir my $dh, $p or die "$p: $!"; $walk->("$p/$_") for sort grep { !/\A\./ } readdir $dh }
                else         { push @f, $p }
            };
            $walk->($LIB);
            push @f, $SERVER, map( { "$_/auto/SoN/SoN.so" } xs_dir() // () ), $^X;
            for my $f (@f) { $d->add( "$f\0", -e $f ? () : 'missing' ); $d->addfile( $f, 'b' ) if -f $f }
            $d->add("$^V");
            $d->hexdigest;
        };
    }

    # share_env() -> the environment a compile reads that is in the key (perl's
    # and the locale's; not PERL5LIB, which a shared compile runs without).
    sub share_env () { return { map { ( $_ => $ENV{$_} ) } grep { /\A(?:PERL|LC_|LANG)/ && $_ ne 'PERL5LIB' } keys %ENV } }

    # share_key([FILE, OUT, CWD, DIR...]) -> hex, or undef when FILE cannot be read.
    method share_key ($job) {
        my ( $file, undef, $cwd, @extra ) = @$job;
        my $dir = Cwd::getcwd();
        $dir = Cwd::abs_path( $cwd =~ m{\A/} ? $cwd : "$dir/$cwd" ) // return undef if defined $cwd && length $cwd;
        my $path = $file =~ m{\A/} ? $file : "$dir/$file";
        open my $fh, '<:raw', $path or return undef;
        my $bytes = Digest::SHA->new(256)->addfile($fh)->hexdigest;
        return Digest::SHA::sha256_hex( $SEREAL->encode( {
            producer => producer_id(), opts => $opts, modules => $modules,
            inc => [ xs_dir() // (), $LIB, @$inc, @extra ], dir => $dir, file => $file, bytes => $bytes, env => share_env() } ) );
    }

    method compile (@todo) {
        return {} unless @todo;
        my ( %status, %key );
        if ( defined $share ) {
            File::Path::make_path($share);
            my @miss;
            for my $job (@todo) {
                my $k = $self->share_key($job);
                my $out = $job->[1];
                if ( defined $k && -e "$share/$k.srl" ) {
                    File::Copy::copy( "$share/$k.srl", $out ) or die "$out: $!";
                    File::Copy::copy( "$share/$k.err", "$out.err" ) or die "$out.err: $!" if $stderr;
                    $self->hit( $k, $job );
                    $status{$out} = 0;
                    $done->( $out, 0 ) if $done;
                    next;
                }
                $key{$out} = $k if defined $k;
                push @miss, $job;
            }
            @todo = @miss or return \%status;
        }
        # (the jobs go in by a file: written down a pipe they would block the
        # server's answers coming back up the other)
        my $list = File::Temp->new;
        print $list join( "\t", map { $_ // '' } @$_ ), "\n" for @todo;
        close $list;
        my $err = $stderr || defined $share;
        my @cmd = ( $^X, $SERVER, '--jobs', $jobs, ( $timeout ? ( '--timeout', $timeout ) : () ),
            ( $err ? '--stderr' : () ), map( { ( '-I', $_ ) } xs_dir() // (), $LIB, @$inc ), map( { ( '-M', $_ ) } @$modules ), $opts );
        delete local $ENV{PERL5LIB} if defined $share;
        # 4 GB a compile, as every -MO compile of the gates had: a producer
        # that balloons is a missing wire, not a stalled machine.
        open my $from, '-|', 'sh', '-c', 'ulimit -v 4000000; exec "$@" < "$0"', $list->filename, @cmd
            or die "son-fork-server: $!";
        while ( my $line = <$from> ) {
            chomp $line;
            my ( $out, $st ) = split /\t/, $line;
            $status{$out} = $st;
            $self->keep( $key{$out}, $out ) if defined $key{$out} && $st == 0 && -e $out;
            unlink "$out.err" if $err && !$stderr;
            $done->( $out, $st ) if $done;
        }
        close $from or die "son-fork-server failed: $? $!\n";
        return \%status;
    }

    # keep(key, OUT): the wire and its stderr into the cache, the stderr first
    # (a .srl there has its .err), each by a rename.
    method keep ( $k, $out ) {
        for my $x ( 'err', 'srl' ) {
            my $from = $x eq 'srl' ? $out : "$out.err";
            my $tmp  = "$share/$k.$x.tmp$$";
            File::Copy::copy( $from, $tmp ) or ( $x eq 'err' ? do { open my $e, '>', $tmp or die "$tmp: $!" } : die "$tmp: $!" );
            rename $tmp, "$share/$k.$x" or die "$share/$k.$x: $!";
        }
    }

    # hit(key, job): what was asked, for tools/wire-share-check.pl to compile again.
    method hit ( $k, $job ) {
        my $line = unpack( 'H*', $SEREAL->encode( { key => $k, dir => Cwd::getcwd(), opts => $opts, inc => $inc, modules => $modules,
            job => [ $job->[0], undef, $job->@[ 2 .. $#$job ] ], env => share_env() } ) ) . "\n";
        open my $h, '>>', "$share/hits" or die "$share/hits: $!";
        syswrite $h, $line;    # (one write, O_APPEND: lines from many processes do not mix)
        close $h;
    }
}

1;
