my $x = 1; my $f = sub { $x = 10 }; my $y = $x + $f->(); print "$y\n";
