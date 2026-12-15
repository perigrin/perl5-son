our $x = "a"; sub f { $x = "z"; "b" } my $y = lc($x) . f(); print "$y $x\n";
