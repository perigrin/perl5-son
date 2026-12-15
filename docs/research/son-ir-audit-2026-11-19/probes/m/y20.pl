use v5.38; use experimental "class"; class C { field $n :param; method s { "[$n]" } } our $g = 1; sub mk { C->new(n => $g) } $g = 2; say mk()->s;
