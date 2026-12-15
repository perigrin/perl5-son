my $s = "a"; my $r = \$s; $$r = "<" . $$r . ($$r = "z") . ">"; print "$s\n";
