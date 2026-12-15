sub g { $_[0] = 5 } sub f { &g } my $x = 1; f($x); print "$x\n";
