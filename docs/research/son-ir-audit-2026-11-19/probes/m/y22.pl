use v5.38; use experimental "class"; class C { field $n :param; field $m :param; method s { "[$n $m]" } } our $g = 1; my $o = C->new(n => $g, m => ($g = 5)); say $o->s;
