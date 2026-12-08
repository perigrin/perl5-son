# ABOUTME: tools/son-fork-server.pl as a batch runner: --timeout kills a compile that runs too long,
# ABOUTME: --stderr keeps each job's stderr in OUT.err, and an -MO fallback does not hold up other jobs.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use FindBin;
use Time::HiRes qw(time);

my $root = "$FindBin::Bin/..";
-e "$root/blib/arch/auto/SoN/SoN.so" or skip_all 'the XS is not built (perl Makefile.PL && make)';
my @inc = ( '-I', "$root/blib/arch", '-I', "$root/lib" );
my $dir = tempdir( CLEANUP => 1 );

sub write_file ( $name, $src ) {
    open my $o, '>', "$dir/$name" or die $!;
    print $o $src;
    close $o;
    return "$dir/$name";
}

# serve(\@server_args, @files) -> ([out, status, seconds since start] in the order they came back)
sub serve ( $args, @files ) {
    my $jobs = write_file( 'jobs.' . rand, join '', map {"$_\t$_.json\n"} @files );
    my $t0   = time;
    open my $from, '-|', "$^X $root/tools/son-fork-server.pl @$args @inc json,not_package=SoN < $jobs" or die $!;
    my @got;
    while ( my $line = <$from> ) {
        chomp $line;
        push @got, [ split( /\t/, $line ), time - $t0 ];
    }
    close $from;
    return @got;
}

# --timeout: a compile that runs past it is killed, and not compiled again by -MO.
{
    my $slow = write_file( 'slow.pl', "BEGIN { sleep 60 }\nprint 1;\n" );
    my ($r) = serve( [ '--timeout', 2 ], $slow );
    ok $r, 'a line back for the slow file';
    is $r->[1] & 127, 14, 'its status is the alarm signal';
    ok $r->[2] < 20, 'and it came back within the limit, not after 60s (and no -MO retry)';
}

# --stderr: what the compile wrote to stderr is OUT.err, from the unit and from the -MO fallback.
{
    my $warns = write_file( 'warns.pl', "BEGIN { warn qq{hello from BEGIN\\n} }\nprint 1;\n" );
    my $bad   = write_file( 'bad.pl',   "print 1 +;\n" );
    my %st = map { $_->[0] => $_->[1] } serve( ['--stderr'], $warns, $bad );
    is $st{"$warns.json"}, 0, 'the warning file compiled';
    like slurp("$warns.json.err"), qr/hello from BEGIN/, 'its stderr is in OUT.err';
    isnt $st{"$bad.json"}, 0, 'the broken file did not';
    like slurp("$bad.json.err"), qr/syntax error/, q(and -MO's stderr says why);
}

# A FALLBACK DOES NOT BLOCK: while -MO compiles one file (a `#!perl -w` file goes
# to -MO; its BEGIN sleeps only there), the other jobs go on.
{
    my $fb = write_file( 'fallback.pl', "#!perl -w\nBEGIN { sleep 6 unless exists \$INC{'son-fork-server-unit'} }\nprint 1;\n" );
    my @fast = map { write_file( "f$_.pl", "print $_;\n" ) } 1 .. 5;
    my @got  = serve( [ '--jobs', 2 ], $fb, @fast );
    is [ map { $_->[1] } @got ], [ (0) x 6 ], 'every file compiled';
    is $got[-1][0], "$fb.json", 'the fallback came back last: the five others did not wait for it';
}

# -M MODULE is loaded before B::SoN, as `perl -MMODULE -MO=...` loads it: an
# instrument that wraps B::SoN's walk reports per job (in OUT.err) what it
# reports under -MO -- as it goes (ScanAgree), or after the compile
# (WalkCount: a CHECK under -MO, @SoN::ForkServer::AFTER_COMPILE here).
for my $m ( [ ScanAgree => qr/^(ITER|SLOTS) / ], [ WalkCount => qr/^(LOOPS|REWALK) / ] ) {
    my ( $mod, $line ) = @$m;
    my @loops = map {"$root/docs/research/son-ir-audit-2026-11-19/probes/$_.pl"} qw(l/lw1 l/lw10 l/lw12);
    my $jobs = write_file( "$mod.jobs", join '', map {"$loops[$_]\t$dir/$mod$_.json\n"} 0 .. $#loops );
    system("$^X $root/tools/son-fork-server.pl --stderr @inc -I $root/t/lib -M $mod json,not_package=SoN < $jobs > /dev/null") == 0 or die;
    for my $i ( 0 .. $#loops ) {
        my $mo  = join '', grep {/$line/} qx($^X -I$root/lib -I$root/t/lib -M$mod -MO=-q,SoN,json,not_package=SoN $loops[$i] 2>&1 >/dev/null);
        my $got = join '', grep {/$line/} split /^/m, slurp("$dir/$mod$i.json.err");
        ok length $mo, "-M$mod reports loops for $loops[$i]";
        is $got, $mo, "and -M $mod in the server reports the same";
    }
}

sub slurp ($f) { open my $i, '<', $f or return ''; local $/; <$i> }

done_testing;
