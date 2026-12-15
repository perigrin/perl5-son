use v5.38; use experimental "class"; our $g = 3; class C { field $n = $main::g; method s { "[$n]" } } $g = 4; say C->new->s;
