our $x = "a"; for my $i (1 .. 2) { $x = $x . ($x = "z$i") } print "$x\n";
