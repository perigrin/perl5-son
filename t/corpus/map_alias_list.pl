# AliasList: a map over one array whose block may move it walks the scalars
# perl pushed, taken before the loop (a shift in the block moves none).
package O; sub new { bless { v => $_[1] }, $_[0] } sub value { $_[0]{v} }
sub shifter { shift @$main::r; $_[0]{v} }
package main;
our $r = [ O->new(1), O->new(2), O->new(3) ];
my $m = "shifter";
print join(",", map { $_->$m() } @$r), " left ", scalar(@$r), "\n";
