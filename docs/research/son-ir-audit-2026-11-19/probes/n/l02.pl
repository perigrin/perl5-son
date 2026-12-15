our $x = 1; sub g { local $x = $x + 1; die "e\n" } eval { g() }; print $x, "\n";
