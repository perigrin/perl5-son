# ABOUTME: A loop that writes $_ and calls nothing: no one else sees $_, so the global is neither written nor put
# ABOUTME: back (put back through a caller's alias, it undid the element's store). Deparsed, each prints as perl does.
use 5.42.0;
use Test::More;
use File::Temp qw(tempfile);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use SoN::Deparse;

my @src = (
    'sub w { $_ = 9 for @{$_[0]}; return 1 } my @l = (1, 2); for (@l) { print $_; w(\@l); print $_ } print "@l\n";',
    'sub w { s/1/9/ for @{$_[0]}; return 1 } my @l = (1, 2); for (@l) { print $_; w(\@l); print $_ } print "@l\n";',
    'sub w { my @m = map { s/1/x/; $_ } @{$_[0]}; return "@m" } my @l = (1, 12); for (@l) { print $_; print w(\@l); print $_ } print "@l\n";',
    '$_ = "o"; my @m = (3, 4); $_++ for @m; print "@m $_\n";',
    '$_ = "o"; my @l = (1, 2); for my $i (1, 2) { for (@l) { $_ += $i } print $_ } print "@l\n";',
    'my @l = (1, 2, 3); my $c = 2; for (@l) { $_ = 5 if $_ == $c; print $_; $_ .= "z" unless $_ == 5; print $_ } print " @l\n";',
    'my @l = ("aab", "b"); for (@l) { while (/a/) { s/a/c/; print $_ } } print " @l\n";',
    'my @l = (1, 2); my @m = (3, 4); for (@l) { $_++; for (@m) { $_ .= "x" } print $_; $_++ } print " @l @m\n";',
    'my @l = (1, 2); for (@l) { my $k = join ",", map { $_ + 1 } 5, 6; $_ .= $k; my $n = grep { $_ eq "x" } "x", "y"; $_ .= $n } print "@l\n";',
    'for (1 .. 3) { $_ = $_ * 2; print $_ } for ("a", "b") { my $x = $_; $x =~ s/(a)/<$1>/; print $x } print "\n";',
    '$_ = "k"; my @l = (1, 2); for (@l) { next if $_ == 1; $_ = 7; last } print "$_ @l\n";',
    '$_ = "k"; my @l = (1, 2); eval { for (@l) { $_ = 7; die "x" } }; print "$_ @l\n";',
    'sub g { print "[$_]" } $_ = "k"; my @l = (1, 2); for my $o (1, 2) { $_ .= "w" for @l; g() } print "@l\n";',
    'sub g { print "[$_]" } my @l = (1, 2); for (5, 6) { g(); for (@l) { $_ .= "w" } g() } print "@l\n";',
    'sub c ($x) { $x > 1 } sub f { my @a = (1, 2, 3); my $n = 0; for (1 .. 3) { $n += grep { c($_) } @a; } return $n } $_ = "k"; my @l = (4, 5); for (@l) { print f(), $_ } print "@l $_\n";',
    'sub c ($x) { $x > 1 } my @a = (1, 2, 3); for my $i (1, 2) { for (1 .. 2) { my @m = map { $_ *= 2; c($_) } @a; print "@m" } print $_ // "u" } print "@a\n";',
    'our $_x = 1; my @l = (1, 2); for (@l) { tr/1/7/; $_ = "<$_>" } print "@l\n"; { local $_ = "a\n"; chomp; print $_ } print $_ // "u", "\n";',
);
for my $src (@src) {
    my ( $fh, $pl ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $fh "use v5.42; $src\n";
    close $fh;
    my $wire = qx($^X -Mblib -MO=-q,SoN,sereal,not_package=SoN $pl 2>/dev/null);
    my $text = eval { SoN::Deparse->new->render( Sereal::Decoder->new->decode($wire) ) };
    ok defined $text, "on the wire, and deparses: $src" or do { diag $@; next };
    my ( $oh, $out ) = tempfile( SUFFIX => '.pl', UNLINK => 1 );
    print $oh $text;
    close $oh;
    is scalar qx(timeout 10 $^X $out 2>&1), scalar qx($^X $pl), $src;
}
done_testing;
