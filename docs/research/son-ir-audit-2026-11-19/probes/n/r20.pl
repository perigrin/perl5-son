my $s = "a"; my $r = \$s; my $y = $s . ($$r = "b"); print "$y\n";
