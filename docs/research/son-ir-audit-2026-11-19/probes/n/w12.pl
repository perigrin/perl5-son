sub f { wantarray ? "L" : "S" } my @a = map { f() } 1 .. 2; print "@a\n";
