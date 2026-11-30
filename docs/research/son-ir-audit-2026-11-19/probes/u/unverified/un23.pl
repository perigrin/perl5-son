my $f = 1; my @d; eval { @d = (0) x 2 }; print "@d\n"; my @e; sub s1 { @e = (3) x 2 if $_[0] } s1(1); print "@e\n";
