our $x = 1; my $s = do { local $x = 3; $x * 2 }; print "$s $x\n";
