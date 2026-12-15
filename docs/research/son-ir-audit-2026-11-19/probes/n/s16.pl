package P; my @x = ("b", "a"); for my $e (sort { $a cmp $b } @x) { $e .= "!" } print "@x\n";
