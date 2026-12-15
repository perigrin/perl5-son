our @g = (1, 2); sub f { $g[0] = 5; 0 } for my $e (@g) { $e += f() } print "@g\n";
