my $s = "a"; my $r = \$s; my $y = $$r . ($$r = "z"); print "$y\n";
