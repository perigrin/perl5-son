our $x = 1; sub f { $x = 5; die "d\n" } eval { f() }; print "$x\n";
