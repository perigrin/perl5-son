our $x = "a"; my $r = \$x; sub f { $$r = "z"; "b" } $x = $x . f(); print "$x\n";
