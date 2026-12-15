our $s = "a"; my $r = \$s; sub f { $s = "z"; "b" } $$r = $$r . f(); print "$s\n";
