my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } $$r = uc($$r) . f(); print "$s\n";
