my $s = "a"; my $q = \$s; my $r = \$s; sub f { $$q = "z"; "b" } $$r = $$r . f(); print "$s\n";
