sub g { $_[0] = 6 } sub f { goto &g } my $x = 1; f($x); print "$x\n";
