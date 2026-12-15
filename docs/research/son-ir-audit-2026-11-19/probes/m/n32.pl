my @a = (1, 2, 3); $_ *= 2 for grep { $_ > 1 } @a; print "@a\n";
