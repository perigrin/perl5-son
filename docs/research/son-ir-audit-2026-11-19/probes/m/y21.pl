use v5.38; use experimental "class"; class C { field $n :param; method s { "[$n]" } } our $g = 1; my $r = \$g; my $o = C->new(n => $$r); say $o->s;
