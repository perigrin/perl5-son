my @a = (3, 1, 2); $_ = -$_ for grep { $_ > 1 } @a; print "@a\n";
