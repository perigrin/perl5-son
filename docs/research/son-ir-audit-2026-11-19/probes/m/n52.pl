our @a = (1, 2); sub t { local $a[0] = 9; "@a" } print t(), "|@a\n";
