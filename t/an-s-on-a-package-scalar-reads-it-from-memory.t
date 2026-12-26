# ABOUTME: A destructive s/// on a named package scalar (`$g =~ s///`) takes as its subject the variable read at the
# ABOUTME: memory version where it runs, not the value the walk last bound to the name (audit 16, Z1: kh136 kh138-kh140 kh298).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

# THE WIRE IS THE WITNESS: the deparser spells `$main::g =~ s///` from the
# EntryWrite whatever the subject input is, so its program prints perl's
# answer; chalk reads the subject input, and a Constant bound before the loop
# was substituted into on every pass (`[ba][ba]` for perl's `[ba][bb]`).
sub subjects ($src) {
    open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err);
    my $err = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> =~ s/^\S+ syntax OK\n//mr };
    return ( undef, $err ) if $err =~ /\bGAP: /;
    my $nodes = Sereal::Decoder->new->decode($j)->{methods}{'main::__PROGRAM__'}{nodes};
    my %by = map { ( $_->{id} => $_ ) } @$nodes;
    return [ map { $by{ $_->{inputs}[0] } } grep { $_->{op} eq 'RegexSubst' } @$nodes ];
}

for my $c (
    [ 'kh136, foreach, list',  q{our $g = "aa"; for my $i (1, 2) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } print "|\n";} ],
    [ 'kh138, a loop in an arm', q{our $g = "aa"; my $c = 1; if ($c) { for my $i (1, 2) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } } print "|\n";} ],
    [ 'kh139, while',          q{our $g = "aa"; my $i = 0; while ($i++ < 2) { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; } print "|\n";} ],
    [ 'kh140, map',            q{our $g = "aa"; my @o = map { my @l = ($g =~ s/a/b/); print scalar(@l), "[@l][$g]"; 0 } 1, 2; print "|\n";} ],
    [ 'kh298, grep',           q{our $g = "aa"; my @o = grep { $g =~ s/a/b/ } 1, 2, 3; print scalar(@o), "[$g]|\n";} ],
    # and where it was right: two in a row at top level, each on the one before
    [ 'top level, twice',      q{our $g = "aaa"; $g =~ s/a/b/; $g =~ s/b/c/; print "$g|\n";} ],
    # AN `our` FOREACH ITERATOR is the pass's alias, which the walk binds and
    # memory does not hold: its subject stays the binding, as a read of it does
    [ 'kf282, our iterator, a call list', q{our $e; sub f { return ('ab', 'cd') } for $e (f()) { $e =~ s/./X/; print "[$e]" } print "\n";}, 'Subscript' ],
    [ 'kf283, for our $e (@a)', q{our @a = ('ab', 'cd'); for our $e (@a) { $e =~ s/./X/ } print "[@a]\n";}, 'Subscript' ],
    [ 'kh377, for $g (@a)',     q{our $g = "aa"; my @a = ("zz"); for $g (@a) { $g =~ s/z/y/; print "[$g]" } print "[$g][@a]\n";}, 'Subscript' ],
) {
    my ( $name, $src, $alias ) = @$c;
    my ( $subj, $err ) = subjects($src);
    if ( !defined $subj ) { pass "$name: refused by name ($err)"; next }
    ok scalar(@$subj), "$name: has an s///";
    for my $s (@$subj) {
        if ($alias) { is $s->{op}, $alias, "$name: the subject is the pass's alias"; next }
        ok $s->{op} eq 'EntryDef' && defined $s->{mem_in},
            "$name: the subject is \$g read at a memory version"
            or diag do { require Data::Dumper; Data::Dumper::Dumper($s) };
    }
}

done_testing;
