my $s = "a"; my $r = \$s; sub f { $$r = "z"; "b" } $$r .= f(); print "$s\n";
