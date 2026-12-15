my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } $s = $s . f(); print "$s\n";
