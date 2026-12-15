our $x = 1; sub f { $x = 5; 0 } my $y = ($x, f())[0]; print "$y\n";
