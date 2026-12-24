# ABOUTME: Loads B::SoN once, then compiles each file it is given in a forked child and writes
# ABOUTME: the wire `perl -MO=-q,SoN,OPTS FILE` would write, byte for byte, without the load cost.
#
# usage: perl tools/son-fork-server.pl [--jobs N] [--timeout S] [--stderr] [-I DIR]... [-M MODULE]... OPTS
#   OPTS is what follows `-MO=-q,SoN,` (e.g. sereal,not_package=SoN,partial);
#   not_package=SoN is assumed: this script's own subs are not the program's.
#   -I DIR as perl's own -I (give them HERE, not to perl: a fallback re-runs
#   them). The XS must be the built one: -I blib/arch.
#   stdin: one job per line, FILE<TAB>OUT[<TAB>CWD[<TAB>DIR...]] -- compile FILE
#   (as named: it is $0 and the first COP's file) in CWD with the extra -I DIRs
#   after ours (chalk: `lib`), and write the wire to OUT.
#   stdout: OUT<TAB>STATUS per job as it finishes; STATUS is perl's exit status
#   (`$?`) of the compile, 0 when the wire was written.
#   --timeout S   a compile (the unit's, or -MO's) still running after S seconds
#                 is killed by SIGALRM: its status is 14, and it is not retried.
#   -M MODULE     loaded before B::SoN, as `perl -MMODULE -MO=...` loads it
#                 (an instrument, t/lib/ScanAgree.pm); the fallback gets it too.
#                 Its CHECK block runs here once, at the server's own start:
#                 what it would do after -MO's compile it pushes onto
#                 @SoN::ForkServer::AFTER_COMPILE (run after each job's), and
#                 $SoN::ForkServer::SERVING says it is here (t/lib/WalkCount.pm).
#   --stderr      each job's stderr goes to OUT.err (the -MO fallback's, when
#                 there is one), not to /dev/null.
#   A fallback runs beside the other jobs, in one of the --jobs slots.
#
# HOW (the child): `do NAME` in void context compiles the file as its own unit
# (no outer lexicals, its own BEGIN/UNITCHECK lists, __DATA__). An @INC hook
# supplies NAME as a UNITCHECK + `#line 1 "FILE"` + the file + a sentinel
# statement. The UNITCHECK runs after the program's own and before any of it
# runs; SoN::ForkServer::adopt_unit (FieldInfo.xs) cuts the sentinel out and
# rebuilds the unit's leaveeval tree as -MO's leave(enter, ...) main program in
# PL_main_root/start/cv; then the program's CHECK blocks run and B::SoN's
# compile callback is called as O's CHECK calls it. Peep is off: B::SoN turned
# it off at load, in the parent. Anything that does not get that far (perl's
# compile errors, exit in a BEGIN, a die, `#!perl -w` switches) is compiled
# again by the real -MO command.

my ( @INC_DIRS, @MODULES, $JOBS, @OPTS, $TIMEOUT, $STDERR );
BEGIN {
    $JOBS = 1;
    while (@ARGV) {
        my $a = shift @ARGV;
        if    ( $a eq '--jobs' ) { $JOBS = shift @ARGV }
        elsif ( $a eq '--timeout' ) { $TIMEOUT = shift @ARGV }
        elsif ( $a eq '--stderr' )  { $STDERR = 1 }
        elsif ( $a eq '-I' )     { push @INC_DIRS, shift @ARGV }
        elsif ( $a =~ /\A-I(.+)/ ) { push @INC_DIRS, $1 }
        elsif ( $a eq '-M' )     { push @MODULES, shift @ARGV }
        elsif ( $a =~ /\A-M(.+)/ ) { push @MODULES, $1 }
        else                       { @OPTS = split /,/, $a }
    }
    unshift @INC, @INC_DIRS;
    $SoN::ForkServer::SERVING = 1;
    require( s{::}{/}gr . '.pm' ) for @MODULES;
    # As O loads it: O.pm in %INC (B::SoN keys its XS-load hook on it), and
    # B::SoN's own BEGIN blocks saved as the program's would be.
    require O;
    require B;
    B::save_BEGINs();
}
use B::SoN ();
use v5.42.0;

package SoN::ForkServer;
our @AFTER_COMPILE;    # (an instrument's report, run after each job's compile: -M above)

my $UNIT = 'son-fork-server-unit';    # (no .pl/.pm: B::SoN follows those in %INC)
my ( $FILE, $OUT, $CWD, @EXTRA );

sub mo_command () {
    my @inc = map {"-I$_"} @INC_DIRS, @EXTRA;
    return ( $^X, @inc, ( map {"-M$_"} @MODULES ), '-MO=-q,' . join( ',', 'SoN', @OPTS ), $FILE );
}

# The unit's source: our UNITCHECK, then the file under its own name from line
# 1, then the sentinel statement (adopt_unit). The sentinel goes before a line
# that is __END__ or __DATA__, past which perl reads no code, and that line's
# marker is remembered: under -MO an __END__ opens main::DATA, in a unit not.
my $SENTINEL = 'son-fork-server-sentinel';
my ( $MARKER, $READ, $LINES, $SWITCHES );    # (bytes and lines of the file the lexer had)
sub inc_hook ( $self, $name ) {
    return unless $name eq $UNIT;
    open my $fh, "<", $FILE or return;
    my $head = "sub SoN::ForkServer::UNITCHECK { SoN::ForkServer::unit_ready() }\n#line 1 \"$FILE\"\n";
    # (the `;` before the #line: perl names the file's last statement, and a
    # sub ending it, at its one token of lookahead -- which must still be in
    # FILE, or a trailing for/while/sub is reported as the sentinel's)
    my $tail = "\n;\n#line 1 \"$SENTINEL\"\n();\n";
    my $done;
    my $filter = sub {
        return 0 if $done;
        if ( !length $_ ) { $_ = $tail; return $done = 1 }
        $READ += length $_;
        # (perl takes switches from a `#!...perl -w` first line of the main
        # program, not of a unit: such a file goes to -MO)
        $SWITCHES = 1 if !$LINES++ && /\A#!.*perl.*\s-/;
        if (/\A__(END|DATA)__\b/) { $MARKER = $1; $_ = $tail . $_; $done = 1 }
        return 1;
    };
    return ( \$head, $fh, $filter );
}

sub unit_ready () {
    @INC = grep { !( ref && $_ == \&inc_hook ) } @INC;
    delete $INC{$UNIT};
    exit_now(9) if $SWITCHES;
    my $hints = adopt_unit( $SENTINEL, $FILE, $LINES // 0 ) // exit_now(7);
    if ( ( $MARKER // '' ) eq 'END' && !( $main::{DATA} && defined fileno $main::{DATA} ) ) {
        # (toke.c yyl_data_handle: the rest of the file, :utf8 under `use utf8`
        # and not `use bytes`. The lexer closed its handle at the marker, as an
        # eval's does: this one is opened where that one stood. By name: a
        # *main::DATA here would make the key in every program.)
        no strict 'refs';
        my $data = \*{'main::DATA'};
        open $data, '<', $FILE and seek $data, $READ, 0 or exit_now(8);
        binmode $data, ':utf8' if ( $hints & 0x00800000 ) && !( $hints & 0x8 );
    }
    run_check_blocks();
    close STDOUT;
    open STDOUT, '>', $OUT or exit_now(2);
    my $ok = eval {
        my $compile = B::SoN::compile(@OPTS);
        local ( $\, $", $, ) = ( undef, ' ', '' );
        $compile->();
        $_->() for @SoN::ForkServer::AFTER_COMPILE;
        1;
    };
    print STDERR $@ unless $ok;
    close STDOUT or $ok = 0;
    exit_now( $ok ? 0 : 3 );
}

# The job's stderr: OUT.err under --stderr, else /dev/null (as the oracle runs it).
sub job_stderr () {
    if    ($STDERR)                         { open STDERR, '>', "$OUT.err" }
    elsif ( !$ENV{SON_FORK_SERVER_STDERR} ) { open STDERR, '>', '/dev/null' }
}

sub child () {
    alarm $TIMEOUT if $TIMEOUT;
    job_stderr();
    chdir $CWD or exit_now(4) if defined $CWD;
    splice @INC, scalar(@INC_DIRS), 0, @EXTRA;
    $0    = $FILE;
    @ARGV = ();
    $?    = 0;
    B::minus_c();
    close STDOUT;
    open STDOUT, '>', \$O::BEGIN_output;    # (-q: what BEGIN prints is not the wire)
    unshift @INC, \&inc_hook;
    forget_main_start();
    run_unit();
    exit_now(5);    # (not compiled: the fallback compiles it)
}

# The unit compiles in package main, in VOID context as -MO's program does: a
# `do` statement is scalar (perl's scalarvoid makes every require so), a sub's
# last statement takes its caller's context.
# (named here: a sub in main would be a key of %main:: the program did not make)
package main { sub SoN::ForkServer::run_unit () { do $UNIT } }

my %running;    # pid => [fallback?, out, file, cwd, extra...]
my $ADOPTS = defined &SoN::ForkServer::adopt_unit;    # (an XS without it: every job is -MO's)

# The fallback: perl's own -MO, whose wire is the answer by definition. It
# runs as a job of its own; the alarm outlives the exec.
sub fallback ($job) {
    ( $FILE, $OUT, $CWD, @EXTRA ) = $job->@*;
    my $kid = fork // die "fork: $!";
    if ( !$kid ) {
        alarm $TIMEOUT if $TIMEOUT;
        open STDOUT, '>', $OUT or exit_now(2);
        job_stderr();
        chdir $CWD or exit_now(4) if defined $CWD;
        exec { $^X } mo_command() or exit_now(6);
    }
    $running{$kid} = [ 1, $job->@* ];
}

sub reap () {
    my $pid = waitpid -1, 0;
    my ( $was_fallback, @job ) = ( delete $running{$pid} // return )->@*;
    my $status = $?;
    my $out    = $job[1];
    if ( !$was_fallback && ( $status != 0 || !-e $out ) && ( $status & 127 ) != 14 ) {
        warn "son-fork-server: $job[0]: the unit gave status $status; -MO compiles it\n" if $ENV{SON_FORK_SERVER_STDERR};
        return fallback( \@job );
    }
    syswrite STDOUT, "$out\t$status\n";
}

# Jobs are read by sysread: a child must not inherit buffered STDIN, which an
# exit in a BEGIN would flush (and seek) under the parent.
my $buf = '';
sub next_line () {
    while ( ( my $nl = index $buf, "\n" ) < 0 ) {
        my $n = sysread STDIN, $buf, 65536, length $buf;
        die "stdin: $!" unless defined $n;
        if ( !$n ) { my $last = $buf; $buf = ''; return length $last ? $last : undef }
    }
    return substr $buf, 0, 1 + index( $buf, "\n" ), '';
}

while ( defined( my $line = next_line() ) ) {
    chomp $line;
    next unless length $line;
    my @job = split /\t/, $line;
    $job[2] = undef if defined $job[2] && !length $job[2];
    reap() while keys %running >= $JOBS;
    if ( !$ADOPTS ) { fallback( \@job ); next }
    my $pid = fork // die "fork: $!";
    if ( !$pid ) {
        ( $FILE, $OUT, $CWD, @EXTRA ) = @job;
        child();
    }
    $running{$pid} = [ 0, @job ];
}
reap() while %running;
