# ABOUTME: The pre-scan's facts equal what the walk finds, over the corpus and the probes: the foreach
# ABOUTME: iterator's write and the slots a loop body rebinds, both ways (audit 2, risk 4 and item 3).
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'tools/lib';
use PvmCorpus qw(read_cases);
use SoN::WireBatch;

# WHY. A loop's header decides from the ops, before the body is walked, which
# slots the body rebinds and whether it writes the foreach iterator (Braun,
# with a pre-scan Braun does not need). A fact the walk finds and the scan did
# not is refused by name where it is found (t/loop-body-is-walked-once.t makes
# each scan miss). This holds the two answers EQUAL on every loop of the
# corpus and the probes (t/lib/ScanAgree.pm): a miss the walk refuses is a
# probe's REFUSED, an answer the scan gave that the walk did not need is a
# Phi or a pin built for nothing -- either is a scan that is not the walk's
# rule, and is listed here by name.
#
# shortcut: two facts, not four -- a Phi's stamp and an aggregate written
# after a flattening read are refused where the walk meets them, and not
# compared here; upgrade when one is found disagreeing.

# THE DISAGREEMENTS THERE ARE, each by name (any other fails). All but one
# are the scan's safe side -- a Phi for a slot the body may rebind and, on
# this program, does not; forwarded at the sealing, it is the value before
# the loop again (_braun_seal) -- where the scan reads an op as a write the
# walk does not make one: `$#a = 0` (the array resized, the binding kept), an
# inner `while` or foreach over the slot, a list assign of the iterator, a
# grep over the slot. (Corpus 159's `@p[1 .. $#p]` was one until the scan
# learned that a list-context range keeps no flip-flop state.) The one the
# walk found and the scan did not, z/ps12 (an
# s/// in a postfix `if` on the iterator), is refused by name where it is
# found (_check_writes) -- the audit's own probe of it.
# Since audit 8 (f8-a made a list assign a place to alias): a foreach, map or
# grep over `(($x, $y) = (7, 8))` whose body writes $x, the scan reading the
# list assign as a rebinding (t/trk0626, v/vo75-77); and `tr/a//` on $_ in a
# map, a count the scan reads as a write of the iterator (t/trm30). Both safe.
# Since audit 14's probes: kf132, an inner `for 1` over a 4-arg substr of the
# outer iterator, its slot read as rebound by the inner loop (safe, as lw22).
# Since audit 15's probes: kg146, `sprintf("ab" x $i . "%n", $x)` in a loop,
# a slot the scan says written and the walk does not (safe; the same at 4269aae8).
# Found by the whole sweep of 2026-12-28, the same on pu at 4ff9b607: 123 and
# al/e08, a write the scan sees and the walk does not (123 is safe); kf316, the other
# way round, in a program B::SoN refuses by name.
# The same sweep's other seven, also the same on pu (all safe): lp28, l20, q08, ue103, vj71,
# vt24 and yf05, a slot the scan says written that the walk does not rebind.
# NOT SAFE, on pu too: al/e08 and z/ps18-20, `$_ ||= 5` (&&=, //=) of a loop's topic. The scan is right,
# and the walk loses the write: a silent wrong answer. Fixed on the branch scope-drop.
my %known = (
    '123.pl'      => ['SLOTS ? missed=- extra=7'],
    'a/aun38.pl' => ['SLOTS ? missed=- extra=1,2'],
    'al/e08.pl'   => ['ITER ? $main::_ scan=1 walk=0'],
    'kf/kf132.pl' => ['SLOTS ? missed=- extra=3'],
    'kf/kf316.pl' => ['ITER ? 3 scan=0 walk=1'],
    'kg/kg146.pl' => ['SLOTS ? missed=- extra=1'],
    'l/lw22.pl'  => ['SLOTS ? missed=- extra=1'],
    'l/lw31.pl'  => ['SLOTS ? missed=- extra=1'],
    'l/lw35.pl'  => ['SLOTS ? missed=- extra=1'],
    'p/lp28.pl'  => ['SLOTS ? missed=- extra=4'],
    'r/l13.pl'   => ['SLOTS ? missed=- extra=1'],
    'r/l20.pl'  => ['SLOTS ? missed=- extra=4'],
    'r/q08.pl'  => ['SLOTS ? missed=- extra=1'],
    't/trk0626.pl' => ['SLOTS ? missed=- extra=1'],
    't/trm30.pl'   => ['ITER ? $main::_ scan=1 walk=0'],
    'u/ue103.pl'  => ['SLOTS ? missed=- extra=4'],
    'v/vj71.pl'  => ['SLOTS ? missed=- extra=3'],
    'v/vo75.pl'   => ['SLOTS ? missed=- extra=1'],
    'v/vo76.pl'   => ['SLOTS ? missed=- extra=1'],
    'v/vo77.pl'   => ['SLOTS ? missed=- extra=1'],
    'v/vt24.pl'  => ['SLOTS ? missed=- extra=2'],
    'y/yf05.pl'  => ['SLOTS ? missed=- extra=3'],
    'z/pa65.pl'  => ['SLOTS ? missed=- extra=3'],
    'z/ps12.pl'  => ['ITER ? 3 scan=0 walk=1'],
    'z/ps18.pl'  => ['ITER ? $main::_ scan=1 walk=0'],
    'z/ps19.pl'  => ['ITER ? $main::_ scan=1 walk=0'],
    'z/ps20.pl'  => ['ITER ? $main::_ scan=1 walk=0'],
    'z/ps32.pl'  => ['SLOTS ? missed=- extra=1'],
    'z/qf05.pl'  => ['SLOTS ? missed=- extra=3'],
);

SKIP: {
    skip 'SON_SCAN_AGREE_QUICK set', 5 if $ENV{SON_SCAN_AGREE_QUICK};
    my $dir = tempdir( CLEANUP => 1 );
    my @files;
    my $i = 0;
    for my $c ( read_cases('t/corpus/mdtest/pvm') ) {
        my $f = sprintf '%s/%03d.pl', $dir, ++$i;
        open my $o, '>', $f or die $!;
        print $o $c->{src};
        close $o;
        push @files, $f;
    }
    push @files, sort glob 'docs/research/son-ir-audit-2026-11-19/probes/*/*.pl';
    # (through the fork server: B::SoN, WalkCount and ScanAgree loaded once, a
    # forked child per file, each -MO's compile; their reports are OUT.err)
    my %out = map { $files[$_] => "$dir/w$_.srl" } 0 .. $#files;
    my $st  = SoN::WireBatch->new( opts => 'sereal,not_package=SoN', jobs => $ENV{SON_SCAN_AGREE_JOBS} // 4,
        timeout => 900, stderr => 1, inc => ['t/lib'], modules => [qw(WalkCount ScanAgree)] )->compile( map { [ $_, $out{$_} ] } @files );
    my ( @differ, $loops, @rewalk, $walked );
    my $ran = grep { defined $st->{ $out{$_} } } @files;
    for my $f (@files) {
        open my $fh, '<', "$out{$f}.err" or next;
        my $name = $f =~ s{\A\Q$dir\E/|\Adocs/research/son-ir-audit-2026-11-19/probes/}{}r;
        while (<$fh>) {
            chomp;
            $walked += $1 if /^LOOPS (\d+)/;
            push @rewalk, "$name: $_" if /^REWALK /;
            next unless /^(ITER|SLOTS) /;
            $loops++;
            push @differ, "$name: $_" if /^ITER \S+ \S+ scan=(\d) walk=(\d)/ && $1 != $2
                || /^SLOTS \S+ missed=(\S+) extra=(\S+)/ && ( $1 ne '-' || $2 ne '-' );
        }
        close $fh;
        unlink $out{$f}, "$out{$f}.err";
    }
    is $ran, scalar @files, 'every corpus case and probe was compiled';
    cmp_ok $loops // 0, '>=', 1000, 'and their loops were compared (the instrument ran)';
    is [ sort @differ ], [ sort map { my $f = $_; map { "$f: $_" } $known{$f}->@* } keys %known ], 'the pre-scan said what the walk found';
    # (t/loop-body-is-walked-once.t's sweep, in this same compile: WalkCount
    # reports a loop body walked twice in one process -- a sub walked twice)
    cmp_ok $walked // 0, '>=', 1000, 'loop bodies were counted (WalkCount ran)';
    is \@rewalk, [], 'no loop body was walked twice';
}

done_testing;
