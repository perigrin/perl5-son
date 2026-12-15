our $x = 1; sub f { local $x = 2; g() } sub g { $x } my $y = $x . f() . $x; print "$y\n";
