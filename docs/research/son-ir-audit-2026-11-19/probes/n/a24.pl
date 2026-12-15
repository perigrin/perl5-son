my @a = (1, 2); my @b = map { $_ * 2 } grep { $_++ } @a; print "@a|@b\n";
