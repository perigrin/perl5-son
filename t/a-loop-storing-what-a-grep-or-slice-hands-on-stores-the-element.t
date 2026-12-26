# ABOUTME: A foreach over a grep, and a foreach, map or grep over a slice, whose body may store its alias are lowered:
# ABOUTME: perl hands on the elements themselves, so the store is the array's or hash's. Each program round-trips.
use v5.42.0;
use Test2::V0;
use Sereal::Decoder ();
use SoN::MOP::Type ();
use File::Temp qw(tempdir);
use SoN::Deparse;

my $dir = tempdir( CLEANUP => 1 );
sub file_of ($src) { open my $fh, '>', "$dir/p.pl" or die $!; print $fh $src; close $fh; return "$dir/p.pl" }

my %case = (
    'foreach over a grep, stored'        => 'my @a = (1, 2, 3); for my $x (grep { $_ > 1 } @a) { $x *= 10 } print "@a\n";',
    'foreach over a grep, the topic'     => 'my @a = (1, 2, 3); $_ *= 10 for grep { $_ > 1 } @a; print "@a\n";',
    'a grep, handed to a writer'         => 'my @a = (1, 2, 3); sub w { $_[0] .= "w" } w($_) for grep { $_ > 1 } @a; print "@a\n";',
    'a grep, the array stored meanwhile' => 'my @a = (1, 2, 3); my @o; for my $x (grep { $_ > 1 } @a) { $a[2] = 7; push @o, $x } print "@o\n";',
    'a grep, shifted meanwhile'          => 'my @a = (1, 2, 3); my @k = @a; for my $x (grep { $_ > 1 } @a) { $x++; push @k, $x } print "@a @k\n";',
    'grep over an array slice, stored'   => 'my @a = (1, 2, 3); my @k = grep { $_ *= 2 } @a[1, 2]; print "@a @k\n";',
    'map over an array slice, stored'    => 'my @a = (1, 2, 3); my @k = map { $_ .= "m"; $_ } @a[0, 2]; print "@a @k\n";',
    'grep over a slice through a ref'    => 'my $r = [1, 2, 3]; sub w { $_[0] .= "w"; 1 } my $n = grep { w($_) } $r->@[1, 2]; print "@$r $n\n";',
    'grep over a slice, a code value'    => 'my $r = [1, 2, 3]; my $f = shift(@ARGV) // sub { $_[0] > 2 }; my $n = grep { !$f->($_) } $r->@[1, 2]; print "@$r $n\n";',
    'grep over a hash slice, stored'     => 'my %h = (a => 1, b => 2, c => 3); my @k = grep { $_ *= 2 } @h{qw(a c)}; print "$h{a} $h{b} $h{c} @k\n";',
    'foreach over an array slice'        => 'my @a = (1, 2, 3); for my $x (@a[1, 2]) { $a[2] = 9; $x .= "f" } print "@a\n";',
    'foreach over a hash slice'          => 'my %h = (a => 1, b => 2); sub w { $h{b} = 5 } for my $x (@h{qw(a b)}) { w(); $x .= "f" } print "$h{a} $h{b}\n";',
);
for my $name ( sort keys %case ) {
    my $src  = "$case{$name}\n";
    my $want = do { my $f = file_of($src); scalar qx($^X $f 2>/dev/null) };
    my $f    = file_of($src);
    my $j    = qx($^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $f 2>$dir/err);
    open my $e, '<', "$dir/err" or die $!;
    is do { local $/; <$e> } =~ s/^\S+ syntax OK\n//mr, '', "$name: nothing refused" or next;
    my $d   = SoN::Deparse->new;
    my $out = $d->render( Sereal::Decoder->new->decode($j) );
    is defined $out ? do { my $o = file_of($out); scalar qx($^X $o 2>/dev/null) } : 'GAP: ' . $d->gap, $want, $name or diag $out // '';
}
done_testing;
