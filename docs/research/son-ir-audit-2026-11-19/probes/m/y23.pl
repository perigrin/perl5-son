use v5.38; use experimental "class"; class C { field $n :param; method s { "[$n]" } } our $g = 1; sub w { $g = 9; 2 } my $o = C->new(n => $g, x => w()) if 0; $o = C->new(n => $g); say $o->s;
