my $x = 1; my $inc = sub { $x++ }; $inc->(); $inc->(); print "$x\n";
