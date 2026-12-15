our $g = 0; OUT: for my $i (1 .. 3) { for my $j (1 .. 3) { $g += $j; next OUT if $j == 2 } } print "$g\n";
