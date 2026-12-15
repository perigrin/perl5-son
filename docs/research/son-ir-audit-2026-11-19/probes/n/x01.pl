our @a = (1, 2); sub f { push @a, 3; "x" } @a = (@a, f()); print "@a\n";
