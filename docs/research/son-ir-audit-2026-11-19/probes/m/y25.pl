use v5.38; use experimental "class"; class C { field $n :param; method s { "[$n]" } } my @o = map { C->new(n => $_) } 1 .. 2; say join "", map { $_->s } @o;
