our $s = "a"; my $r = \$s; my $y = $$r . ($s = "b"); print "$y\n";
