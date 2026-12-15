my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } $$r = $$r . "-" . f(); print "$s\n";
