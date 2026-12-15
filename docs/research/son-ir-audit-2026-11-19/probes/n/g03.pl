our $x = "a"; my $r = \$x; $x = $x . ($$r = "z"); print "$x\n";
