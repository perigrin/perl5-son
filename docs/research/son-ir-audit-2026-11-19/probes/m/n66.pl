our @a = (1, 2, 3); @a = map { $_ * 2 } @a; @a = reverse @a; print "@a\n";
