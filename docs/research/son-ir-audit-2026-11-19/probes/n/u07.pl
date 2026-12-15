my $s = "a"; my $r = \$s; for my $i (1 .. 2) { $$r = $$r . ($$r = "z$i") } print "$s\n";
