#!/usr/bin/env perl
# ABOUTME: Runs SoN::Verify (the memory-chain rules) over the pvm corpus, the audit's
# ABOUTME: probes and, optionally, chalk's lib; prints counts per rule per source.
use v5.42.0;
use FindBin;
# (B::SoN's lib named without tools/..: its path is in a GAP's text, so in the
# wire, and chalk's wire-verify.t names it so -- the gates share the wires)
use lib( ( $FindBin::Bin =~ s{/tools\z}{}r ) . '/lib', "$FindBin::Bin/lib" );
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use File::Path qw(make_path);
use File::Basename qw(basename);
use Getopt::Long;
use PvmCorpus qw(read_cases);
use SoN::Verify;
use SoN::WireBatch;

# usage: wire-verify.pl [--corpus] [--probes] [--chalk DIR] [--list] [--tsv]
#                       [--wires DIR] [--jobs N]
#   no source named: --corpus --probes.
#   --chalk DIR   a chalk checkout's lib, as one program (its working tree: the
#                 commit is printed, and the numbers are that commit's).
#   --list        every violation, after the counts.
#   --tsv         only `source<TAB>rule<TAB>count` lines -- the format of
#                 t/data/wire-verify-baseline.tsv, which t/wire-verify-ratchet.t
#                 holds `#wires` and `#graphs` to. Rules are sorted; `#wires`
#                 and `#graphs` are the denominators, `#refused` the cases the
#                 producer refused by name, `#dropped` the others with no
#                 wire, `allowed:*` the floating Assigns that are records or
#                 parameter binds. Then one line per violation,
#                 `source<TAB>!<TAB>CASE:GRAPH#NODE<TAB>OP<TAB>RULE<TAB>DETAIL`.
#   A REFUSED PROGRAM (`B::SoN: no wire: N refused`, each GAP named) has no wire
#   and is no fault: named on stderr with its first GAP, counted as #refused.
#   A DROPPED WIRE (the compile timed out, was killed, met an INTERNAL ERROR, or
#   wrote no wire with no refusal) is named and counted as #dropped. Neither is cached: the next run
#   compiles it.
#   --wires DIR   keep each wire as DIR/SOURCE/NAME.srl and reuse one that is
#                 there. A STALE CACHE LIES: empty the directory after any
#                 change to the producer.
#   --jobs N      compile N wires at a time (default 1). The verifying is one
#                 process either way; the compiles are where the time goes.
#                 SON_XS (the built XS's blib/arch) lets the fork server
#                 skip loading B::SoN per wire; without it each is -MO's.
#   SON_WIRE_SHARE=DIR  the gates' shared wire cache (SoN::WireBatch share):
#                 a wire another gate compiled with the same inputs is taken.
my ( $corpus, $probes, $chalk, $list, $tsv, $wires, $jobs );
GetOptions( 'corpus' => \$corpus, 'probes' => \$probes, 'chalk=s' => \$chalk,
    'list' => \$list, 'tsv' => \$tsv, 'wires=s' => \$wires, 'jobs=i' => \$jobs )
    or die "usage: $0 [--corpus] [--probes] [--chalk DIR] [--list] [--tsv] [--wires DIR] [--jobs N]\n";
$jobs //= 1;
$corpus = $probes = 1 unless $corpus || $probes || $chalk;

my $root = "$FindBin::Bin/..";
my $tmp  = tempdir( CLEANUP => 1 );
$wires //= "$tmp/wires";
my $decoder = Sereal::Decoder->new;

sub cache_of ( $source, $name ) { return "$wires/$source/" . ( $name =~ s{[/:]}{__}gr ) . '.srl' }

my %refused;    # cache_of a case the producer refused by name => its first reason

# compile_ahead($source, @cases): put a wire in the cache for each case not
# there yet, $jobs compiles at a time, through the fork server (SoN::WireBatch:
# B::SoN loaded once, each wire -MO's). A chalk module is compiled in its
# checkout with -Ilib.
sub compile_ahead ( $source, @cases ) {
    my @todo = grep { my $c = cache_of( $source, $_->[0] ); !-e $c && !$refused{$c} } @cases or return;
    make_path("$wires/$source");
    # 900 s and 4 GB: a producer that spins or balloons is a missing wire
    # (counted below), not a hung census. (300 s was too few for chalk's
    # Target/LLVM and Lower -- four minutes alone -- beside other jobs.)
    # Each wire goes into the cache as it is written: a run that is killed
    # keeps what it finished.
    my $keep = sub ( $tmp, $rc ) {
        # Dropped: timed out (the alarm), killed, or no wire. A program perl
        # rejects (exit 255) keeps the wire B::SoN wrote of what compiled, as
        # it always did.
        if ( !( $rc & 127 ) && -s $tmp && eval { $decoder->decode( do { local ( @ARGV, $/ ) = $tmp; <> } ); 1 } ) {
            rename $tmp, $tmp =~ s/\.tmp\z//r or die "$tmp: $!";
        }
        else {
            # (a killed compile is a drop, whatever it had printed; so is an
            # INTERNAL ERROR, the producer's crash, which ends as a refusal does)
            my $err = do { local ( @ARGV, $/ ) = "$tmp.err"; <> } // '';
            my ($why) = $err =~ /^B::SoN: (?!no wire)(.*GAP: .*)/m;
            $refused{ $tmp =~ s/\.tmp\z//r } = $why
                if defined $why && !( $rc & 127 ) && $err !~ /^B::SoN: INTERNAL ERROR /m && $err =~ /^B::SoN: no wire: \d+ refused$/m;
            unlink $tmp;
        }
        unlink "$tmp.err";
    };
    SoN::WireBatch->new( opts => 'sereal,not_package=SoN,partial', jobs => $jobs,
        timeout => $ENV{SON_WIRE_TIMEOUT} // 900, share => $ENV{SON_WIRE_SHARE}, stderr => 1, done => $keep )->compile(
        map { my ( $name, $file, $cwd ) = @$_; [ $file, cache_of( $source, $name ) . '.tmp', ( defined $cwd ? ( $cwd, 'lib' ) : () ) ] } @todo );
}

# wire($source, $name) -> the decoded wire of that case from the cache, or undef.
sub wire ( $source, $name, @ ) {
    open my $fh, '<', cache_of( $source, $name ) or return undef;
    local $/;
    return eval { $decoder->decode(<$fh>) };
}

my ( %count, @violations, @sources );

sub run ( $source, @cases ) {    # each case: [name, file, cwd]
    push @sources, $source;
    $count{$source}{$_} = 0 for '#cases', '#wires', '#graphs', '#refused', '#dropped';
    compile_ahead( $source, @cases );
    for my $c (@cases) {
        $count{$source}{'#cases'}++;
        my $w = wire( $source, @$c );
        if ( my $why = $refused{ cache_of( $source, $c->[0] ) } ) {
            $count{$source}{'#refused'}++;
            warn "refused: $source $c->[0] ($why)\n";
            next;
        }
        if ( !$w ) {
            $count{$source}{'#dropped'}++;
            warn "dropped: $source $c->[0] (no wire: the compile timed out, was killed, crashed or wrote none)\n";
            next;
        }
        $count{$source}{'#wires'}++;
        my $r = SoN::Verify::verify($w);
        $count{$source}{'#graphs'} += $r->{graphs};
        $count{$source}{"allowed:$_"} += $r->{allowed}{$_} for keys $r->{allowed}->%*;
        for my $v ( $r->{violations}->@* ) {
            $count{$source}{ $v->{rule} }++;
            push @violations, [ $source, "$c->[0]:$v->{graph}#$v->{node}", @$v{qw(op rule detail)} ];
        }
    }
}

# chalk's lib is compiled FIRST (verified last, as always): the gates' chalk
# wire-verify.t asks for the same wires (SON_WIRE_SHARE), and its big modules
# take minutes each.
my @chalk_cases;
if ($chalk) {
    -d "$chalk/lib" or die "no lib/ under $chalk\n";
    chomp( my $at = $ENV{SON_CHALK_AT} // `git -C '$chalk' rev-parse --short=8 HEAD 2>/dev/null` );
    say "# chalk at $at" unless $tsv;
    chomp( my @mods = `cd '$chalk' && find lib -name '*.pm' | sort` );
    # ONE PROGRAM, as chalk's wire-verify.t has it: chalk is not designed to
    # work a module at a time, and one alone is refused for what the others hold.
    open my $o, '>', "$tmp/chalk-lib.pl" or die $!;
    print $o "use 5.42.0;\n", map( { 'use ' . ( s{^lib/|\.pm$}{}gr =~ s{/}{::}gr ) . " ();\n" } @mods ), qq{print "ok\\n";\n};
    close $o or die $!;
    @chalk_cases = ( [ 'chalk-lib', "$tmp/chalk-lib.pl", $chalk ] );
    compile_ahead( "chalk" => @chalk_cases );
}
if ($corpus) {
    my $i = 0;
    my @cases;
    for my $c ( read_cases("$root/t/corpus/mdtest/pvm") ) {
        my $id = sprintf '%03d', ++$i;
        open my $o, '>', "$tmp/$id.pl" or die $!;
        print $o $c->{src};
        close $o;
        push @cases, [ $id, "$tmp/$id.pl" ];
    }
    run( "corpus" => @cases );
}
if ($probes) {
    my $dir = "$root/docs/research/son-ir-audit-2026-11-19/probes";
    run( "probes" => map { [ $_ =~ s{^\Q$dir\E/|\.pl$}{}gr, $_ ] } sort glob "$dir/*/*.pl" );
}
run( "chalk" => @chalk_cases ) if $chalk;

my %rules = map { $_ => 1 } map { keys %$_ } values %count;
my @rules = sort keys %rules;
if ($tsv) {
    for my $s (@sources) { say join "\t", $s, $_, $count{$s}{$_} // 0 for @rules }
    say join "\t", $_->[0], '!', $_->@[ 1 .. 4 ] for @violations;
    exit 0;
}
printf "%-44s" . ( ' %8s' x @sources ) . "\n", 'rule', @sources;
for my $r (@rules) { printf "%-44s" . ( ' %8d' x @sources ) . "\n", $r, map { $count{$_}{$r} // 0 } @sources }
if ($list) {
    say '';
    say join "\t", @$_ for @violations;
}
