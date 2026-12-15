my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } sub g { $$r = $$r . f(); $s } print g(), "\n";
