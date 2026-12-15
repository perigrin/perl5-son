sub f { $_[0] = "z" } our $g = "a"; my $s = sprintf("%s", (f($g) && $g)); print "$s $g\n";
