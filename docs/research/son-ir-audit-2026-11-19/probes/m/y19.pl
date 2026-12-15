use v5.38; use experimental "class"; class C { field $n :param; method s { "[$n]" } } our @g = (1); my $o = C->new(n => $g[0]); say $o->s;
