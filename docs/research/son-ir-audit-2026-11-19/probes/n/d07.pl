my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } my $y = $$r . f(); print "$y\n";
