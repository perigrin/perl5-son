our $x = ""; sub f { $x .= wantarray ? "L" : "S"; 1 } sub g { f() } my @a = g(); my $b = g(); print "$x\n";
