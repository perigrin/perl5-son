my $n = 0; my @s = sort { $n++; $a <=> $b } (3, 1, 2); print "$n @s\n";
