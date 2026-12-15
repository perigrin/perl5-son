my $x = 1; my $f = sub { $x = 10; 2 }; $x = $x * $f->(); print "$x\n";
