our $g = 1; sub f { local $g = 3; die "x\n" } eval { f() }; print "$g $@";
