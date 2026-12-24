# ABOUTME: B::SoN's typing passes list a graph's nodes once, not once per pass and round: only
# ABOUTME: stamps change between them, and listing them again was most of a big program's time.
use 5.42.0;
use utf8;
use Test::More;
use FindBin ();
use lib "$FindBin::Bin/lib";
use WireText;
use File::Temp ();

my $dir = File::Temp->newdir;
sub put ( $name, $text ) { open my $h, '>', "$dir/$name" or die $!; print $h $text; close $h }

# Counts the lists made of each graph while the typing passes run.
put( 'WalkCount.pm', <<'PERL' );
package WalkCount;
use v5.42.0;
use B::SoN ();
use SoN::IR::Graph ();
no warnings 'redefine';
no strict 'refs';
my ( $in, %n ) = (0);
my $typing = \&B::SoN::_resolve_deferred_stamps;
*B::SoN::_resolve_deferred_stamps = sub {
    $in = 1; $typing->(@_); $in = 0;
    print STDERR "MAXLISTS ", ( sort { $b <=> $a } map { scalar keys %$_ } values %n )[0] // 0, "\n";
    return;
};
# (each list made is an array of its own; held, so no address comes twice. Asked for the nodes
# of one operation, the graph picks them from its whole list: that one is counted)
my $list = SoN::IR::Graph->can('nodes');
*SoN::IR::Graph::nodes = sub { my $l = $list->( $_[0] ); $n{ builtin::refaddr( $_[0] ) }{ builtin::refaddr($l) } = $l if $in; @_ > 1 ? $list->(@_) : $l };
1;
PERL

# (g's "3" + 1 gets a Coerce, an edge changed: the lists are made again after it)
put( 'p.pl', <<'PERL' );
use v5.36;
sub f ($x) { my $y = $x; return $y ? 1 : 2 }
sub g { my $h = "3"; return $h + 1 }
print f(1) + g(), "\n";
PERL

my $err = qx($^X -Ilib -I$dir -MWalkCount -MO=-q,SoN,sereal $dir/p.pl 2>&1 >$dir/out);
my ($max) = $err =~ /MAXLISTS (\d+)/;
ok $max, 'the lists were counted' or diag $err;
cmp_ok $max // 999, '<=', 4, 'each graph is listed a handful of times, not once per pass' or diag $err;
like wire_text( do { open my $h, '<', "$dir/out"; local $/; <$h> } ), qr/"Coerce"/, 'the coercion is on the wire';

done_testing;
