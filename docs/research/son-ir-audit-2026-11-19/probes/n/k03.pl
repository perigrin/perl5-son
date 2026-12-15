my $x = "a"; my $f = sub { $x .= "b" }; my $y = $x . $f->(); print "$y $x\n";
