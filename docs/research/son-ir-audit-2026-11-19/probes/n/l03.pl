our @a = (1, 2); sub g { local $a[0] = 9; "@a" } print g(), " @a\n";
