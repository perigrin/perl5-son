my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } print $$r . f(), "\n";
