package P; sub by { $a <=> $b } package main; my @s = sort P::by (2, 1, 3); print "@s\n";
