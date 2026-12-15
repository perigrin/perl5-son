my @a = (5); my ($e) = map { \$_ } @a; $$e = 6; print "@a\n";
