our $x = "a"; my $r = \$x; $$r = $$r . ($x = "z"); print "$x\n";
