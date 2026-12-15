my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } $$r = join("", $$r, f()); print "$s\n";
