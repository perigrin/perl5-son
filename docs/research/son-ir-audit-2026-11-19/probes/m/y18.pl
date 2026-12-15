use v5.38; use experimental "class"; class C { field $n :param; method s { "[$n]" } } my %h = (k => 1); my $o = C->new(n => $h{k}); say $o->s;
