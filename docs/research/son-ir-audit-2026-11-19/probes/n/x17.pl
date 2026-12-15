our $x = 1; sub f { $x = 5; 2 } my $y = $x < f() ? "lt" : "ge"; print "$y\n";
