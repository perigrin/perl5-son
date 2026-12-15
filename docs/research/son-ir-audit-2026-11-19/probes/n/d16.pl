my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } $$r = $$r x 2 . f(); print "$s\n";
