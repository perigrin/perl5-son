# ABOUTME: A destructive tr/// on a package scalar, and an s/// or tr/// on the implicit $_, take as subject the
# ABOUTME: variable read at the memory version where they run, not the value last bound (audit 16, class A).

use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);

my $dir = tempdir(CLEANUP => 1);

# The sibling of an-s-on-a-package-scalar-reads-it-from-memory.t: tr/// and
# the $_ forms bound the pre-loop Constant (kh031: `[3ABC][3ABC]` for perl's
# `[3ABC][0ABC]`) or, after a call that writes $g, a bare EntryDef (kh268).
sub subjects ($src) {
    open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh;
    my $j = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $dir/p.pl 2>$dir/err);
    my $err = do { open my $e, '<', "$dir/err" or die $!; local $/; <$e> =~ s/^\S+ syntax OK\n//mr };
    return ( undef, $err ) if $err =~ /\bGAP: /;
    my $nodes = Sereal::Decoder->new->decode($j)->{methods}{'main::__PROGRAM__'}{nodes};
    my %by = map { ( $_->{id} => $_ ) } @$nodes;
    return [ map { $by{ $_->{inputs}[0] } } grep { $_->{op} =~ /\A(?:RegexSubst|Transliterate)\z/ } @$nodes ];
}

for my $c (
    [ 'kh031, tr in a foreach', q{our $g = "abc"; for my $i (1, 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } print "|\n";} ],
    [ 'kh034, tr in a while',   q{our $g = "abc"; my $i = 0; while ($i++ < 2) { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; } print "|\n";} ],
    [ 'kh035, tr in a map',     q{our $g = "abc"; my @o = map { my $n = ($g =~ tr/a-c/A-C/); print "[$n$g]"; 0 } 1, 2; print "|\n";} ],
    [ 'kh280, tr statement',    q{our $g = "aa"; for my $i (1, 2) { $g =~ tr/ab/bc/; print "[$g]"; } print "|\n";} ],
    [ 'kh268, tr after a writer', q{our $g = "aa"; sub f { $g = "zz" } f(); my $n = ($g =~ tr/z/y/); print "[$n$g]|\n";} ],
    [ 'kh264, s on $_',         q{$_ = "aa"; for my $i (1, 2) { s/a/b/; print "[$_]"; } print "|\n";} ],
    [ 'kh265, tr on $_',        q{$_ = "abc"; for my $i (1, 2) { my $n = tr/a-c/A-C/; print "[$n$_]"; } print "|\n";} ],
    # a foreach alias of $_ is the pass's element, which the walk binds
    [ 'for (@a) { s/// }',      q{my @a = ("ab", "cd"); for (@a) { s/./X/ } print "[@a]\n";}, 'Subscript' ],
) {
    my ( $name, $src, $alias ) = @$c;
    my ( $subj, $err ) = subjects($src);
    if ( !defined $subj ) { pass "$name: refused by name ($err)"; next }
    ok scalar(@$subj), "$name: has a tr/// or s///";
    for my $s (@$subj) {
        if ($alias) { is $s->{op}, $alias, "$name: the subject is the pass's alias"; next }
        ok $s->{op} eq 'EntryDef' && defined $s->{mem_in},
            "$name: the subject is read at a memory version"
            or diag do { require Data::Dumper; Data::Dumper::Dumper($s) };
    }
}

done_testing;
